import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:google_fonts/google_fonts.dart';

import 'core/design/app_theme.dart';
import 'data/local_session_repository.dart';
import 'data/session_repository.dart';
import 'features/auth/application/google_auth_service.dart';
import 'features/auth/domain/repositories/auth_repository.dart';
import 'features/attendance/data/attendance_repository.dart';
import 'features/handoff/data/handoff_service.dart';
import 'features/handoff/data/incoming_handoff_files.dart';
import 'features/handoff/presentation/handoff_intake.dart';
import 'features/hub/data/event_repository.dart';
import 'features/hub/data/local_event_repository.dart';
import 'features/hub/presentation/hub_page.dart';
import 'features/onboarding/application/onboarding_controller.dart';
import 'features/onboarding/presentation/onboarding_page.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'features/auth/data/google_sign_in_service.dart';
import 'features/settings/application/app_lock_controller.dart';
import 'features/settings/application/theme_controller.dart';
import 'features/settings/data/drive_service.dart';
import 'features/settings/data/background_sync_service.dart';
import 'features/settings/data/cisa_token_store.dart';
import 'features/settings/data/google_sheets_secret_store.dart';
import 'features/settings/data/local_backup_service.dart';

import 'features/settings/presentation/app_lock_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/maintenance/data_maintenance_service.dart';
import 'core/quick_actions/quick_actions_service.dart';

import 'features/auth/config/google_oauth_config.dart';

import 'firebase_options.dart';

import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'dart:typed_data';
import 'dart:ui';
import 'core/crashlytics/crash_reporting_service.dart';
import 'core/crashlytics/firebase_crash_reporting_service.dart';
import 'core/crashlytics/crash_reporting_consent_dialog.dart';
import 'core/ui/app_error_feedback.dart';
import 'features/reminders/application/attendance_reminder_service.dart';
import 'features/reminders/application/reminder_settings_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  // Load environment variables from .env file
  await dotenv.load(fileName: ".env");

  // Android's FirebaseInitProvider initializes [DEFAULT] natively before Dart
  // runs (CI release builds bundle stub Dart options, which never match the
  // native config). firebase_core then throws [core/duplicate-app]; catch it
  // and fall back to the existing native app.
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } on FirebaseException catch (e) {
    if (e.code != 'duplicate-app') rethrow;
  }

  final prefs = await SharedPreferences.getInstance();
  // Clear secure copies left behind by an earlier install (iOS keeps Keychain
  // items across uninstalls).
  await CisaTokenStore().ensureFreshInstallCleared();
  await GoogleSheetsSecretStore().ensureFreshInstallCleared();
  final crashReportingService = FirebaseCrashReportingService(prefs: prefs);
  // Apply the persisted consent state before installing global handlers so
  // collection stays off natively until the user opts in.
  await crashReportingService.applyCollectionState();

  // Catch Flutter framework errors
  FlutterError.onError = (errorDetails) {
    FlutterError.presentError(errorDetails);
    crashReportingService.recordError(
      errorDetails.exception,
      errorDetails.stack,
      fatal: errorDetails.silent == false,
    );
  };

  // Catch asynchronous errors outside the Flutter framework
  PlatformDispatcher.instance.onError = (error, stack) {
    crashReportingService.recordError(error, stack, fatal: true);
    return true;
  };

  // Replace default red/grey screen of death with Fluid Humanist error card
  ErrorWidget.builder = AppErrorFeedback.buildErrorWidget;

  // Initialize the GoogleSignIn singleton exactly once before use.
  // v7 API: GoogleSignIn.instance.initialize(...) replaces the v6 constructor.
  await GoogleSignIn.instance.initialize(
    serverClientId: GoogleOAuthConfig.webServerClientId,
  );

  final themeController = ThemeController(prefs);
  final onboardingController = OnboardingController(prefs);
  final appLockController = AppLockController(prefs);

  final attendanceRepository = LocalJsonAttendanceRepository();
  final sessionRepository = LocalJsonSessionRepository();
  final eventRepository = LocalJsonEventRepository();

  final driveService = DriveService(
    attendanceRepository: attendanceRepository,
    sessionRepository: sessionRepository,
    eventRepository: eventRepository,
    appLockController: appLockController,
  );

  final localBackupService = LocalBackupService();
  final googleAuthService = GoogleSignInAuthService(
    appLockController: appLockController,
  );

  final backgroundSyncService = BackgroundSyncService();
  await backgroundSyncService.initialize();
  if (prefs.getBool('drive_sync_enabled') == true) {
    await backgroundSyncService.registerPeriodicSync();
  }

  final reminderSettingsController = ReminderSettingsController(prefs: prefs);
  final reminderService = AttendanceReminderService(
    settingsController: reminderSettingsController,
    eventRepository: eventRepository,
    sessionRepository: sessionRepository,
  );
  await reminderService.initialize();
  await reminderService.syncReminders();

  runApp(
    AttendanceApp(
      themeController: themeController,
      onboardingController: onboardingController,
      appLockController: appLockController,
      crashReportingService: crashReportingService,
      reminderSettingsController: reminderSettingsController,
      reminderService: reminderService,
      driveService: driveService,
      localBackupService: localBackupService,
      googleAuthService: googleAuthService,
      repository: attendanceRepository,
      sessionRepository: sessionRepository,
      eventRepository: eventRepository,
      prefs: prefs,
      disableAnimations: false,
    ),
  );
}

class AttendanceApp extends StatefulWidget {
  AttendanceApp({
    super.key,
    required this.themeController,
    required this.onboardingController,
    required this.prefs,
    AppLockController? appLockController,
    AttendanceRepository? repository,
    SessionRepository? sessionRepository,
    EventRepository? eventRepository,
    this.authRepository,
    this.googleAuthService,
    this.driveService,
    this.localBackupService,
    this.crashReportingService,
    this.reminderSettingsController,
    this.reminderService,
    this.incomingHandoffFiles,
    this.disableAnimations = false,
  })  : repository = repository ?? LocalJsonAttendanceRepository(),
        sessionRepository = sessionRepository ?? LocalJsonSessionRepository(),
        eventRepository = eventRepository ?? LocalJsonEventRepository(),
        appLockController = appLockController ?? AppLockController(prefs);

  final ThemeController themeController;
  final OnboardingController onboardingController;
  final AppLockController appLockController;
  final SharedPreferences prefs;
  final AttendanceRepository repository;
  final SessionRepository sessionRepository;
  final EventRepository eventRepository;
  final AuthRepository? authRepository;
  final GoogleAuthService? googleAuthService;
  final DriveService? driveService;
  final LocalBackupService? localBackupService;
  final CrashReportingService? crashReportingService;
  final ReminderSettingsController? reminderSettingsController;
  final AttendanceReminderService? reminderService;

  /// Files the system opens in the app (Android). Tests pass a fake.
  final IncomingHandoffFiles? incomingHandoffFiles;
  final bool disableAnimations;

  @override
  State<AttendanceApp> createState() => _AttendanceAppState();
}

class _AttendanceAppState extends State<AttendanceApp>
    with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _quickActions = QuickActionsService();
  late final HandoffIntake _handoffIntake;
  late final IncomingHandoffFiles _incomingHandoffFiles;

  /// A handoff file that arrived while onboarding was still showing; opened
  /// once it is done.
  Uint8List? _pendingHandoff;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _handoffIntake = HandoffIntake(
      navigatorKey: _navigatorKey,
      service: HandoffService(
        attendanceRepository: widget.repository,
        eventRepository: widget.eventRepository,
        sessionRepository: widget.sessionRepository,
      ),
      disableAnimations: widget.disableAnimations,
    );
    _incomingHandoffFiles =
        widget.incomingHandoffFiles ?? IncomingHandoffFiles();
    _incomingHandoffFiles.listen(_onIncomingHandoff);
    widget.onboardingController.addListener(_openPendingHandoff);

    // Defer heavy initialization to prevent blocking the first frame paint
    Future.microtask(() {
      _runMaintenance();
      _runMigration();
      // Restore sync session and trigger initial sync if enabled
      widget.driveService?.init();
      _quickActions.initialize(navigatorKey: _navigatorKey);
      _incomingHandoffFiles.takeInitialFile().then((bytes) {
        if (bytes != null) _onIncomingHandoff(bytes);
      });

      // Prompt for anonymous crash diagnostics consent on first open if needed
      final navContext = _navigatorKey.currentContext;
      if (navContext != null && widget.crashReportingService != null) {
        CrashReportingConsentDialog.promptIfNeeded(
          navContext,
          service: widget.crashReportingService!,
        );
      }
    });
  }

  void _onIncomingHandoff(Uint8List bytes) {
    if (widget.onboardingController.shouldShowOnboarding) {
      _pendingHandoff = bytes;
      return;
    }
    // Wait for the navigator: a file that launched the app arrives first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handoffIntake.open(bytes);
    });
  }

  void _openPendingHandoff() {
    final bytes = _pendingHandoff;
    if (bytes == null || widget.onboardingController.shouldShowOnboarding) {
      return;
    }
    _pendingHandoff = null;
    _onIncomingHandoff(bytes);
  }

  Future<void> _runMaintenance() async {
    final maintenanceService = DataMaintenanceService(
      attendanceRepository: widget.repository,
      eventRepository: widget.eventRepository,
      sessionRepository: widget.sessionRepository,
      prefs: widget.prefs,
    );
    await maintenanceService.runIfNeeded();
  }

  Future<void> _runMigration() async {
    try {
      final families = await widget.repository.fetchFamilies();
      final allMembers = families.expand((f) => f.members).toList();

      // Safety: Only map names that are unique in the roster.
      // If there are two "John Smiths", we don't know which one the legacy record belongs to,
      // so it's safer to skip migration for that name and keep them as visitors.
      final nameCounts = <String, int>{};
      for (final m in allMembers) {
        nameCounts[m.displayName] = (nameCounts[m.displayName] ?? 0) + 1;
      }

      final nameToIdMap = {
        for (var m in allMembers)
          if (nameCounts[m.displayName] == 1) m.displayName: m.id
      };

      if (nameToIdMap.isNotEmpty) {
        await widget.sessionRepository.migrateRecords(nameToIdMap);
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Migration failed: $e');
      }
    }
  }

  @override
  void dispose() {
    widget.onboardingController.removeListener(_openPendingHandoff);
    _incomingHandoffFiles.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      widget.appLockController.markBackgrounded();
      // Don't start Drive sync while the app is locked or a system auth
      // prompt is active. Google's silent sign-in can otherwise run during
      // biometric authentication and cause a redundant second lock prompt.
      final lockIsActive = widget.appLockController.isLocked ||
          widget.appLockController.isAuthenticating ||
          widget.appLockController.isExternalAuthInProgress;
      if (!lockIsActive && (widget.driveService?.isDriveSyncEnabled ?? false)) {
        widget.driveService?.syncFiles();
      }
    } else if (state == AppLifecycleState.resumed) {
      widget.appLockController.onResumed();
      widget.reminderService?.syncReminders();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.themeController,
        widget.onboardingController,
      ]),
      builder: (context, child) {
        final home = widget.onboardingController.shouldShowOnboarding
            ? OnboardingPage(onboardingController: widget.onboardingController)
            : HubPage(
                themeController: widget.themeController,
                sessionRepository: widget.sessionRepository,
                eventRepository: widget.eventRepository,
                attendanceRepository: widget.repository,
                driveService: widget.driveService,
                localBackupService: widget.localBackupService,
                appLockController: widget.appLockController,
                crashReportingService: widget.crashReportingService,
                reminderSettingsController: widget.reminderSettingsController,
                reminderService: widget.reminderService,
                handoffIntake: _handoffIntake,
                disableAnimations: widget.disableAnimations,
              );
        return MaterialApp(
          navigatorKey: _navigatorKey,
          title: 'Attendance',
          debugShowCheckedModeBanner: false,
          themeMode: widget.themeController.themeMode,
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          // Use `builder` rather than wrapping `home` so the lock overlay
          // covers dialogs, bottom sheets, and snackbars — those are pushed
          // as separate routes by the Navigator and would otherwise render
          // above a gate placed at `home`.
          builder: (context, child) => AppLockGate(
            controller: widget.appLockController,
            child: child ?? const SizedBox.shrink(),
          ),
          home: home,
        );
      },
    );
  }
}
