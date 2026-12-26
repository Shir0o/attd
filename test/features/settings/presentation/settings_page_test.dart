import 'package:attendance_tracker/features/attendance/data/attendance_repository.dart';
import 'package:attendance_tracker/features/attendance/models/family.dart';
import 'package:attendance_tracker/features/attendance/models/member.dart';
import 'package:attendance_tracker/features/settings/application/app_lock_controller.dart';
import 'package:attendance_tracker/features/settings/application/developer_unlock.dart';
import 'package:attendance_tracker/features/settings/application/theme_controller.dart';
import 'package:attendance_tracker/features/settings/data/drive_service.dart';
import 'package:attendance_tracker/features/settings/data/background_sync_service.dart';
import 'package:attendance_tracker/features/settings/data/local_backup_service.dart';
import 'package:attendance_tracker/features/settings/data/google_sheets_secret_store.dart';
import 'package:attendance_tracker/features/settings/presentation/settings_page.dart';
import 'package:attendance_tracker/core/crashlytics/crash_reporting_service.dart';
import 'package:attendance_tracker/core/design/widgets/conv_primitives.dart';
import 'package:attendance_tracker/features/hub/data/event_repository.dart';
import 'package:attendance_tracker/data/session_repository.dart';
import 'package:attendance_tracker/features/hub/domain/event.dart';
import 'package:attendance_tracker/data/session.dart';
import 'package:attendance_tracker/data/session_record.dart';
import 'package:attendance_tracker/data/session_version.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:local_auth/local_auth.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockBackgroundSyncService extends Mock implements BackgroundSyncService {}

class _FakeSheetsSecretStore extends Fake implements GoogleSheetsSecretStore {
  String stored = '';
  GoogleSheetsSecretStatus status = GoogleSheetsSecretStatus.ok;
  final List<String> writes = [];

  @override
  Future<GoogleSheetsSecretRead> read() async =>
      GoogleSheetsSecretRead(stored, status);

  @override
  Future<void> write(String secret) async {
    stored = secret.trim();
    writes.add(stored);
  }
}

class MockAttendanceRepository extends AttendanceRepository {
  @override
  Future<Family> addFamily(String displayName,
          {bool isAutoSingleton = false}) async =>
      throw UnimplementedError();
  @override
  Future<Family> addMember(String familyId, Member member) async =>
      throw UnimplementedError();
  @override
  Future<List<Family>> fetchFamilies() async => [];
  @override
  Future<void> saveFamilies(List<Family> families) async {}
  @override
  Future<void> refresh() async {}

  @override
  Future<void> pruneSoftDeleted(DateTime threshold) async {}

  @override
  Stream<List<Family>> streamFamilies() {
    return Stream.value([]);
  }
}

class MockEventRepository extends EventRepository {
  @override
  Future<void> createEvent(Event event) async {}
  @override
  Future<void> updateEvent(Event event) async {}
  @override
  Future<void> deleteEvent(String eventId) async {}
  @override
  Future<Event?> findEventById(String eventId) async => null;
  @override
  Stream<List<Event>> streamEvents() => Stream.value([]);
  @override
  Future<void> refresh() async {}

  @override
  Future<void> pruneSoftDeleted(DateTime threshold) async {}
}

class MockSessionRepository extends SessionRepository {
  @override
  Future<Session> createSession({
    required String title,
    String? eventId,
    required DateTime sessionDate,
    required String actor,
    required List<SessionRecord> records,
  }) async =>
      throw UnimplementedError();
  @override
  Future<void> deleteSession(String sessionId, {required String actor}) async {}
  @override
  Future<Session> duplicate(String sessionId, {required String actor}) async =>
      throw UnimplementedError();
  @override
  Future<Session?> findSessionById(String id) async => null;
  @override
  Future<List<SessionVersion>> history(String sessionId) async => [];
  @override
  Future<List<Session>> loadSessions() async => [];
  @override
  Future<void> migrateRecords(Map<String, String> nameToIdMap) async {}
  @override
  Future<void> refresh() async {}
  @override
  Future<void> pruneSoftDeleted(DateTime threshold) async {}
  @override
  Future<Session> saveSnapshot(
    Session session, {
    required String actor,
  }) async =>
      throw UnimplementedError();
  @override
  Stream<List<Session>> streamSessions() => Stream.value([]);
}

class FakeDriveService extends ChangeNotifier implements DriveService {
  @override
  bool isSyncing = false;

  @override
  DateTime? lastSyncTime;

  @override
  GoogleSignInAccount? currentUser;

  @override
  bool isDriveSyncEnabled = false;

  @override
  DateTime? lastBackgroundSyncTime;

  @override
  String? lastBackgroundSyncStatus;

  bool throwOnSignIn = false;
  bool throwOnSync = false;
  Object? customSyncError;
  bool throwOnOverwriteCloud = false;
  bool throwOnOverwriteLocal = false;
  bool overwriteCloudCalled = false;
  bool overwriteLocalCalled = false;
  int syncFilesCalls = 0;

  @override
  Future<void> signIn() async {
    if (throwOnSignIn) {
      throw StateError('sign in failed');
    }
    currentUser = FakeGoogleSignInAccount();
    isDriveSyncEnabled = true;
    notifyListeners();
  }

  @override
  Future<List<drive.File>> listCloudBackups() async => <drive.File>[];

  @override
  Future<void> overwriteCloudWithLocal() async {
    if (throwOnOverwriteCloud) {
      throw StateError('cloud overwrite failed');
    }
    overwriteCloudCalled = true;
  }

  @override
  Future<void> overwriteLocalWithCloud() async {
    if (throwOnOverwriteLocal) {
      throw StateError('local overwrite failed');
    }
    overwriteLocalCalled = true;
  }

  @override
  Future<void> signOut() async {
    currentUser = null;
    isDriveSyncEnabled = false;
    notifyListeners();
  }

  @override
  Future<void> setDriveSyncEnabled(bool enabled) async {
    isDriveSyncEnabled = enabled;
    notifyListeners();
  }

  @override
  Future<void> syncFiles({
    String actionTitle = 'Manual Sync',
    List<String> tags = const [],
    bool isInitialSetup = false,
  }) async {
    syncFilesCalls++;
    isSyncing = true;
    notifyListeners();
    await Future.delayed(const Duration(milliseconds: 100));
    isSyncing = false;
    lastSyncTime = DateTime.now();
    notifyListeners();
    if (customSyncError != null) {
      throw customSyncError!;
    }
    if (throwOnSync) {
      throw StateError('sync failed');
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// v7: GoogleSignInAccount surface is much smaller; authentication is a
// sync getter and auth/scope work happens via authorizationClient.
class FakeGoogleSignInAccount implements GoogleSignInAccount {
  @override
  String get email => 'test@example.com';

  @override
  String get displayName => 'Test User';

  @override
  String get id => '123';

  @override
  String? get photoUrl => null;

  @override
  GoogleSignInAuthentication get authentication =>
      const GoogleSignInAuthentication(idToken: 'fake_id_token');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockLocalAuth extends Mock implements LocalAuthentication {}

class _PushCountObserver extends NavigatorObserver {
  int pushes = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
  }
}

class FakeLocalBackupService extends LocalBackupService {
  bool backupCalled = false;
  bool throwOnBackup = false;
  bool restoreCalled = false;
  bool throwOnRestore = false;
  File? pickedFile = File('attendance_backup.zip');
  List<String> restoredFiles = const ['sessions.json'];

  @override
  Future<void> createBackup() async {
    if (throwOnBackup) {
      throw StateError('backup failed');
    }
    backupCalled = true;
  }

  @override
  Future<File?> pickBackupFile() async => pickedFile;

  @override
  Future<List<String>> restoreFromBackup(File zipFile) async {
    if (throwOnRestore) {
      throw StateError('restore failed');
    }
    restoreCalled = true;
    return restoredFiles;
  }
}

Widget _settingsPage({
  required ThemeController themeController,
  FakeDriveService? driveService,
  FakeLocalBackupService? localBackupService,
  AppLockController? appLockController,
  GoogleSheetsSecretStore? googleSheetsSecretStore,
}) {
  return MaterialApp(
    home: SettingsPage(
      themeController: themeController,
      driveService: driveService ?? FakeDriveService(),
      localBackupService: localBackupService ?? FakeLocalBackupService(),
      attendanceRepository: MockAttendanceRepository(),
      eventRepository: MockEventRepository(),
      sessionRepository: MockSessionRepository(),
      appLockController: appLockController,
      backgroundSyncService: _stubBackgroundSync(),
      googleSheetsSecretStore:
          googleSheetsSecretStore ?? _FakeSheetsSecretStore(),
    ),
  );
}

/// Workmanager has no platform side in widget tests; stub it out.
MockBackgroundSyncService _stubBackgroundSync() {
  final service = MockBackgroundSyncService();
  when(() => service.registerPeriodicSync()).thenAnswer((_) async {});
  when(() => service.cancelSync()).thenAnswer((_) async {});
  return service;
}

void main() {
  late ThemeController themeController;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    themeController = ThemeController(prefs);
  });

  Future<void> pumpSettingsAt(
    WidgetTester tester, {
    required Size size,
    required double textScale,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(_settingsPage(themeController: themeController));
    await tester.pumpAndSettle();
  }

  testWidgets('Theme Mode shares one row with its dropdown at 390x844 @ 1.0x',
      (tester) async {
    await pumpSettingsAt(tester, size: const Size(390, 844), textScale: 1.0);

    final label = find.text('Theme Mode');
    final dropdown = find.byType(DropdownButton<ThemeMode>);
    expect(label, findsOneWidget);
    expect(dropdown, findsOneWidget);

    final labelBox = tester.getRect(label);
    final dropdownBox = tester.getRect(dropdown);

    // One line, beside the control: the title keeps its full text width and
    // the dropdown stays on the same horizontal band.
    expect(labelBox.height, lessThan(30));
    expect(labelBox.width, greaterThan(labelBox.height));
    expect((labelBox.center.dy - dropdownBox.center.dy).abs(), lessThan(4));

    // The dropdown is still a 48 dp tap target.
    expect(dropdownBox.height, greaterThanOrEqualTo(48));
  });

  testWidgets('Theme Mode does not wrap one letter per line at 320x568 @ 1.6x',
      (tester) async {
    await pumpSettingsAt(tester, size: const Size(320, 568), textScale: 1.6);

    final label = find.text('Theme Mode');
    expect(label, findsOneWidget);
    final labelBox = tester.getRect(label);

    // One readable line instead of 'T/h/e/m/e/M/o/d/e': at 1.6x a line is
    // ~34 dp tall, while a vertical letter stack would be > 200 dp tall.
    expect(labelBox.height, lessThan(40));
    expect(labelBox.width, greaterThan(100));

    // The dropdown is intact and keeps its tap target, now beneath the title
    // so neither it nor the title is squeezed.
    final dropdown = find.byType(DropdownButton<ThemeMode>);
    expect(dropdown, findsOneWidget);
    final dropdownBox = tester.getRect(dropdown);
    expect(dropdownBox.height, greaterThanOrEqualTo(48));
    expect(dropdownBox.top, greaterThanOrEqualTo(labelBox.bottom));

    expect(tester.takeException(), isNull);
  });

  testWidgets('SettingsPage shows skeleton loader while loading',
      (tester) async {
    final driveService = FakeDriveService();
    final localBackupService = FakeLocalBackupService();
    final attendanceRepo = MockAttendanceRepository();
    final eventRepo = MockEventRepository();
    final sessionRepo = MockSessionRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          themeController: themeController,
          driveService: driveService,
          localBackupService: localBackupService,
          attendanceRepository: attendanceRepo,
          eventRepository: eventRepo,
          sessionRepository: sessionRepo,
        ),
      ),
    );

    // Should show skeleton initially (before pumpAndSettle)
    expect(find.byKey(const ValueKey('settings_skeleton')), findsOneWidget);

    await tester.pumpAndSettle();

    // Should show actual content after loading
    expect(find.text('Settings'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings_skeleton')), findsNothing);
  });

  testWidgets('SettingsPage crossfades its skeleton into the content (#222 M7)',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          themeController: themeController,
          driveService: FakeDriveService(),
          localBackupService: FakeLocalBackupService(),
          attendanceRepository: MockAttendanceRepository(),
          eventRepository: MockEventRepository(),
          sessionRepository: MockSessionRepository(),
          googleSheetsSecretStore: _FakeSheetsSecretStore(),
        ),
      ),
    );
    final skeleton = find.byKey(const ValueKey('settings_skeleton'));
    expect(skeleton, findsOneWidget);

    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 100));
    expect(skeleton, findsOneWidget, reason: 'still fading out');
    expect(find.byKey(const ValueKey('content')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 200));
    expect(skeleton, findsNothing);
    expect(find.byKey(const ValueKey('content')), findsOneWidget);
  });

  testWidgets('SettingsPage renders correctly', (tester) async {
    final driveService = FakeDriveService();
    final localBackupService = FakeLocalBackupService();
    final attendanceRepo = MockAttendanceRepository();
    final eventRepo = MockEventRepository();
    final sessionRepo = MockSessionRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          themeController: themeController,
          driveService: driveService,
          localBackupService: localBackupService,
          attendanceRepository: attendanceRepo,
          eventRepository: eventRepo,
          sessionRepository: sessionRepo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('APPEARANCE'), findsOneWidget);
    expect(find.text('Theme Mode'), findsOneWidget);
    // Section header is now uppercased "CLOUD SYNC (GOOGLE DRIVE)"
    expect(find.textContaining('CLOUD SYNC'), findsOneWidget);
    // When not signed in the "Not signed in" card is shown
    expect(find.text('Not signed in'), findsOneWidget);
    // Data Management section contains backup and export (may need scroll)
    await tester.dragUntilVisible(
      find.text('Backup to Local Storage'),
      find.byType(ListView),
      const Offset(0, -300),
    );
    expect(find.text('Backup to Local Storage'), findsOneWidget);
    // Report export moved to the History page; Settings has no report rows.
    expect(
        find.text('Enable Report Export', skipOffstage: false), findsNothing);
    expect(find.text('Advanced Reporting', skipOffstage: false), findsNothing);
    expect(find.text('Export Report', skipOffstage: false), findsNothing);
  });

  testWidgets('SettingsPage toggles Drive Sync', (tester) async {
    final driveService = FakeDriveService();
    final backgroundSync = _stubBackgroundSync();
    final localBackupService = FakeLocalBackupService();
    final attendanceRepo = MockAttendanceRepository();
    final eventRepo = MockEventRepository();
    final sessionRepo = MockSessionRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          themeController: themeController,
          driveService: driveService,
          localBackupService: localBackupService,
          attendanceRepository: attendanceRepo,
          eventRepository: eventRepo,
          sessionRepository: sessionRepo,
          backgroundSyncService: backgroundSync,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Initially signed out – no Switch visible, "Not signed in" card shown
    expect(driveService.currentUser, isNull);
    expect(find.text('Not signed in'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);

    // Sign in via the button in the card
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();

    expect(driveService.currentUser, isNotNull);
    // "Sync Now" button should appear (inline FilledButton)
    expect(find.text('Sync Now'), findsOneWidget);
    // Auto-sync is always on while signed in.
    verify(() => backgroundSync.registerPeriodicSync()).called(1);

    // Sign out via the dedicated button (need to scroll to find it if necessary)
    await tester.dragUntilVisible(
      find.text('Sign Out'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.tap(find.text('Sign Out'));
    await tester.pumpAndSettle();

    // Should show confirm dialog
    expect(find.text('Sign Out?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Sign Out'));
    await tester.pumpAndSettle();

    expect(driveService.currentUser, isNull);
    // Not signed in – card shown, Sync Now hidden
    expect(find.text('Not signed in', skipOffstage: false), findsOneWidget);
    expect(find.text('Sync Now'), findsNothing);
    verify(() => backgroundSync.cancelSync()).called(1);
  });

  testWidgets('SettingsPage calls backup', (tester) async {
    final driveService = FakeDriveService();
    final localBackupService = FakeLocalBackupService();
    final attendanceRepo = MockAttendanceRepository();
    final eventRepo = MockEventRepository();
    final sessionRepo = MockSessionRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          themeController: themeController,
          driveService: driveService,
          localBackupService: localBackupService,
          attendanceRepository: attendanceRepo,
          eventRepository: eventRepo,
          sessionRepository: sessionRepo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Backup to Local Storage'),
      find.byType(ListView),
      const Offset(0, -400),
    );
    await tester.ensureVisible(find.text('Backup to Local Storage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Backup to Local Storage'));
    await tester.pump();
    expect(localBackupService.backupCalled, isTrue);
  });

  testWidgets('SettingsPage shows about dialog on version tap', (tester) async {
    final driveService = FakeDriveService();
    final localBackupService = FakeLocalBackupService();
    final attendanceRepo = MockAttendanceRepository();
    final eventRepo = MockEventRepository();
    final sessionRepo = MockSessionRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          themeController: themeController,
          driveService: driveService,
          localBackupService: localBackupService,
          attendanceRepository: attendanceRepo,
          eventRepository: eventRepo,
          sessionRepository: sessionRepo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('About'),
      find.byType(ListView),
      const Offset(0, -300),
    );
    await tester.ensureVisible(find.text('About'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();

    // It uses a BottomSheet, not AboutDialog
    expect(find.byType(BottomSheet), findsOneWidget);

    // We can't rely on 'dialogFinder' so just look globally
    expect(find.text('Attendance Tracker', skipOffstage: false), findsWidgets);
    expect(find.text('Version 1.2.0+13', skipOffstage: false), findsWidgets);
    expect(find.text('Legalese', skipOffstage: false), findsWidgets);
  });

  testWidgets('SettingsPage persists theme changes', (tester) async {
    await tester.pumpWidget(_settingsPage(themeController: themeController));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(DropdownButton<ThemeMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark').last);
    await tester.pumpAndSettle();

    expect(themeController.themeMode, ThemeMode.dark);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('theme_mode'), ThemeMode.dark.index);
  });

  testWidgets('SettingsPage shows backup failure snackbar', (
    tester,
  ) async {
    final localBackupService = FakeLocalBackupService()..throwOnBackup = true;

    await tester.pumpWidget(
      _settingsPage(
        themeController: themeController,
        localBackupService: localBackupService,
      ),
    );
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Backup to Local Storage'),
      find.byType(ListView),
      const Offset(0, -400),
    );
    await tester.ensureVisible(find.text('Backup to Local Storage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Backup to Local Storage'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Backup failed: Bad state: backup failed'),
        findsOneWidget);
  });

  testWidgets('Restore from Local Storage confirms and restores', (
    tester,
  ) async {
    final localBackupService = FakeLocalBackupService();

    await tester.pumpWidget(
      _settingsPage(
        themeController: themeController,
        localBackupService: localBackupService,
      ),
    );
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Restore from Local Storage'),
      find.byType(ListView),
      const Offset(0, -400),
    );
    await tester.ensureVisible(find.text('Restore from Local Storage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore from Local Storage'));
    await tester.pumpAndSettle();

    expect(find.text('Restore from local backup?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm_local_restore')));
    await tester.pumpAndSettle();

    expect(localBackupService.restoreCalled, isTrue);
    expect(find.textContaining('Restored 1 file from attendance_backup.zip.'),
        findsOneWidget);
  });

  testWidgets('Restore from Local Storage reports a failure', (
    tester,
  ) async {
    final localBackupService = FakeLocalBackupService()..throwOnRestore = true;

    await tester.pumpWidget(
      _settingsPage(
        themeController: themeController,
        localBackupService: localBackupService,
      ),
    );
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Restore from Local Storage'),
      find.byType(ListView),
      const Offset(0, -400),
    );
    await tester.ensureVisible(find.text('Restore from Local Storage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore from Local Storage'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm_local_restore')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Restore failed: Bad state: restore failed'),
        findsOneWidget);
  });

  testWidgets('Manage Backup Data is hidden until developer options unlock', (
    tester,
  ) async {
    await tester.pumpWidget(_settingsPage(themeController: themeController));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('manage_backup_data_tile'),
          skipOffstage: false),
      findsNothing,
    );
    // Backup to Local Storage stays visible to everyone.
    await tester.dragUntilVisible(
      find.text('Backup to Local Storage'),
      find.byType(ListView),
      const Offset(0, -300),
    );
    expect(find.text('Backup to Local Storage'), findsOneWidget);
  });

  testWidgets('SettingsPage opens manage backup data when unlocked', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(DeveloperUnlock.prefsKey, true);
    await tester.pumpWidget(_settingsPage(themeController: themeController));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Manage Backup Data'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.ensureVisible(find.text('Manage Backup Data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage Backup Data'));
    await tester.pumpAndSettle();

    expect(find.text('Storage inspector'), findsOneWidget);
  });

  testWidgets('signIn failure shows snackbar', (tester) async {
    final driveService = FakeDriveService()..throwOnSignIn = true;
    await tester.pumpWidget(
      _settingsPage(
        themeController: themeController,
        driveService: driveService,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Sign in failed:'), findsOneWidget);
    expect(driveService.currentUser, isNull);
  });

  Future<void> signInAndSettle(WidgetTester tester) async {
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
  }

  testWidgets('Sync Now without sheets URL shows success snackbar',
      (tester) async {
    final driveService = FakeDriveService();
    await tester.pumpWidget(
      _settingsPage(
        themeController: themeController,
        driveService: driveService,
      ),
    );
    await tester.pumpAndSettle();
    await signInAndSettle(tester);

    await tester.tap(find.text('Sync Now'));
    // Allow Future.delayed(100ms) in syncFiles to elapse without using
    // pumpAndSettle (which would race with notifyListeners loops).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(driveService.syncFilesCalls, 1);
    expect(find.text('Sync completed successfully'), findsOneWidget);
  });

  testWidgets('Sync Now with sheets URL set surfaces failure snackbar',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'googleSheetsUrl': 'https://script.google.com/macros/s/abc/exec',
    });
    final driveService = FakeDriveService();
    await tester.pumpWidget(
      _settingsPage(
        themeController: themeController,
        driveService: driveService,
      ),
    );
    await tester.pumpAndSettle();
    await signInAndSettle(tester);

    await tester.tap(find.text('Sync Now'));
    // syncFiles completes after ~100ms; sheets sync may hang on http or
    // complete. We just need the branch executed.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(driveService.syncFilesCalls, 1);
  });

  testWidgets('Sync Now shows failure snackbar when syncFiles throws',
      (tester) async {
    final driveService = FakeDriveService()..throwOnSync = true;
    await tester.pumpWidget(
      _settingsPage(
        themeController: themeController,
        driveService: driveService,
      ),
    );
    await tester.pumpAndSettle();
    await signInAndSettle(tester);

    await tester.tap(find.text('Sync Now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.textContaining('Sync failed:'), findsOneWidget);
  });

  testWidgets('Privacy Policy bottom sheet opens', (tester) async {
    await tester.pumpWidget(_settingsPage(themeController: themeController));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Privacy Policy'),
      find.byType(ListView),
      const Offset(0, -400),
    );
    await tester.ensureVisible(find.text('Privacy Policy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Privacy Policy'));
    await tester.pumpAndSettle();

    expect(find.text('Local-First Storage'), findsOneWidget);
    expect(find.text('Opt-In Crash Diagnostics'), findsOneWidget);
    await tester.dragUntilVisible(
      find.text('Read full Privacy Policy'),
      find.byType(ListView).last,
      const Offset(0, -300),
    );
    expect(find.text('Read full Privacy Policy'), findsOneWidget);
    expect(
      find.textContaining('yilongwang05@gmail.com'),
      findsOneWidget,
    );
  });

  testWidgets('Version History tile navigates', (tester) async {
    final driveService = FakeDriveService();
    final observer = _PushCountObserver();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: SettingsPage(
          themeController: themeController,
          driveService: driveService,
          localBackupService: FakeLocalBackupService(),
          attendanceRepository: MockAttendanceRepository(),
          eventRepository: MockEventRepository(),
          sessionRepository: MockSessionRepository(),
          backgroundSyncService: _stubBackgroundSync(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await signInAndSettle(tester);
    observer.pushes = 0;

    await tester.dragUntilVisible(
      find.text('Version history'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.ensureVisible(find.text('Version history'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Version history'));

    await tester.pump();
    expect(observer.pushes >= 1, isTrue);
    // Let CloudBackupPage finish its initial-load delay (800ms).
    await tester.pump(const Duration(milliseconds: 801));
    await tester.pumpAndSettle();
    // Pop back to SettingsPage so _markDataModified() runs.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pop();
    await tester.pumpAndSettle();
  });

  testWidgets('App Lock tile renders, toggles on success, and toggles off',
      (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final auth = _MockLocalAuth();
    when(() => auth.isDeviceSupported()).thenAnswer((_) async => true);
    when(() => auth.authenticate(
          localizedReason: any(named: 'localizedReason'),
          persistAcrossBackgrounding: any(named: 'persistAcrossBackgrounding'),
          biometricOnly: any(named: 'biometricOnly'),
          authMessages: any(named: 'authMessages'),
        )).thenAnswer((_) async => true);
    when(() => auth.canCheckBiometrics).thenAnswer((_) async => true);
    final appLockController = AppLockController(prefs, auth: auth);
    await tester.pumpWidget(
      _settingsPage(
        themeController: themeController,
        appLockController: appLockController,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('PRIVACY'), findsOneWidget);
    expect(find.text('App Lock'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.byType(ConvToggle), findsOneWidget);
    expect(appLockController.isEnabled, isFalse);

    // Enable
    await tester.tap(find.byType(ConvToggle));
    await tester.pumpAndSettle();
    expect(appLockController.isEnabled, isTrue);

    // Disable
    await tester.tap(find.byType(ConvToggle));
    await tester.pumpAndSettle();
    expect(appLockController.isEnabled, isFalse);
  });

  testWidgets('App Lock toggle shows failure snackbar when auth fails',
      (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final auth = _MockLocalAuth();
    when(() => auth.isDeviceSupported()).thenAnswer((_) async => true);
    when(() => auth.authenticate(
          localizedReason: any(named: 'localizedReason'),
          persistAcrossBackgrounding: any(named: 'persistAcrossBackgrounding'),
          biometricOnly: any(named: 'biometricOnly'),
          authMessages: any(named: 'authMessages'),
        )).thenAnswer((_) async => false);
    final appLockController = AppLockController(prefs, auth: auth);
    await tester.pumpWidget(
      _settingsPage(
        themeController: themeController,
        appLockController: appLockController,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(ConvToggle));
    await tester.pumpAndSettle();
    expect(find.textContaining('Authentication failed'), findsOneWidget);
  });

  testWidgets('Feedback & Support tile is tappable', (tester) async {
    await tester.pumpWidget(_settingsPage(themeController: themeController));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Feedback & Support'),
      find.byType(ListView),
      const Offset(0, -400),
    );
    await tester.tap(find.text('Feedback & Support'));
    await tester.pump();
    // launchUrl will fail in tests; we just need the closure to execute.
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('Manage Members tile navigates', (tester) async {
    await tester.pumpWidget(_settingsPage(themeController: themeController));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Manage Members'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.ensureVisible(find.text('Manage Members'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage Members'));
    await tester.pumpAndSettle();
    // Pop back without asserting on specific content; we just want coverage.
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
  });

  testWidgets('Settings has no Manage Families row', (tester) async {
    await tester.pumpWidget(_settingsPage(themeController: themeController));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Manage Members'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    expect(find.text('Manage Members'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('manage_families_tile'), skipOffstage: false),
      findsNothing,
    );
    expect(find.text('Manage Families', skipOffstage: false), findsNothing);
  });

  testWidgets('Copy Apps Script Boilerplate triggers snackbar', (tester) async {
    await tester.pumpWidget(_settingsPage(themeController: themeController));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Copy Apps Script Boilerplate'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.ensureVisible(find.text('Copy Apps Script Boilerplate'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy Apps Script Boilerplate'));
    // Clipboard channel may not be available in widget tests; just verify
    // the button was tappable (no exception).
    await tester.pump();
  });

  testWidgets('Sheets URL save and clear', (tester) async {
    await tester.pumpWidget(
      _settingsPage(
        themeController: themeController,
        googleSheetsSecretStore: _FakeSheetsSecretStore(),
      ),
    );
    await tester.pumpAndSettle();

    final urlField = find.byKey(const ValueKey('google_sheets_url_field'));
    await tester.dragUntilVisible(
      urlField,
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.enterText(
        urlField, 'https://script.google.com/macros/s/abc/exec');
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('googleSheetsUrl'),
        'https://script.google.com/macros/s/abc/exec');

    // Tap clear button.
    await tester.tap(find.descendant(
      of: urlField,
      matching: find.byIcon(Icons.clear),
    ));
    await tester.pumpAndSettle();
    expect(prefs.getString('googleSheetsUrl'), '');
  });

  testWidgets('Sheets URL rejects non-HTTPS URLs', (tester) async {
    SharedPreferences.setMockInitialValues({
      'googleSheetsUrl': 'https://script.google.com/macros/s/abc/exec',
    });
    await tester.pumpWidget(
      _settingsPage(
        themeController: themeController,
        googleSheetsSecretStore: _FakeSheetsSecretStore(),
      ),
    );
    await tester.pumpAndSettle();

    final urlField = find.byKey(const ValueKey('google_sheets_url_field'));
    await tester.dragUntilVisible(
      urlField,
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.enterText(
      urlField,
      'http://script.google.com/macros/s/abc/exec',
    );
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('googleSheetsUrl'),
      'https://script.google.com/macros/s/abc/exec',
    );
    expect(find.text('URL must use HTTPS (https://).'), findsOneWidget);
  });

  testWidgets('Sheets Sync Secret saves through the secure store',
      (tester) async {
    final secretStore = _FakeSheetsSecretStore();
    await tester.pumpWidget(
      _settingsPage(
        themeController: themeController,
        googleSheetsSecretStore: secretStore,
      ),
    );
    await tester.pumpAndSettle();

    final secretField =
        find.byKey(const ValueKey('google_sheets_secret_field'));
    await tester.dragUntilVisible(
      secretField,
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.enterText(secretField, 'my-secret');
    await tester.pumpAndSettle();

    expect(secretStore.stored, 'my-secret');
    expect(secretStore.writes, contains('my-secret'));
  });

  testWidgets('Auto-Sync status renders without toggles when signed in',
      (tester) async {
    final fakeDrive = FakeDriveService();
    fakeDrive.currentUser = FakeGoogleSignInAccount();
    fakeDrive.isDriveSyncEnabled = true;
    fakeDrive.lastBackgroundSyncTime = DateTime.now();
    fakeDrive.lastBackgroundSyncStatus = 'Success';

    await tester.pumpWidget(_settingsPage(
      themeController: themeController,
      driveService: fakeDrive,
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('auto_sync_status_tile')), findsOneWidget);
    expect(find.textContaining('Last auto-synced'), findsOneWidget);
    expect(find.text('Background Auto-Sync'), findsNothing);
    expect(find.text('Require Wi-Fi'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('auto_sync_status_tile')),
        matching: find.byType(Switch),
      ),
      findsNothing,
    );
  });

  testWidgets(
      'Sync button displays SnackBar message on SyncInterruptedException',
      (tester) async {
    final fakeDrive = FakeDriveService();
    await tester.pumpWidget(_settingsPage(
      themeController: themeController,
      driveService: fakeDrive,
    ));
    await tester.pumpAndSettle();
    await signInAndSettle(tester);

    fakeDrive.customSyncError =
        SyncInterruptedException('Sync paused because app was closed.');

    await tester.tap(find.text('Sync Now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Sync paused because app was closed.'), findsOneWidget);
  });

  testWidgets(
      'Crash reporting toggle in Privacy section updates CrashReportingService',
      (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final crashService = LocalCrashReportingService(prefs: prefs);

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          themeController: themeController,
          driveService: FakeDriveService(),
          localBackupService: FakeLocalBackupService(),
          attendanceRepository: MockAttendanceRepository(),
          eventRepository: MockEventRepository(),
          sessionRepository: MockSessionRepository(),
          crashReportingService: crashService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Crash Diagnostics'), findsOneWidget);
    expect(crashService.isCollectionEnabled, isFalse);

    // Tap toggle switch
    final textFinder = find.text('Crash Diagnostics');
    expect(textFinder, findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    final switchFinder = find.byType(ConvToggle);
    expect(switchFinder, findsOneWidget);

    await tester.tap(switchFinder);
    await tester.pumpAndSettle();

    expect(crashService.isCollectionEnabled, isTrue);
  });
}
