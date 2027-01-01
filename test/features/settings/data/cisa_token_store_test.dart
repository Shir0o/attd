import 'dart:async';

import 'package:attendance_tracker/features/settings/data/cisa_token_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// In-memory secure storage whose operations can be made to fail.
class _FakeSecureStorage extends Fake implements FlutterSecureStorage {
  _FakeSecureStorage([Map<String, String>? initial]) : data = {...?initial};

  final Map<String, String> data;
  bool failRead = false;
  bool failWrite = false;
  bool failDelete = false;

  /// Delete reports success but removes nothing.
  bool silentDeleteFailure = false;

  /// Calls never complete.
  bool hang = false;

  /// Stores something other than what was written, as a broken keystore
  /// might.
  bool corruptWrite = false;
  int writes = 0;

  Future<void> _maybeHang() =>
      hang ? Completer<void>().future : Future<void>.value();

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await _maybeHang();
    if (failRead) throw Exception('read failed');
    return data[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await _maybeHang();
    writes++;
    if (failWrite) throw Exception('write failed');
    data[key] = corruptWrite ? 'garbage' : value!;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await _maybeHang();
    if (failDelete) throw Exception('delete failed');
    if (silentDeleteFailure) return;
    data.remove(key);
  }
}

/// In-memory preferences whose remove() can report failure without removing
/// the value, as a platform store may.
class _FakePrefs extends Fake implements SharedPreferences {
  _FakePrefs(this.values);

  final Map<String, Object> values;

  /// remove() returns false and leaves the value in place.
  bool failRemove = false;

  @override
  String? getString(String key) => values[key] as String?;

  @override
  bool? getBool(String key) => values[key] as bool?;

  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    if (failRemove) return false;
    values.remove(key);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const legacyKey = CisaTokenStore.legacyPrefsKey;
  const secureKey = CisaTokenStore.secureKey;
  const marker = CisaTokenStore.installMarkerKey;
  const savedFlag = CisaTokenStore.savedFlagKey;

  Future<String?> legacyValue() async =>
      (await SharedPreferences.getInstance()).getString(legacyKey);

  /// Prefs of an install that has already run this version once.
  Map<String, Object> installed([Map<String, Object> extra = const {}]) =>
      {marker: true, ...extra};

  group('CisaTokenStore migration', () {
    test('moves a legacy token to secure storage and deletes the legacy copy',
        () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'legacy-token'});
      final secure = _FakeSecureStorage();

      final read = await CisaTokenStore(secureStorage: secure).read();

      expect(read.token, 'legacy-token');
      expect(read.status, CisaTokenStatus.ok);
      expect(secure.data[secureKey], 'legacy-token');
      expect(await legacyValue(), isNull);
    });

    test('is a no-op once migrated, across restarts', () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'legacy-token'});
      final secure = _FakeSecureStorage();
      await CisaTokenStore(secureStorage: secure).read();
      final writesAfterMigration = secure.writes;

      // A fresh store stands in for the next app launch.
      final read = await CisaTokenStore(secureStorage: secure).read();

      expect(read.token, 'legacy-token');
      expect(secure.writes, writesAfterMigration);
      expect(await legacyValue(), isNull);
    });

    test('reads an already-migrated token without writing', () async {
      SharedPreferences.setMockInitialValues(installed());
      final secure = _FakeSecureStorage({secureKey: 'secure-token'});

      expect((await CisaTokenStore(secureStorage: secure).read()).token,
          'secure-token');
      expect(secure.writes, 0);
    });

    test('returns an empty token when nothing is stored', () async {
      SharedPreferences.setMockInitialValues({});
      final read =
          await CisaTokenStore(secureStorage: _FakeSecureStorage()).read();
      expect(read.token, '');
      expect(read.status, CisaTokenStatus.ok);
    });

    test('keeps the legacy token when the secure write fails, then retries',
        () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'legacy-token'});
      final secure = _FakeSecureStorage()..failWrite = true;
      final store = CisaTokenStore(secureStorage: secure);

      expect((await store.read()).token, 'legacy-token');
      expect(await legacyValue(), 'legacy-token');
      expect(secure.data, isEmpty);

      secure.failWrite = false;
      expect((await store.read()).token, 'legacy-token');
      expect(secure.data[secureKey], 'legacy-token');
      expect(await legacyValue(), isNull);
    });

    test('keeps the legacy token when the read-back does not match', () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'legacy-token'});
      final secure = _FakeSecureStorage()..corruptWrite = true;

      expect((await CisaTokenStore(secureStorage: secure).read()).token,
          'legacy-token');
      expect(await legacyValue(), 'legacy-token');
      // The bad copy is removed so it cannot win over the legacy token.
      expect(secure.data, isEmpty);
    });

    test('falls back to the legacy token when secure storage cannot be read',
        () async {
      SharedPreferences.setMockInitialValues(
          installed({legacyKey: 'legacy-token'}));
      final secure = _FakeSecureStorage()..failRead = true;

      final read = await CisaTokenStore(secureStorage: secure).read();
      expect(read.token, 'legacy-token');
      expect(read.status, CisaTokenStatus.ok);
      expect(await legacyValue(), 'legacy-token');
    });

    test('reports a failed read as unavailable, not as an empty token',
        () async {
      SharedPreferences.setMockInitialValues(installed());
      final secure = _FakeSecureStorage({secureKey: 'secure-token'})
        ..failRead = true;

      final read = await CisaTokenStore(secureStorage: secure).read();
      expect(read.token, '');
      expect(read.status, CisaTokenStatus.unavailable);
    });

    test('reports a hung secure storage call as unavailable', () async {
      SharedPreferences.setMockInitialValues(installed());
      final secure = _FakeSecureStorage()..hang = true;

      final read = await CisaTokenStore(
        secureStorage: secure,
        timeout: const Duration(milliseconds: 20),
      ).read();
      expect(read.status, CisaTokenStatus.unavailable);
    });

    test('finishes an interrupted migration by removing the legacy copy',
        () async {
      SharedPreferences.setMockInitialValues(
          installed({legacyKey: 'same-token'}));
      final secure = _FakeSecureStorage({secureKey: 'same-token'});

      expect((await CisaTokenStore(secureStorage: secure).read()).token,
          'same-token');
      expect(await legacyValue(), isNull);
      expect(secure.writes, 0);
    });

    test('prefers a newer legacy token over an older secure one', () async {
      SharedPreferences.setMockInitialValues(
          installed({legacyKey: 'newer-token'}));
      final secure = _FakeSecureStorage({secureKey: 'older-token'});

      expect((await CisaTokenStore(secureStorage: secure).read()).token,
          'newer-token');
      expect(secure.data[secureKey], 'newer-token');
      expect(await legacyValue(), isNull);
    });

    test('treats an empty legacy value as a clear', () async {
      SharedPreferences.setMockInitialValues({legacyKey: ''});
      final secure = _FakeSecureStorage();

      expect((await CisaTokenStore(secureStorage: secure).read()).token, '');
      expect(await legacyValue(), isNull);
      expect(secure.writes, 0);
    });

    test('downgrade, clear, then upgrade does not bring the token back',
        () async {
      // Secure copy from this version; an older version then cleared the
      // token by saving an empty string to the legacy pref.
      SharedPreferences.setMockInitialValues(
          installed({legacyKey: '', savedFlag: true}));
      final secure = _FakeSecureStorage({secureKey: 'old-token'});

      final read = await CisaTokenStore(secureStorage: secure).read();

      expect(read.token, '');
      expect(read.status, CisaTokenStatus.ok);
      expect(secure.data, isEmpty);
      expect(await legacyValue(), isNull);
    });
  });

  group('CisaTokenStore fresh install', () {
    test('deletes a secure copy left by an earlier install', () async {
      // iOS keeps Keychain items across an uninstall; prefs are wiped.
      SharedPreferences.setMockInitialValues({});
      final secure = _FakeSecureStorage({secureKey: 'previous-install'});

      final read = await CisaTokenStore(secureStorage: secure).read();

      expect(read.token, '');
      expect(read.status, CisaTokenStatus.ok);
      expect(secure.data, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(marker), isTrue);
    });

    test('keeps the token once the install marker is set', () async {
      SharedPreferences.setMockInitialValues({});
      final secure = _FakeSecureStorage();
      await CisaTokenStore(secureStorage: secure).write('token');

      expect((await CisaTokenStore(secureStorage: secure).read()).token,
          'token');
    });

    test('ensureFreshInstallCleared removes a secure copy at startup',
        () async {
      SharedPreferences.setMockInitialValues({});
      final secure = _FakeSecureStorage({secureKey: 'previous-install'});

      await CisaTokenStore(secureStorage: secure).ensureFreshInstallCleared();

      expect(secure.data, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(marker), isTrue);
    });

    test('ensureFreshInstallCleared does not throw on secure storage errors',
        () async {
      SharedPreferences.setMockInitialValues({});
      final secure = _FakeSecureStorage({secureKey: 'previous-install'})
        ..failDelete = true;

      await CisaTokenStore(secureStorage: secure).ensureFreshInstallCleared();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(marker), isNot(isTrue));
    });
  });

  group('CisaTokenStore keystore reset', () {
    test('reports a token that vanished from secure storage as lost',
        () async {
      SharedPreferences.setMockInitialValues({});
      final secure = _FakeSecureStorage();
      final store = CisaTokenStore(secureStorage: secure);
      await store.write('token');

      // What resetOnError leaves behind after the Keystore key breaks.
      secure.data.clear();

      final read = await store.read();
      expect(read.token, '');
      expect(read.status, CisaTokenStatus.lost);

      await store.write('re-entered');
      expect((await store.read()).status, CisaTokenStatus.ok);
    });
  });

  group('CisaTokenStore write and clear', () {
    test('write stores the token in secure storage only', () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'old-token'});
      final secure = _FakeSecureStorage();

      await CisaTokenStore(secureStorage: secure).write('new-token');

      expect(secure.data[secureKey], 'new-token');
      expect(await legacyValue(), isNull);
    });

    test(
        'a failed legacy remove after a save throws and does not write the '
        'token to prefs', () async {
      final prefs = _FakePrefs({marker: true, legacyKey: 'old-token'})
        ..failRemove = true;
      final secure = _FakeSecureStorage();
      CisaTokenStore store() => CisaTokenStore(
            secureStorage: secure,
            sharedPreferences: () async => prefs,
          );

      await expectLater(
          store().write('new-token'), throwsA(isA<CisaTokenWriteException>()));

      expect(secure.data[secureKey], 'new-token');
      // The stale legacy copy is not overwritten with the new token.
      expect(prefs.values[legacyKey], 'old-token');
    });

    test('write throws without a legacy copy if secure storage fails',
        () async {
      SharedPreferences.setMockInitialValues({});
      final secure = _FakeSecureStorage()..failWrite = true;
      final store = CisaTokenStore(secureStorage: secure);

      await expectLater(
          store.write('new-token'), throwsA(isA<CisaTokenWriteException>()));
      expect(await legacyValue(), isNull);
      expect(secure.data, isEmpty);

      secure.failWrite = false;
      await store.write('new-token');
      expect((await store.read()).token, 'new-token');
      expect(secure.data[secureKey], 'new-token');
      expect(await legacyValue(), isNull);
    });

    test('clear removes the token from both stores', () async {
      SharedPreferences.setMockInitialValues(
          installed({legacyKey: 'legacy-token'}));
      final secure = _FakeSecureStorage({secureKey: 'secure-token'});
      final store = CisaTokenStore(secureStorage: secure);

      await store.clear();

      expect(secure.data, isEmpty);
      expect(await legacyValue(), isNull);
      expect((await store.read()).token, '');
    });

    test('writing an empty token clears both stores', () async {
      SharedPreferences.setMockInitialValues(
          installed({legacyKey: 'legacy-token'}));
      final secure = _FakeSecureStorage({secureKey: 'secure-token'});

      await CisaTokenStore(secureStorage: secure).write('');

      expect(secure.data, isEmpty);
      expect(await legacyValue(), isNull);
    });

    test('clear throws if the secure delete fails, and the token stays cleared',
        () async {
      SharedPreferences.setMockInitialValues(
          installed({legacyKey: 'legacy-token'}));
      final secure = _FakeSecureStorage({secureKey: 'secure-token'})
        ..failDelete = true;
      final store = CisaTokenStore(secureStorage: secure);

      await expectLater(
          store.clear(), throwsA(isA<CisaTokenClearException>()));
      expect(await legacyValue(), '');

      // The secure copy is still there but is not returned.
      expect((await store.read()).token, '');

      secure.failDelete = false;
      expect((await store.read()).token, '');
      expect(secure.data, isEmpty);
      expect(await legacyValue(), isNull);
    });

    test('a delete that silently fails, again and again, never resurrects the '
        'token', () async {
      SharedPreferences.setMockInitialValues(installed());
      final secure = _FakeSecureStorage({secureKey: 'secure-token'})
        ..silentDeleteFailure = true;
      final store = CisaTokenStore(secureStorage: secure);

      await expectLater(
          store.write(''), throwsA(isA<CisaTokenClearException>()));
      for (var i = 0; i < 3; i++) {
        expect((await CisaTokenStore(secureStorage: secure).read()).token, '');
      }
      expect(await legacyValue(), '');
    });

    test('concurrent writes keep the last token', () async {
      SharedPreferences.setMockInitialValues({});
      final secure = _FakeSecureStorage();
      final store = CisaTokenStore(secureStorage: secure);

      await Future.wait([
        store.write('t'),
        store.write('to'),
        store.write('tok'),
      ]);

      expect(secure.data[secureKey], 'tok');
      expect(await legacyValue(), isNull);
    });
  });
}
