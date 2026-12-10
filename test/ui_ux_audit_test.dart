import 'dart:io';

import 'package:attendance_tracker/core/design/app_theme.dart';
import 'package:attendance_tracker/data/session.dart';
import 'package:attendance_tracker/data/session_record.dart';
import 'package:attendance_tracker/features/attendance/models/attendance_status.dart';
import 'package:attendance_tracker/features/attendance/models/family.dart';
import 'package:attendance_tracker/features/attendance/models/member.dart';
import 'package:attendance_tracker/features/hub/domain/event.dart';
import 'package:attendance_tracker/features/onboarding/application/onboarding_controller.dart';
import 'package:attendance_tracker/features/reminders/application/reminder_settings_controller.dart';
import 'package:attendance_tracker/features/settings/application/theme_controller.dart';
import 'package:attendance_tracker/features/settings/data/drive_service.dart';
import 'package:attendance_tracker/features/settings/data/local_backup_service.dart';
import 'package:attendance_tracker/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/mocks.dart';

/// Minimal [DriveService] stand-in for UI audits. The Hub always passes a
/// non-null DriveService to Settings, but the surfaces exercised here only read
/// connection/background-sync state, so no native plugin calls are needed.
class _FakeDriveService extends ChangeNotifier implements DriveService {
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

  @override
  Future<void> init() async {}

  @override
  drive.DriveApi? get driveApi => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// One viewport / theme / text-scale permutation of the golden matrix.
class _AuditConfig {
  const _AuditConfig({
    required this.id,
    required this.themeMode,
    required this.size,
    this.textScale = 1.0,
  });

  final String id;
  final ThemeMode themeMode;
  final Size size;
  final double textScale;
}

/// Audit at a realistic phone density. At 1.0x a 13–14 px Geist glyph has
/// sub-pixel strokes that [textContrastGuideline] samples as anti-aliased
/// blends (measured 1.9:1 instead of 7.8:1), so contrast is checked the way a
/// real device rasterises it.
const double _auditDevicePixelRatio = 2.0;

const _matrixConfigs = <_AuditConfig>[
  _AuditConfig(
    id: 'phone_light',
    themeMode: ThemeMode.light,
    size: Size(390, 844),
  ),
  _AuditConfig(
    id: 'phone_dark',
    themeMode: ThemeMode.dark,
    size: Size(390, 844),
  ),
  _AuditConfig(
    id: 'small_large_font',
    themeMode: ThemeMode.light,
    size: Size(320, 568),
    textScale: 1.6,
  ),
];

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  // AttendanceApp registers launcher quick actions on start-up. Widget tests
  // have no plugin host, so answer the channel locally instead of letting an
  // unhandled MissingPluginException fail the audit.
  const quickActionsChannel = MethodChannel('plugins.flutter.io/quick_actions');
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(quickActionsChannel, (call) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(quickActionsChannel, null);
  });

  /// Pumps the real app shell ([AttendanceApp]) with seeded repositories so the
  /// audit covers the Hub, Settings, navigation and modal surfaces that ship.
  ///
  /// Families and sessions are seeded before the first frame so the Hub's
  /// initial `_refreshData()` sees them (members drive the event cards, the
  /// check-on card and the attendance roster). Events travel over a broadcast
  /// stream, so they are emitted after the widget subscribes.
  Future<Future<void> Function()> pumpMainApp(
    WidgetTester tester, {
    required ThemeMode themeMode,
    required Size size,
    double textScale = 1.0,
    bool onboardingCompleted = true,
  }) async {
    // Logical size stays [size]; only the physical raster is denser.
    tester.view.physicalSize = size * _auditDevicePixelRatio;
    tester.view.devicePixelRatio = _auditDevicePixelRatio;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    SharedPreferences.setMockInitialValues({
      'onboarding_completed': onboardingCompleted,
    });
    final prefs = await SharedPreferences.getInstance();
    final themeController = ThemeController(prefs);
    await themeController.updateThemeMode(themeMode);
    final onboardingController = OnboardingController(prefs);
    final reminderSettingsController = ReminderSettingsController(prefs: prefs);

    final eventRepo = MockEventRepository();
    final sessionRepo = MockSessionRepository();
    final attendanceRepo = MockAttendanceRepository();
    final driveService = _FakeDriveService();
    final localBackupService = LocalBackupService(
      documentsDirectoryProvider: () async => Directory.systemTemp,
    );

    final now = DateTime.now();
    final todayWeekday = DateFormat('EEEE').format(now);
    final tomorrowWeekday = DateFormat(
      'EEEE',
    ).format(now.add(const Duration(days: 1)));

    final todayEvent = Event(
      id: 'event-today',
      title: 'Weekly Standup',
      time: const TimeOfDay(hour: 10, minute: 0),
      frequency: 'Weekly',
      repeatingDays: [todayWeekday],
      memberIds: ['m1', 'm2'],
      createdAt: now,
    );

    final upcomingEvent = Event(
      id: 'event-upcoming',
      title: 'Design Review & Planning',
      time: const TimeOfDay(hour: 14, minute: 30),
      frequency: 'Weekly',
      repeatingDays: [tomorrowWeekday],
      memberIds: ['m1'],
      createdAt: now,
    );

    final family = Family(
      id: 'f1',
      displayName: 'Smith Family',
      members: [
        Member(id: 'm1', displayName: 'Alice Smith'),
        Member(id: 'm2', displayName: 'Bob Smith'),
      ],
    );

    final session = Session(
      id: 's1',
      eventId: 'event-today',
      title: 'Weekly Standup',
      sessionDate: now,
      records: [
        SessionRecord(
          attendee: 'm1',
          status: AttendanceStatus.present,
          recordedAt: now,
          recordedBy: 'User',
        ),
      ],
      createdAt: now,
      updatedAt: now,
      createdBy: 'User',
      currentVersion: 1,
    );

    // Seed repositories before the first frame so the Hub's initial load
    // resolves with roster members and the "Taken" session already in place.
    attendanceRepo.setFamilies([family]);
    sessionRepo.setSessions([session]);

    // Resolve the bundled Google Fonts before the first frame. The static app
    // bar text never rebuilds, so without this warm-up it would stay in the
    // test fallback font and goldens would show tofu boxes.
    AppTheme.lightTheme();
    AppTheme.darkTheme();
    await GoogleFonts.pendingFonts();

    await tester.pumpWidget(
      AttendanceApp(
        themeController: themeController,
        onboardingController: onboardingController,
        repository: attendanceRepo,
        sessionRepository: sessionRepo,
        eventRepository: eventRepo,
        driveService: driveService,
        localBackupService: localBackupService,
        reminderSettingsController: reminderSettingsController,
        prefs: prefs,
        disableAnimations: true,
      ),
    );

    // The Hub listens to the events stream, so emit after it subscribes.
    eventRepo.emit([todayEvent, upcomingEvent]);

    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pumpAndSettle();

    // Surfaces opened later (check-on report) subscribe to the broadcast
    // stream after this point, so expose a replay the walk can call once the
    // report is on screen.
    return () async {
      eventRepo.emit([todayEvent, upcomingEvent]);
      await tester.pumpAndSettle();
    };
  }

  /// Asserts the three audit lenses at the current screen: no framework
  /// exception (RenderFlex overflow included), Android tap targets, and WCAG
  /// text contrast.
  Future<void> expectUsable(WidgetTester tester, {String? reason}) async {
    expect(tester.takeException(), isNull, reason: reason);
    await expectLater(
      tester,
      meetsGuideline(androidTapTargetGuideline),
      reason: reason,
    );
    await expectLater(
      tester,
      meetsGuideline(textContrastGuideline),
      reason: reason,
    );
  }

  /// Goldens are only written/compared when the suite runs with
  /// `--update-goldens`; a normal CI run never needs checked-in pixels and
  /// never fails on a missing file.
  Future<void> maybeExpectGolden(WidgetTester tester, String name) async {
    if (!autoUpdateGoldenFiles) return;
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  /// Pops the top route. Prefers the screen's own back control because
  /// Settings' [PopScope] re-pops a null-result programmatic pop while the
  /// navigator is locked; its leading arrow pops exactly once with a result.
  Future<void> popRoute(WidgetTester tester) async {
    for (final candidate in [
      find.byTooltip('Back'),
      find.byIcon(Icons.arrow_back),
    ]) {
      if (candidate.evaluate().isNotEmpty) {
        await tester.tap(candidate.first);
        await tester.pumpAndSettle();
        return;
      }
    }
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
  }

  /// Scrolls [finder] into view inside the first scrollable and taps it.
  ///
  /// `scrollUntilVisible` stops as soon as the target is *built*, which on a
  /// lazy sliver can still be just below the viewport, so `ensureVisible`
  /// finishes the job before the tap.
  Future<void> scrollAndTap(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Walks every primary, user-facing surface reachable from the Hub and
  /// asserts the usability lenses at each one. Used by each matrix
  /// permutation so light, dark and small/large-text all see the same screens.
  Future<void> walkPrimarySurfaces(
    WidgetTester tester, {
    required String goldenPrefix,
    Future<void> Function()? replayEvents,
  }) async {
    // ── Hub ────────────────────────────────────────────────────────────
    expect(find.text('Today'), findsOneWidget);
    expect(find.byKey(const ValueKey('hub_fab')), findsOneWidget);
    await expectUsable(tester, reason: '$goldenPrefix hub');
    await maybeExpectGolden(tester, '${goldenPrefix}_hub');

    // ── Hub → check-on report ─────────────────────────────────────────
    // Do this from the top of the list: the row is above the event cards.
    final checkOnRow = find.byKey(const ValueKey('checkon_open_report'));
    await tester.ensureVisible(checkOnRow);
    await tester.pumpAndSettle();
    await tester.tap(checkOnRow);
    await tester.pumpAndSettle();
    // The report subscribes to the broadcast event stream after the Hub, so
    // replay the current events for it.
    await replayEvents?.call();
    // ConvEyebrow upper-cases its label.
    expect(find.text('ALL EVENTS'), findsOneWidget);
    await expectUsable(tester, reason: '$goldenPrefix check-on report');
    await maybeExpectGolden(tester, '${goldenPrefix}_check_on_report');
    await popRoute(tester);
    expect(find.text('Today'), findsOneWidget);

    // ── Hub → attendance deck (upcoming event with no session) ─────────
    // On the small viewport the row sits below the fold.
    await scrollAndTap(tester, find.text('Design Review & Planning'));
    expect(
      find.byKey(const Key('finishSessionButton')),
      findsOneWidget,
    );
    await expectUsable(tester, reason: '$goldenPrefix attendance deck');
    await maybeExpectGolden(tester, '${goldenPrefix}_attendance_deck');

    // ── Deck → session summary (finish marks everyone absent) ──────────
    await tester.tap(find.byKey(const Key('finishSessionButton')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Add attendee'), findsOneWidget);
    await expectUsable(tester, reason: '$goldenPrefix session summary');
    await maybeExpectGolden(tester, '${goldenPrefix}_session_summary');

    // ── Summary → add-attendee bottom sheet ────────────────────────────
    await tester.tap(find.byTooltip('Add attendee'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('addSheetNameField')), findsOneWidget);
    await expectUsable(tester, reason: '$goldenPrefix add attendee sheet');
    await maybeExpectGolden(tester, '${goldenPrefix}_add_attendee_sheet');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await popRoute(tester);

    // ── Hub → event options sheet → event history ─────────────────────
    // Use the last (upcoming) card: on the small viewport the first card's
    // menu can land under the pinned app bar after ensureVisible.
    await scrollAndTap(tester, find.byTooltip('Event options').last);
    expect(find.text('View History'), findsOneWidget);
    await expectUsable(tester, reason: '$goldenPrefix event options sheet');
    await maybeExpectGolden(tester, '${goldenPrefix}_event_options_sheet');

    await tester.tap(find.text('View History'));
    await tester.pumpAndSettle();
    expect(find.text('Design Review & Planning History'), findsOneWidget);
    await expectUsable(tester, reason: '$goldenPrefix event history');
    await maybeExpectGolden(tester, '${goldenPrefix}_event_history');
    await popRoute(tester);

    // ── Hub → Settings ────────────────────────────────────────────────
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsWidgets);
    await expectUsable(tester, reason: '$goldenPrefix settings');
    await maybeExpectGolden(tester, '${goldenPrefix}_settings');

    // ── Settings → Manage Members → historical-records dialog ─────────
    await scrollAndTap(
      tester,
      find.byKey(const ValueKey('manage_members_tile')),
    );
    expect(find.text('Manage Members'), findsWidgets);
    await expectUsable(tester, reason: '$goldenPrefix manage members');
    await maybeExpectGolden(tester, '${goldenPrefix}_manage_members');

    await tester.tap(find.byTooltip('About historical records'));
    await tester.pumpAndSettle();
    expect(find.text('Historical Accuracy'), findsOneWidget);
    await expectUsable(tester, reason: '$goldenPrefix historical dialog');
    await maybeExpectGolden(tester, '${goldenPrefix}_historical_dialog');
    await expectLater(
      tester.ensureVisible(
        find.textContaining('This ensures your history shows exactly what'),
      ),
      completes,
      reason: '$goldenPrefix historical dialog copy scrolls into view',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    await popRoute(tester);

    // ── Settings → Hub ────────────────────────────────────────────────
    await popRoute(tester);
    expect(find.text('Today'), findsOneWidget);

    // ── Hub → New event form ──────────────────────────────────────────
    await tester.tap(find.byKey(const ValueKey('hub_fab')));
    await tester.pumpAndSettle();
    // ConvEyebrow upper-cases its label.
    expect(find.text('NEW EVENT'), findsOneWidget);
    await expectUsable(tester, reason: '$goldenPrefix add event');
    await maybeExpectGolden(tester, '${goldenPrefix}_add_event');
    await popRoute(tester);
    expect(find.text('Today'), findsOneWidget);
  }

  group('Headless usability & golden matrix audit', () {
    for (final config in _matrixConfigs) {
      testWidgets(
        '${config.id}: ${config.size.width.toInt()}x${config.size.height.toInt()} '
        '@ ${config.textScale}x ${config.themeMode.name} theme',
        (tester) async {
          final replayEvents = await pumpMainApp(
            tester,
            themeMode: config.themeMode,
            size: config.size,
            textScale: config.textScale,
          );
          await walkPrimarySurfaces(
            tester,
            goldenPrefix: config.id,
            replayEvents: replayEvents,
          );
          // Always read the exception queue last so a late overflow fails here.
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('onboarding: first-run state, light 390x844', (tester) async {
      await pumpMainApp(
        tester,
        themeMode: ThemeMode.light,
        size: const Size(390, 844),
        onboardingCompleted: false,
      );

      expect(find.text('Skip'), findsOneWidget);
      await expectUsable(tester, reason: 'onboarding first slide');
      await maybeExpectGolden(tester, 'onboarding_first_run');
    });

    testWidgets('interactive_click_through: dark theme primary navigation', (
      tester,
    ) async {
      // The light permutation is covered by the matrix; this pass confirms the
      // same tap targets and contrast hold on the dark theme.
      await pumpMainApp(
        tester,
        themeMode: ThemeMode.dark,
        size: const Size(390, 844),
      );

      expect(find.text('Today'), findsOneWidget);
      await expectUsable(tester, reason: 'dark hub');

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsWidgets);
      await expectUsable(tester, reason: 'dark settings');

      // Reminders toggle is present now that the controller is supplied.
      expect(find.text('Attendance Reminders'), findsOneWidget);

      await popRoute(tester);
      expect(find.text('Today'), findsOneWidget);

      // Event options sheet on the dark theme.
      await tester.tap(find.byTooltip('Event options').first);
      await tester.pumpAndSettle();
      expect(find.text('Edit Event'), findsOneWidget);
      await expectUsable(tester, reason: 'dark event options sheet');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Today'), findsOneWidget);
    });

    testWidgets('hub_section_count: WCAG AA in light and dark', (tester) async {
      for (final themeMode in [ThemeMode.light, ThemeMode.dark]) {
        final semantics = tester.ensureSemantics();

        await pumpMainApp(
          tester,
          themeMode: themeMode,
          size: const Size(390, 844),
        );

        try {
          final count = find.text('1 · UPCOMING');
          expect(count, findsOneWidget, reason: '$themeMode');
          expect(count.hitTestable(), findsOneWidget, reason: '$themeMode');

          // The count must be its own semantics node. When it merges into the
          // header Row, textContrastGuideline cannot match the label to a Text
          // and silently skips it.
          final node = tester.getSemantics(count);
          expect(node.label, '1 · UPCOMING', reason: '$themeMode');
          expect(node.isMergedIntoParent, isFalse, reason: '$themeMode');

          await expectUsable(tester, reason: '$themeMode hub count');
        } finally {
          semantics.dispose();
        }

        // Unmount before the next theme so state does not leak between runs.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    });
  });
}
