import 'package:attendance_tracker/features/settings/data/google_sheets_secret_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> data = {};
  bool failRead = false;
  bool failWrite = false;
  bool failDelete = false;
  bool corruptWrite = false;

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

  const secureKey = GoogleSheetsSecretStore.secureKey;
  const savedFlag = GoogleSheetsSecretStore.savedFlagKey;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('empty store reads as an empty ok secret', () async {
    final read = await GoogleSheetsSecretStore(
      secureStorage: _FakeSecureStorage(),
    ).read();

    expect(read.secret, '');
    expect(read.status, GoogleSheetsSecretStatus.ok);
  });

  test('writes and reads the secret through secure storage only', () async {
    final secure = _FakeSecureStorage();
    final store = GoogleSheetsSecretStore(secureStorage: secure);

    await store.write('  my-secret  ');

    expect(secure.data[secureKey], 'my-secret');
    final read = await store.read();
    expect(read.secret, 'my-secret');
    expect(read.status, GoogleSheetsSecretStatus.ok);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(savedFlag), isTrue);
    for (final key in prefs.getKeys()) {
      expect(prefs.get(key), isNot('my-secret'));
    }
  });

  test('writing an empty secret deletes the secure copy', () async {
    final secure = _FakeSecureStorage()..data[secureKey] = 'old-secret';
    final store = GoogleSheetsSecretStore(secureStorage: secure);

    await store.write('');

    expect(secure.data.containsKey(secureKey), isFalse);
    expect((await store.read()).secret, '');
  });

  test('failed write throws and leaves nothing stored', () async {
    final secure = _FakeSecureStorage()..failWrite = true;
    final store = GoogleSheetsSecretStore(secureStorage: secure);

    await expectLater(
      store.write('my-secret'),
      throwsA(isA<GoogleSheetsSecretWriteException>()),
    );
    expect(secure.data, isEmpty);
  });

  test('unverified write throws', () async {
    final secure = _FakeSecureStorage()..corruptWrite = true;
    final store = GoogleSheetsSecretStore(secureStorage: secure);

    await expectLater(
      store.write('my-secret'),
      throwsA(isA<GoogleSheetsSecretWriteException>()),
    );
    expect(secure.data, isEmpty);
  });

  test('unreadable secure storage reports unavailable', () async {
    final secure = _FakeSecureStorage()..failRead = true;

    final read = await GoogleSheetsSecretStore(secureStorage: secure).read();

    expect(read.secret, '');
    expect(read.status, GoogleSheetsSecretStatus.unavailable);
  });

  test('missing secret after a saved write reports lost', () async {
    SharedPreferences.setMockInitialValues({
      GoogleSheetsSecretStore.installMarkerKey: true,
      savedFlag: true,
    });
    final secure = _FakeSecureStorage();

    final read = await GoogleSheetsSecretStore(secureStorage: secure).read();

    expect(read.secret, '');
    expect(read.status, GoogleSheetsSecretStatus.lost);
  });

  test('ensureFreshInstallCleared removes a secure copy at startup', () async {
    final secure = _FakeSecureStorage()..data[secureKey] = 'previous-install';
    final store = GoogleSheetsSecretStore(secureStorage: secure);

    await store.ensureFreshInstallCleared();

    expect(secure.data.containsKey(secureKey), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(GoogleSheetsSecretStore.installMarkerKey), isTrue);
  });

  test('ensureFreshInstallCleared does not throw on secure storage errors',
      () async {
    final secure = _FakeSecureStorage()
      ..data[secureKey] = 'previous-install'
      ..failDelete = true;
    final store = GoogleSheetsSecretStore(secureStorage: secure);

    await store.ensureFreshInstallCleared();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(GoogleSheetsSecretStore.installMarkerKey),
        isNot(isTrue));
  });
}
