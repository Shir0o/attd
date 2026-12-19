import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/logging/app_logger.dart';

final _log = AppLogger('CisaTokenStore');

/// How a [CisaTokenStore.read] went.
enum CisaTokenStatus {
  /// The token (possibly empty) was read.
  ok,

  /// Secure storage could not be read, so the stored token is unknown. Do not
  /// save over it based on what was shown.
  unavailable,

  /// A token was saved to secure storage but is gone, as happens when the
  /// Android Keystore key breaks and the storage is reset. It must be entered
  /// again.
  lost,
}

class CisaTokenRead {
  const CisaTokenRead(this.token, [this.status = CisaTokenStatus.ok]);

  final String token;
  final CisaTokenStatus status;
}

/// Thrown when the token could not be removed from secure storage.
class CisaTokenClearException implements Exception {
  const CisaTokenClearException(this.cause);

  final Object cause;

  @override
  String toString() => 'CisaTokenClearException: $cause';
}

/// Thrown when the token could not be stored in secure storage.
class CisaTokenWriteException implements Exception {
  const CisaTokenWriteException(this.cause);

  final Object cause;

  @override
  String toString() => 'CisaTokenWriteException: $cause';
}

/// Keeps the CISA sync token in platform secure storage (Keychain on iOS,
/// Keystore-backed encryption on Android) instead of plain
/// `SharedPreferences`.
///
/// Older versions kept the token in `SharedPreferences` under
/// [legacyPrefsKey]. Any value still there is treated as the newest copy: it
/// is moved into secure storage, read back, and only then removed. A legacy
/// empty string is an explicit clear and deletes the secure copy.
///
/// If a secure write fails, the token is not written anywhere in plaintext;
/// [write] throws [CisaTokenWriteException] and the previous legacy copy is
/// left untouched. That does not cover a broken Android Keystore key: the
/// plugin then resets its storage ([AndroidOptions.resetOnError]) and the
/// token is lost; [read] reports [CisaTokenStatus.lost] so the user can enter
/// it again. The token value is never logged.
class CisaTokenStore {
  CisaTokenStore({
    FlutterSecureStorage? secureStorage,
    Future<SharedPreferences> Function()? sharedPreferences,
    this.timeout = const Duration(seconds: 10),
  })  : _secure = secureStorage ?? defaultSecureStorage,
        _sharedPreferences = sharedPreferences ?? SharedPreferences.getInstance;

  static const FlutterSecureStorage defaultSecureStorage = FlutterSecureStorage(
    // `*_this_device` keeps the Keychain item out of iCloud Keychain and
    // device backups, in line with `android:allowBackup="false"`.
    iOptions:
        IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device),
    // The plugin's default, stated on purpose: if the Keystore key breaks,
    // reset the storage so later writes succeed again. With `false`, every
    // write would fail and the token would stay in the plaintext fallback
    // for good. The cost is that the token must be re-entered
    // ([CisaTokenStatus.lost]).
    aOptions: AndroidOptions(resetOnError: true),
  );

  /// The `SharedPreferences` key older versions stored the token under.
  static const String legacyPrefsKey = 'cisa_sync_token';

  /// The secure storage key the token is stored under.
  static const String secureKey = 'cisa_sync_token';

  /// Set once this install has cleared any secure copy left behind by an
  /// earlier install (iOS keeps Keychain items across uninstalls).
  static const String installMarkerKey = 'cisa_token_store_initialized';

  /// Set while a token is expected in secure storage, so a reset store can be
  /// told apart from an empty one.
  static const String savedFlagKey = 'cisa_sync_token_in_secure_storage';

  final FlutterSecureStorage _secure;

  final Future<SharedPreferences> Function() _sharedPreferences;

  /// Limit for each secure storage call.
  final Duration timeout;

  // Settings saves on every keystroke, and several screens each hold their
  // own store. Run every store's operations one at a time so a write's
  // read-back never sees a later write. This queue is per isolate; the
  // background sync isolate never touches the token.
  static Future<void>? _queue;

  Future<T> _serialized<T>(Future<T> Function() op) {
    final previous = _queue;
    final result = previous == null ? op() : previous.then((_) => op());
    final tail = result.then<void>((_) {}, onError: (Object _) {});
    _queue = tail;
    // Let the queue go once it is idle, so a completed future from an
    // earlier zone (a finished widget test) is not carried forward.
    tail.whenComplete(() {
      if (identical(_queue, tail)) _queue = null;
    });
    return result;
  }

  Future<String?> _secureRead() =>
      _secure.read(key: secureKey).timeout(timeout);

  Future<void> _secureWrite(String value) =>
      _secure.write(key: secureKey, value: value).timeout(timeout);

  Future<void> _secureDelete() => _secure.delete(key: secureKey).timeout(timeout);

  /// Deletes the secure copy and checks it is gone, so a delete that fails
  /// without an error is caught too.
  Future<void> _secureDeleteVerified() async {
    await _secureDelete();
    if (await _secureRead() != null) {
      throw StateError('Secure copy still present after delete');
    }
  }

  /// Deletes a secure copy left by an earlier install of the app. On an
  /// upgrade secure storage is still empty, so this is a no-op there.
  Future<void> _ensureFreshInstallCleared(SharedPreferences prefs) async {
    if (prefs.getBool(installMarkerKey) ?? false) return;
    await _secureDelete();
    await prefs.setBool(installMarkerKey, true);
  }

  /// Returns the stored token, or an empty string if none is stored.
  ///
  /// Migrates a token left in `SharedPreferences` by an older version.
  Future<CisaTokenRead> read() => _serialized(() async {
        final prefs = await _sharedPreferences();
        final legacy = prefs.getString(legacyPrefsKey);

        String? secured;
        try {
          await _ensureFreshInstallCleared(prefs);
          secured = await _secureRead();
        } catch (e, st) {
          _log.warning('Secure storage read failed', e, st);
          // A legacy copy is still the newest token if there is one.
          return CisaTokenRead(
            legacy ?? '',
            legacy == null
                ? CisaTokenStatus.unavailable
                : CisaTokenStatus.ok,
          );
        }

        if (legacy == null) {
          if ((secured ?? '').isEmpty &&
              (prefs.getBool(savedFlagKey) ?? false)) {
            return const CisaTokenRead('', CisaTokenStatus.lost);
          }
          return CisaTokenRead(secured ?? '');
        }

        if (legacy.isEmpty) {
          // An explicit clear, by an older version or by a clear whose secure
          // delete failed. Finish it.
          if (secured != null) {
            try {
              await _secureDeleteVerified();
            } catch (e, st) {
              _log.warning('Secure storage delete failed', e, st);
              return const CisaTokenRead('');
            }
          }
          await _removeLegacy(prefs);
          await prefs.remove(savedFlagKey);
          return const CisaTokenRead('');
        }

        if (legacy == secured) {
          // An earlier move finished everything but the cleanup.
          await _removeLegacy(prefs);
          await prefs.setBool(savedFlagKey, true);
          return CisaTokenRead(legacy);
        }

        if (await _writeVerified(legacy)) {
          await prefs.setBool(savedFlagKey, true);
          await _removeLegacy(prefs);
          _log.info('Moved CISA sync token to secure storage');
        } else {
          _log.warning('Could not move CISA sync token; kept legacy copy');
        }
        return CisaTokenRead(legacy);
      });

  /// Stores [token] in secure storage. An empty token clears it from both
  /// stores and throws [CisaTokenClearException] if the secure copy could not
  /// be deleted. Throws [CisaTokenWriteException] if the token could not be
  /// stored securely or the legacy copy could not be removed; the token is
  /// never written to `SharedPreferences`.
  Future<void> write(String token) => _serialized(() async {
        final prefs = await _sharedPreferences();
        if (token.isEmpty) {
          await _clear(prefs);
          return;
        }
        Object? failure;
        var verified = false;
        try {
          await _ensureFreshInstallCleared(prefs);
          verified = await _writeVerified(token);
        } catch (e, st) {
          failure = e;
          _log.warning('Secure storage unavailable', e, st);
        }
        if (!verified) {
          _log.warning('Secure storage write failed; token not saved');
          await prefs.remove(savedFlagKey);
          throw CisaTokenWriteException(
              failure ?? StateError('Secure storage write was not verified'));
        }
        await prefs.setBool(savedFlagKey, true);
        if (!await _removeLegacy(prefs)) {
          // Never write the raw token back to plaintext preferences.
          throw CisaTokenWriteException(
              StateError('Could not remove the legacy CISA token'));
        }
      });

  /// Removes the token from secure storage and from `SharedPreferences`.
  ///
  /// Throws [CisaTokenClearException] if the secure copy could not be
  /// deleted; an empty legacy value is left behind so the next read retries.
  Future<void> clear() => _serialized(() async {
        await _clear(await _sharedPreferences());
      });

  Future<void> _clear(SharedPreferences prefs) async {
    Object? failure;
    try {
      await _secureDeleteVerified();
    } catch (e, st) {
      _log.warning('Secure storage delete failed', e, st);
      failure = e;
    }
    await prefs.remove(savedFlagKey);
    if (failure != null) {
      // Not removed: an empty legacy value tells the next read to delete the
      // secure copy instead of returning it.
      await prefs.setString(legacyPrefsKey, '');
      throw CisaTokenClearException(failure);
    }
    await _removeLegacy(prefs);
  }

  Future<bool> _removeLegacy(SharedPreferences prefs) async {
    final removed = await prefs.remove(legacyPrefsKey);
    if (!removed) _log.warning('Could not remove the legacy CISA token');
    return removed;
  }

  /// Writes [value] and reads it back. Returns false, leaving no secure copy
  /// behind where possible, if either step fails or the values differ.
  ///
  /// The read-back checks that the value round-trips through the plugin's
  /// encryption. On Android the plugin persists with `apply()`, which writes
  /// to disk asynchronously, so it does not prove the value reached disk.
  Future<bool> _writeVerified(String value) async {
    try {
      await _secureWrite(value);
      if (await _secureRead() == value) return true;
    } catch (e, st) {
      _log.warning('Secure storage write failed', e, st);
    }
    try {
      await _secureDelete();
    } catch (_) {
      // Already failing; the legacy copy stays authoritative.
    }
    return false;
  }
}
