import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/storage/secure_storage.dart';

final _log = AppLogger('GoogleSheetsSecretStore');

/// How a [GoogleSheetsSecretStore.read] went.
enum GoogleSheetsSecretStatus {
  /// The secret (possibly empty) was read.
  ok,

  /// Secure storage could not be read, so the stored secret is unknown. Do not
  /// overwrite it based on what was shown.
  unavailable,

  /// A secret was saved to secure storage but is gone, as happens when the
  /// Android Keystore key breaks and the storage is reset. It must be entered
  /// again.
  lost,
}

class GoogleSheetsSecretRead {
  const GoogleSheetsSecretRead(
    this.secret, [
    this.status = GoogleSheetsSecretStatus.ok,
  ]);

  final String secret;
  final GoogleSheetsSecretStatus status;
}

/// Thrown when the Sync Secret could not be written to or removed from secure
/// storage.
class GoogleSheetsSecretWriteException implements Exception {
  const GoogleSheetsSecretWriteException(this.cause);

  final Object cause;

  @override
  String toString() => 'GoogleSheetsSecretWriteException: $cause';
}

/// Keeps the Google Sheets Sync Secret in platform secure storage (Keychain on
/// iOS, Keystore-backed encryption on Android) instead of plain
/// `SharedPreferences`. The value is never logged and never written to
/// preferences.
class GoogleSheetsSecretStore {
  GoogleSheetsSecretStore({
    FlutterSecureStorage? secureStorage,
    Future<SharedPreferences> Function()? sharedPreferences,
    this.timeout = const Duration(seconds: 10),
  })  : _secure = secureStorage ?? defaultSecureStorage,
        _sharedPreferences = sharedPreferences ?? SharedPreferences.getInstance;

  /// The secure storage key the secret is stored under.
  static const String secureKey = 'google_sheets_sync_secret';

  /// Set once this install has cleared any secure copy left behind by an
  /// earlier install (iOS keeps Keychain items across uninstalls).
  static const String installMarkerKey = 'google_sheets_secret_initialized';

  /// Set while a secret is expected in secure storage, so a reset store can be
  /// told apart from an empty one.
  static const String savedFlagKey =
      'google_sheets_sync_secret_in_secure_storage';

  final FlutterSecureStorage _secure;

  final Future<SharedPreferences> Function() _sharedPreferences;

  /// Limit for each secure storage call.
  final Duration timeout;

  // Settings saves on every keystroke. Run this store's operations one at a
  // time so a write's read-back never sees a later write.
  Future<void>? _queue;

  Future<T> _serialized<T>(Future<T> Function() op) {
    final previous = _queue;
    final result = previous == null ? op() : previous.then((_) => op());
    final tail = result.then<void>((_) {}, onError: (Object _) {});
    _queue = tail;
    tail.whenComplete(() {
      if (identical(_queue, tail)) _queue = null;
    });
    return result;
  }

  Future<String?> _secureRead() =>
      _secure.read(key: secureKey).timeout(timeout);

  Future<void> _secureWrite(String value) =>
      _secure.write(key: secureKey, value: value).timeout(timeout);

  Future<void> _secureDelete() =>
      _secure.delete(key: secureKey).timeout(timeout);

  Future<void> _secureDeleteVerified() async {
    await _secureDelete();
    if (await _secureRead() != null) {
      throw StateError('Secure copy still present after delete');
    }
  }

  Future<void> _ensureFreshInstallCleared(SharedPreferences prefs) async {
    if (prefs.getBool(installMarkerKey) ?? false) return;
    await _secureDelete();
    await prefs.setBool(installMarkerKey, true);
  }

  /// Runs the fresh-install cleanup on app startup so a secure copy kept by
  /// iOS across uninstalls is removed as soon as the app is opened. Errors are
  /// logged and never fail startup.
  Future<void> ensureFreshInstallCleared() => _serialized(() async {
        try {
          await _ensureFreshInstallCleared(await _sharedPreferences());
        } catch (e, st) {
          _log.warning('Secure storage install cleanup failed', e, st);
        }
      });

  /// Returns the stored secret, or an empty string if none is stored.
  Future<GoogleSheetsSecretRead> read() => _serialized(() async {
        final prefs = await _sharedPreferences();
        String? secured;
        try {
          await _ensureFreshInstallCleared(prefs);
          secured = await _secureRead();
        } catch (e, st) {
          _log.warning('Secure storage read failed', e, st);
          return const GoogleSheetsSecretRead(
            '',
            GoogleSheetsSecretStatus.unavailable,
          );
        }
        if ((secured ?? '').isEmpty && (prefs.getBool(savedFlagKey) ?? false)) {
          return const GoogleSheetsSecretRead(
            '',
            GoogleSheetsSecretStatus.lost,
          );
        }
        return GoogleSheetsSecretRead(secured ?? '');
      });

  /// Stores [secret] in secure storage. An empty secret clears it.
  ///
  /// Throws [GoogleSheetsSecretWriteException] if the value could not be
  /// written and read back or the secure copy could not be removed.
  Future<void> write(String secret) => _serialized(() async {
        final prefs = await _sharedPreferences();
        final value = secret.trim();
        if (value.isEmpty) {
          await _clear(prefs);
          return;
        }
        Object? failure;
        var verified = false;
        try {
          await _ensureFreshInstallCleared(prefs);
          verified = await _writeVerified(value);
        } catch (e, st) {
          failure = e;
          _log.warning('Secure storage unavailable', e, st);
        }
        if (!verified) {
          _log.warning('Secure storage write failed; secret not saved');
          await prefs.remove(savedFlagKey);
          throw GoogleSheetsSecretWriteException(
            failure ?? StateError('Secure storage write was not verified'),
          );
        }
        await prefs.setBool(savedFlagKey, true);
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
      throw GoogleSheetsSecretWriteException(failure);
    }
  }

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
      // Already failing; leave nothing behind where possible.
    }
    return false;
  }
}
