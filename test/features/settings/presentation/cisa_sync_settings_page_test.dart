import 'package:attendance_tracker/features/settings/data/cisa_sync_service.dart';
import 'package:attendance_tracker/features/settings/data/cisa_token_store.dart';
import 'package:attendance_tracker/features/settings/presentation/cisa_sync_settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSecureStorage extends Fake implements FlutterSecureStorage {
  _FakeSecureStorage(this.data);

  final Map<String, String> data;
  bool failRead = false;
  bool failDelete = false;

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
    data[key] = value!;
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
  const url = 'https://cisa.example.org/api/intake';
  final urlField = find.byKey(const ValueKey('cisa_sync_url_field'));
  final tokenField = find.byKey(const ValueKey('cisa_sync_token_field'));

  Future<void> pumpPage(WidgetTester tester, _FakeSecureStorage secure) async {
    await tester.pumpWidget(MaterialApp(
      home: CisaSyncSettingsPage(
        cisaSyncService: CisaSyncService(
          tokenStore: CisaTokenStore(secureStorage: secure),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({
      CisaSyncService.keyCisaSyncUrl: url,
      CisaTokenStore.installMarkerKey: true,
      CisaTokenStore.savedFlagKey: true,
    });
  });

  testWidgets('editing the URL after a failed token read keeps the token',
      (tester) async {
    final secure = _FakeSecureStorage({CisaTokenStore.secureKey: 'real-token'})
      ..failRead = true;
    await pumpPage(tester, secure);

    expect(find.textContaining('Could not read the saved token'),
        findsOneWidget);

    await tester.enterText(urlField, 'https://cisa.example.org/new');
    await tester.enterText(tokenField, 'typed');
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(CisaSyncService.keyCisaSyncUrl),
        'https://cisa.example.org/new');
    expect(secure.data[CisaTokenStore.secureKey], 'real-token');
    expect(prefs.getString(CisaTokenStore.legacyPrefsKey), isNull);
  });

  testWidgets('editing the URL does not touch the token', (tester) async {
    final secure = _FakeSecureStorage({CisaTokenStore.secureKey: 'real-token'});
    await pumpPage(tester, secure);

    secure.failDelete = true; // Any token write or clear would now show up.
    await tester.enterText(urlField, '');
    await tester.pumpAndSettle();

    expect(secure.data[CisaTokenStore.secureKey], 'real-token');
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('asks for the token again after secure storage was reset',
      (tester) async {
    final secure = _FakeSecureStorage({});
    await pumpPage(tester, secure);

    expect(find.textContaining('could not be recovered'), findsOneWidget);

    await tester.enterText(tokenField, 'new-token');
    await tester.pumpAndSettle();

    expect(find.textContaining('could not be recovered'), findsNothing);
    expect(secure.data[CisaTokenStore.secureKey], 'new-token');
  });

  testWidgets('shows an error when the token cannot be cleared',
      (tester) async {
    final secure = _FakeSecureStorage({CisaTokenStore.secureKey: 'real-token'});
    await pumpPage(tester, secure);

    secure.failDelete = true;
    await tester.tap(find.byTooltip('Clear Token'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not remove the Sync Token'),
        findsOneWidget);
  });
}
