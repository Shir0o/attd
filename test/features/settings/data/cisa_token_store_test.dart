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

  /// Stores something other than what was written, as a broken keystore
  /// might.
  bool corruptWrite = false;
  int writes = 0;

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
    if (failDelete) throw Exception('delete failed');
    data.remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const legacyKey = CisaTokenStore.legacyPrefsKey;
  const secureKey = CisaTokenStore.secureKey;

  Future<String?> legacyValue() async =>
      (await SharedPreferences.getInstance()).getString(legacyKey);

  group('CisaTokenStore migration', () {
    test('moves a legacy token to secure storage and deletes the legacy copy',
        () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'legacy-token'});
      final secure = _FakeSecureStorage();

      final token = await CisaTokenStore(secureStorage: secure).read();

      expect(token, 'legacy-token');
      expect(secure.data[secureKey], 'legacy-token');
      expect(await legacyValue(), isNull);
    });

    test('is a no-op once migrated, across restarts', () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'legacy-token'});
      final secure = _FakeSecureStorage();
      await CisaTokenStore(secureStorage: secure).read();
      final writesAfterMigration = secure.writes;

      // A fresh store stands in for the next app launch.
      final token = await CisaTokenStore(secureStorage: secure).read();

      expect(token, 'legacy-token');
      expect(secure.writes, writesAfterMigration);
      expect(await legacyValue(), isNull);
    });

    test('reads an already-migrated token without writing', () async {
      SharedPreferences.setMockInitialValues({});
      final secure = _FakeSecureStorage({secureKey: 'secure-token'});

      expect(
          await CisaTokenStore(secureStorage: secure).read(), 'secure-token');
      expect(secure.writes, 0);
    });

    test('returns an empty token when nothing is stored', () async {
      SharedPreferences.setMockInitialValues({});
      expect(
          await CisaTokenStore(secureStorage: _FakeSecureStorage()).read(), '');
    });

    test('keeps the legacy token when the secure write fails, then retries',
        () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'legacy-token'});
      final secure = _FakeSecureStorage()..failWrite = true;
      final store = CisaTokenStore(secureStorage: secure);

      expect(await store.read(), 'legacy-token');
      expect(await legacyValue(), 'legacy-token');
      expect(secure.data, isEmpty);

      secure.failWrite = false;
      expect(await store.read(), 'legacy-token');
      expect(secure.data[secureKey], 'legacy-token');
      expect(await legacyValue(), isNull);
    });

    test('keeps the legacy token when the read-back does not match', () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'legacy-token'});
      final secure = _FakeSecureStorage()..corruptWrite = true;

      expect(
          await CisaTokenStore(secureStorage: secure).read(), 'legacy-token');
      expect(await legacyValue(), 'legacy-token');
      // The bad copy is removed so it cannot win over the legacy token.
      expect(secure.data, isEmpty);
    });

    test('falls back to the legacy token when secure storage cannot be read',
        () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'legacy-token'});
      final secure = _FakeSecureStorage()..failRead = true;

      expect(
          await CisaTokenStore(secureStorage: secure).read(), 'legacy-token');
      expect(await legacyValue(), 'legacy-token');
    });

    test('finishes an interrupted migration by removing the legacy copy',
        () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'same-token'});
      final secure = _FakeSecureStorage({secureKey: 'same-token'});

      expect(await CisaTokenStore(secureStorage: secure).read(), 'same-token');
      expect(await legacyValue(), isNull);
      expect(secure.writes, 0);
    });

    test('prefers a newer legacy token over an older secure one', () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'newer-token'});
      final secure = _FakeSecureStorage({secureKey: 'older-token'});

      expect(await CisaTokenStore(secureStorage: secure).read(), 'newer-token');
      expect(secure.data[secureKey], 'newer-token');
      expect(await legacyValue(), isNull);
    });

    test('drops an empty legacy value', () async {
      SharedPreferences.setMockInitialValues({legacyKey: ''});
      final secure = _FakeSecureStorage();

      expect(await CisaTokenStore(secureStorage: secure).read(), '');
      expect(await legacyValue(), isNull);
      expect(secure.writes, 0);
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

    test('write keeps the token in the legacy store if secure storage fails',
        () async {
      SharedPreferences.setMockInitialValues({});
      final secure = _FakeSecureStorage()..failWrite = true;
      final store = CisaTokenStore(secureStorage: secure);

      await store.write('new-token');
      expect(await legacyValue(), 'new-token');

      secure.failWrite = false;
      expect(await store.read(), 'new-token');
      expect(secure.data[secureKey], 'new-token');
      expect(await legacyValue(), isNull);
    });

    test('clear removes the token from both stores', () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'legacy-token'});
      final secure = _FakeSecureStorage({secureKey: 'secure-token'});
      final store = CisaTokenStore(secureStorage: secure);

      await store.clear();

      expect(secure.data, isEmpty);
      expect(await legacyValue(), isNull);
      expect(await store.read(), '');
    });

    test('writing an empty token clears both stores', () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'legacy-token'});
      final secure = _FakeSecureStorage({secureKey: 'secure-token'});

      await CisaTokenStore(secureStorage: secure).write('');

      expect(secure.data, isEmpty);
      expect(await legacyValue(), isNull);
    });

    test('clear still removes the legacy copy if the secure delete fails',
        () async {
      SharedPreferences.setMockInitialValues({legacyKey: 'legacy-token'});
      final secure = _FakeSecureStorage()..failDelete = true;

      await CisaTokenStore(secureStorage: secure).clear();

      expect(await legacyValue(), isNull);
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
