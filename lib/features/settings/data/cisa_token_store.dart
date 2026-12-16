import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/logging/app_logger.dart';

final _log = AppLogger('CisaTokenStore');

/// Keeps the CISA sync token in platform secure storage (Keychain on iOS,
/// Keystore-backed encryption on Android) instead of plain
/// `SharedPreferences`.
///
/// Older versions kept the token in `SharedPreferences` under
/// [legacyPrefsKey]. Any value still there is treated as the newest copy:
/// it is moved into secure storage, read back to verify, and only then
/// removed from `SharedPreferences`. If secure storage fails, the token is
/// kept where it is so sync keeps working, and the move is retried on the
/// next read. The token value is never logged.
class CisaTokenStore {
  CisaTokenStore({FlutterSecureStorage? secureStorage})
      : _secure = secureStorage ?? defaultSecureStorage;

  /// `*_this_device` keeps the Keychain item out of iCloud Keychain and
  /// device backups, in line with `android:allowBackup="false"`.
  static const FlutterSecureStorage defaultSecureStorage = FlutterSecureStorage(
    iOptions:
        IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device),
  );

  /// The `SharedPreferences` key older versions stored the token under.
  static const String legacyPrefsKey = 'cisa_sync_token';

  /// The secure storage key the token is stored under.
  static const String secureKey = 'cisa_sync_token';

  final FlutterSecureStorage _secure;

  // Settings saves on every keystroke, and several screens each hold their
  // own store. Run every store's operations one at a time so a write's
  // read-back never sees a later write.
  static Future<void> _queue = Future<void>.value();

  Future<T> _serialized<T>(Future<T> Function() op) {
    final result = _queue.then((_) => op());
    _queue = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  /// Returns the stored token, or an empty string if none is stored.
  ///
  /// Migrates a token left in `SharedPreferences` by an older version.
  Future<String> read() => _serialized(() async {
        final prefs = await SharedPreferences.getInstance();
        final legacy = prefs.getString(legacyPrefsKey);

        String? secured;
        try {
          secured = await _secure.read(key: secureKey);
        } catch (e, st) {
          _log.warning('Secure storage read failed; using legacy copy', e, st);
          return legacy ?? '';
        }

        if (legacy == null) return secured ?? '';

        if (legacy.isEmpty || legacy == secured) {
          // Nothing to move, or an earlier move finished everything but the
          // cleanup.
          await prefs.remove(legacyPrefsKey);
          return secured ?? '';
        }

        if (await _writeVerified(legacy)) {
          await prefs.remove(legacyPrefsKey);
          _log.info('Moved CISA sync token to secure storage');
        } else {
          _log.warning('Could not move CISA sync token; kept legacy copy');
        }
        return legacy;
      });

  /// Stores [token]. An empty token clears it from both stores.
  Future<void> write(String token) => _serialized(() async {
        final prefs = await SharedPreferences.getInstance();
        if (token.isEmpty) {
          await _clear(prefs);
          return;
        }
        if (await _writeVerified(token)) {
          await prefs.remove(legacyPrefsKey);
        } else {
          // Secure storage is unavailable on this device. Keep the token
          // where older versions kept it rather than lose it; the next read
          // retries the move.
          _log.warning(
              'Secure storage write failed; kept token in legacy store');
          await prefs.setString(legacyPrefsKey, token);
        }
      });

  /// Removes the token from secure storage and from `SharedPreferences`.
  Future<void> clear() => _serialized(() async {
        await _clear(await SharedPreferences.getInstance());
      });

  Future<void> _clear(SharedPreferences prefs) async {
    try {
      await _secure.delete(key: secureKey);
    } catch (e, st) {
      _log.warning('Secure storage delete failed', e, st);
    }
    await prefs.remove(legacyPrefsKey);
  }

  /// Writes [value] and reads it back. Returns false, leaving no secure copy
  /// behind where possible, if either step fails or the values differ.
  Future<bool> _writeVerified(String value) async {
    try {
      await _secure.write(key: secureKey, value: value);
      if (await _secure.read(key: secureKey) == value) return true;
    } catch (e, st) {
      _log.warning('Secure storage write failed', e, st);
    }
    try {
      await _secure.delete(key: secureKey);
    } catch (_) {
      // Already failing; the legacy copy stays authoritative.
    }
    return false;
  }
}
