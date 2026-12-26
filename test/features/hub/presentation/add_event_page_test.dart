import 'dart:async';

import 'package:attendance_tracker/features/checkon/domain/check_on_follow_up.dart';
import 'package:attendance_tracker/core/design/widgets/conv_widgets.dart';
import 'package:attendance_tracker/data/session.dart';
import 'package:attendance_tracker/data/session_record.dart';
import 'package:attendance_tracker/data/session_repository.dart';
import 'package:attendance_tracker/data/session_version.dart';
import 'package:attendance_tracker/features/attendance/models/family.dart';
import 'package:attendance_tracker/features/attendance/models/member.dart';
import 'package:attendance_tracker/features/hub/data/event_repository.dart';
import 'package:attendance_tracker/features/hub/domain/event.dart';
import 'package:attendance_tracker/features/hub/presentation/add_event_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/mocks.dart';

class _EventRepository extends EventRepository {
  final List<Event> events;
  Object? createError;
  Object? updateError;
  Object? deleteError;
  int createCount = 0;
  int updateCount = 0;
  int deleteCount = 0;

  _EventRepository([List<Event>? initial]) : events = [...?initial];

  @override
  Future<void> createEvent(Event event) async {
    createCount++;
    if (createError != null) {
      throw createError!;
    }
    events.add(event);
  }

  @override
  Future<void> deleteEvent(String eventId) async {
    deleteCount++;
    if (deleteError != null) {
      throw deleteError!;
    }
    events.removeWhere((event) => event.id == eventId);
  }

  @override
  Future<Event?> findEventById(String eventId) async =>
      events.where((event) => event.id == eventId).firstOrNull;

  @override
  Future<void> pruneSoftDeleted(DateTime threshold) async {}

  @override
  Future<void> refresh() async {}

  @override
  Stream<List<Event>> streamEvents() => Stream.value(events);

  @override
  Future<void> updateEvent(Event event) async {
    updateCount++;
    if (updateError != null) {
      throw updateError!;
    }
    final index = events.indexWhere((item) => item.id == event.id);
    if (index == -1) {
      events.add(event);
    } else {
      events[index] = event;
    }
  }
}

class _SessionRepository extends SessionRepository {
  final List<Session> sessions;

  _SessionRepository(this.sessions);

  @override
  Future<Session> createSession({
    required String title,
    String? eventId,
    required DateTime sessionDate,
    required String actor,
    required List<SessionRecord> records,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteSession(String sessionId, {required String actor}) async {}

  @override
  Future<Session> duplicate(String sessionId, {required String actor}) async {
    throw UnimplementedError();
  }

  @override
  Future<Session?> findSessionById(String id) async => null;

  @override
  Future<List<SessionVersion>> history(String sessionId) async => [];

  @override
  Future<List<Session>> loadSessions() async => sessions;

  @override
  Future<void> migrateRecords(Map<String, String> nameToIdMap) async {}

  @override
  Future<void> pruneSoftDeleted(DateTime threshold) async {}

  @override
  Future<void> refresh() async {}

  @override
  Future<Session> saveSnapshot(Session session,
          {required String actor}) async =>
      session;

  @override
  Stream<List<Session>> streamSessions() => Stream.value(sessions);
}

Widget _wrap(Widget child) {
  return MaterialApp(home: child);
}

void main() {
  testWidgets('the skeleton crossfades into the form after 800 ms (#222 M7)',
      (tester) async {
    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: _EventRepository(),
          attendanceRepository: MockAttendanceRepository(),
        ),
      ),
    );
    final skeleton = find.byKey(const ValueKey('skeleton'));
    expect(skeleton, findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);

    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 100));
    expect(skeleton, findsOneWidget, reason: 'still fading out');
    expect(find.byType(TextFormField), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 200));
    expect(skeleton, findsNothing);
    expect(find.byType(TextFormField), findsOneWidget);
  });

  testWidgets('creates a weekly event', (tester) async {
    final repository = _EventRepository();

    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: repository,
          attendanceRepository: MockAttendanceRepository(),
          disableAnimations: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '  Choir Practice  ');
    await tester.tap(find.byKey(const ValueKey('save_event_button')));
    await tester.pumpAndSettle();

    expect(repository.createCount, 1);
    expect(repository.events.single.title, 'Choir Practice');
    expect(repository.events.single.frequency, 'Weekly');
    expect(repository.events.single.repeatingDays, isNotEmpty);
  });

  testWidgets('creates a one-time event', (tester) async {
    final repository = _EventRepository();

    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: repository,
          attendanceRepository: MockAttendanceRepository(),
          disableAnimations: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'Workshop');
    await tester.tap(find.text('Weekly'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('One-time').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('date_field')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('save_event_button')));
    await tester.pumpAndSettle();

    expect(repository.createCount, 1);
    expect(repository.events.single.frequency, 'One-time');
    expect(repository.events.single.oneTimeDate, isNotNull);
    expect(repository.events.single.repeatingDays, isEmpty);
  });

  testWidgets('edits an existing event and preserves identifiers', (
    tester,
  ) async {
    final createdAt = DateTime(2025, 1, 1);
    final event = Event(
      id: 'event-1',
      title: 'Original',
      time: const TimeOfDay(hour: 9, minute: 30),
      frequency: 'Weekly',
      repeatingDays: const ['Sunday'],
      memberIds: const ['member-1'],
      createdAt: createdAt,
    );
    final repository = _EventRepository([event]);

    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: repository,
          attendanceRepository: MockAttendanceRepository(),
          eventToEdit: event,
          disableAnimations: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'Updated Event');
    await tester.tap(find.byKey(const ValueKey('save_event_button')));
    await tester.pumpAndSettle();

    expect(repository.updateCount, 1);
    expect(repository.events.single.id, 'event-1');
    expect(repository.events.single.title, 'Updated Event');
    expect(repository.events.single.memberIds, ['member-1']);
    expect(repository.events.single.createdAt, createdAt);
  });

  testWidgets('renaming keeps Who to check on settings', (tester) async {
    final event = Event(
      id: 'event-renamed',
      title: 'Original',
      time: const TimeOfDay(hour: 9, minute: 30),
      frequency: 'Weekly',
      repeatingDays: const ['Sunday'],
      checkOnFollowUps: {
        'm1': CheckOnFollowUp(
            flag: 'goneQuiet', lastPresent: DateTime(2025, 2, 3)),
      },
      checkOnStopFlagging: const {'m2'},
      createdAt: DateTime(2025, 1, 1),
    );
    final repository = _EventRepository([event]);

    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: repository,
          attendanceRepository: MockAttendanceRepository(),
          eventToEdit: event,
          disableAnimations: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'Renamed');
    await tester.tap(find.byKey(const ValueKey('save_event_button')));
    await tester.pumpAndSettle();

    final saved = repository.events.single;
    expect(saved.title, 'Renamed');
    expect(saved.checkOnFollowUps['m1']?.flag, 'goneQuiet');
    expect(saved.checkOnStopFlagging, {'m2'});
  });

  testWidgets(
      'roster opens the event members page and saving keeps its changes',
      (tester) async {
    final event = Event(
      id: 'event-1',
      title: 'Original',
      time: const TimeOfDay(hour: 9, minute: 30),
      frequency: 'Weekly',
      repeatingDays: const ['Sunday'],
      memberIds: const ['m1'],
      checkOnStopFlagging: const {'m1'},
      createdAt: DateTime(2025, 1, 1),
    );
    final repository = _EventRepository([event]);
    final attendance = MockAttendanceRepository()
      ..setFamilies([
        Family(
          id: 'f1',
          displayName: 'F1',
          members: [
            Member(id: 'm1', displayName: 'Alice'),
            Member(id: 'm2', displayName: 'Bob'),
          ],
          updatedAt: DateTime(2025, 1, 1),
        ),
      ]);

    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: repository,
          attendanceRepository: attendance,
          eventToEdit: event,
          disableAnimations: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('1 person'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('1 person'));
    await tester.pumpAndSettle();
    expect(find.text('Manage Event Members'), findsOneWidget);

    await tester.tap(find.text('Bob'));
    await tester.pumpAndSettle();
    expect(repository.events.single.memberIds, ['m1', 'm2']);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('2 people'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('save_event_button')));
    await tester.pumpAndSettle();
    expect(repository.events.single.memberIds, ['m1', 'm2']);
    expect(repository.events.single.checkOnStopFlagging, {'m1'});
  });

  testWidgets('validates event name before saving', (tester) async {
    final repository = _EventRepository();

    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: repository,
          attendanceRepository: MockAttendanceRepository(),
          disableAnimations: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('save_event_button')));
    await tester.pump();

    expect(find.text('Please enter an event name'), findsOneWidget);
    expect(repository.createCount, 0);
  });

  testWidgets('shows a snackbar when saving fails', (tester) async {
    final repository = _EventRepository()..createError = StateError('boom');

    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: repository,
          attendanceRepository: MockAttendanceRepository(),
          disableAnimations: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'Broken Event');
    await tester.tap(find.byKey(const ValueKey('save_event_button')));
    await tester.pump();

    expect(repository.createCount, 1);
    expect(find.textContaining('Error saving event'), findsOneWidget);
  });

  testWidgets('deletes an event with linked session warning', (
    tester,
  ) async {
    final createdAt = DateTime(2025, 1, 1);
    final event = Event(
      id: 'event-1',
      title: 'Original',
      time: const TimeOfDay(hour: 9, minute: 30),
      frequency: 'Monthly',
      createdAt: createdAt,
    );
    final repository = _EventRepository([event]);
    final sessions = _SessionRepository([
      Session(
        id: 'session-1',
        eventId: 'event-1',
        title: 'Original Report',
        sessionDate: DateTime(2025, 1, 2),
        records: const [],
        createdAt: createdAt,
        updatedAt: createdAt,
        createdBy: 'tester',
      ),
    ]);

    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: repository,
          attendanceRepository: MockAttendanceRepository(),
          sessionRepository: sessions,
          eventToEdit: event,
          disableAnimations: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('EDIT EVENT'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(find.text('Delete Event'), findsOneWidget);
    expect(find.textContaining('WARNING'), findsOneWidget);

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(repository.deleteCount, 1);
  });

  testWidgets('canceling delete keeps the event', (tester) async {
    final createdAt = DateTime(2025, 1, 1);
    final event = Event(
      id: 'event-1',
      title: 'Original',
      time: const TimeOfDay(hour: 9, minute: 30),
      frequency: 'Monthly',
      createdAt: createdAt,
    );
    final repository = _EventRepository([event]);

    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: repository,
          attendanceRepository: MockAttendanceRepository(),
          eventToEdit: event,
          disableAnimations: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(repository.deleteCount, 0);
    expect(repository.events.single.id, 'event-1');
    expect(find.text('EDIT EVENT'), findsOneWidget);
  });

  testWidgets('tapping the event time field opens a time picker',
      (tester) async {
    final repository = _EventRepository();

    await tester.pumpWidget(_wrap(
      AddEventPage(
        eventRepository: repository,
        attendanceRepository: MockAttendanceRepository(),
        disableAnimations: true,
      ),
    ));
    await tester.pumpAndSettle();

    // Tap the time row, identified by the schedule icon.
    await tester.tap(find.byIcon(Icons.schedule));
    await tester.pumpAndSettle();

    // Material time picker renders Cancel and a confirm action.
    expect(find.text('Cancel'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('tapping the date field in one-time mode opens a date picker',
      (tester) async {
    final repository = _EventRepository();

    await tester.pumpWidget(_wrap(
      AddEventPage(
        eventRepository: repository,
        attendanceRepository: MockAttendanceRepository(),
        disableAnimations: true,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Weekly'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('One-time').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('date_field')));
    await tester.pumpAndSettle();

    expect(find.text('OK'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('weekday chips toggle on tap', (tester) async {
    // Seed with a known event so the initial state is deterministic
    // (Wednesday selected). Tapping Wednesday should remove it; tapping
    // Friday should add it.
    final event = Event(
      id: 'event-1',
      title: 'Toggle',
      time: const TimeOfDay(hour: 9, minute: 0),
      frequency: 'Weekly',
      repeatingDays: const ['Wednesday'],
      createdAt: DateTime(2025, 1, 1),
    );
    final repository = _EventRepository([event]);

    await tester.pumpWidget(_wrap(
      AddEventPage(
        eventRepository: repository,
        attendanceRepository: MockAttendanceRepository(),
        eventToEdit: event,
        disableAnimations: true,
      ),
    ));
    await tester.pumpAndSettle();

    // The weekday chips are 44x44 GestureDetectors; locate them by their
    // single-letter labels. "W" appears once (Wednesday).
    await tester.tap(find.text('W'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('F'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('save_event_button')));
    await tester.pumpAndSettle();

    expect(repository.events.single.repeatingDays, ['Friday']);
  });

  testWidgets('save button renders inside a Hero when animations are enabled',
      (tester) async {
    final repository = _EventRepository();

    await tester.pumpWidget(_wrap(
      AddEventPage(
        eventRepository: repository,
        attendanceRepository: MockAttendanceRepository(),
        // disableAnimations omitted, defaults to false -> Hero path.
      ),
    ));
    // Animations enabled, so wait out the 800ms minimum loading window
    // before tapping save.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(find.byType(Hero), findsWidgets);
    expect(find.byKey(const ValueKey('save_event_button')), findsOneWidget);
  });

  testWidgets('save button presses in while held, and still saves', (
    tester,
  ) async {
    final repository = _EventRepository();
    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: repository,
          attendanceRepository: MockAttendanceRepository(),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'Choir');
    final save = find.byKey(const ValueKey('save_event_button'));
    expect(
      find.ancestor(of: save, matching: find.byType(ConvPressable)),
      findsOneWidget,
    );
    final gesture = await tester.startGesture(tester.getCenter(save));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    final scale = tester
        .widget<Transform>(
          find
              .descendant(
                of: find.byType(ConvPressable),
                matching: find.byType(Transform),
              )
              .first,
        )
        .transform
        .entry(0, 0);
    expect(scale, closeTo(0.97, 0.001));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(repository.createCount, 1);
  });

  for (final (name, flag, system) in [
    ('the test flag', true, false),
    ('the system setting', false, true),
  ]) {
    testWidgets('no Hero and no press scale when $name disables motion', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: system),
            child: child!,
          ),
          home: AddEventPage(
            eventRepository: _EventRepository(),
            attendanceRepository: MockAttendanceRepository(),
            disableAnimations: flag,
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.byType(Hero), findsNothing);
      expect(find.byType(ConvPressable), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ConvPressable),
          matching: find.byType(Transform),
        ),
        findsNothing,
      );
    });
  }

  testWidgets('shows a snackbar when deleting fails', (tester) async {
    final createdAt = DateTime(2025, 1, 1);
    final event = Event(
      id: 'event-1',
      title: 'Original',
      time: const TimeOfDay(hour: 9, minute: 30),
      frequency: 'Monthly',
      createdAt: createdAt,
    );
    final repository = _EventRepository([event])
      ..deleteError = StateError('delete failed');

    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: repository,
          attendanceRepository: MockAttendanceRepository(),
          eventToEdit: event,
          disableAnimations: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pump();

    expect(repository.deleteCount, 1);
    expect(find.textContaining('Error deleting event'), findsOneWidget);
  });

  testWidgets(
      'the editor no longer offers the grouping or fast marking presets',
      (tester) async {
    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: _EventRepository(),
          attendanceRepository: MockAttendanceRepository(),
          disableAnimations: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The roster field is the last one on the form. ConvEyebrow upper-cases.
    await tester.scrollUntilVisible(
      find.text('ROSTER'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('ROSTER'), findsOneWidget);
    expect(find.text('GROUP ROSTER BY'), findsNothing);
    expect(find.text('FAST MARKING MODE'), findsNothing);
    expect(find.byKey(const Key('markingModeDropdown')), findsNothing);
  });

  testWidgets(
      'small large-font viewport stacks time and frequency without clipping',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final repository = _EventRepository();
    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: repository,
          attendanceRepository: MockAttendanceRepository(),
        ),
      ),
    );

    // The skeleton also adapts to the compact stacked layout.
    expect(find.byKey(const ValueKey('skeleton')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(
      tester.getRect(find.text('TIME')).bottom,
      lessThanOrEqualTo(tester.getRect(find.text('FREQUENCY')).top),
    );
    final heading = tester.widget<Text>(find.text('What are we\ntracking?'));
    expect(heading.style?.fontSize, 28);

    final timeText = find.text('10:00 AM');
    final frequencyText = find.text('Weekly');
    expect(timeText, findsOneWidget);
    expect(frequencyText, findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(timeText).didExceedMaxLines,
      isFalse,
    );
    expect(
      tester.renderObject<RenderParagraph>(frequencyText).didExceedMaxLines,
      isFalse,
    );

    final timeRect = tester.getRect(timeText);
    final frequencyRect = tester.getRect(frequencyText);
    final frequencyCard = find.ancestor(
      of: frequencyText,
      matching: find.byType(ConvCardSoft),
    );
    final save = find.byKey(const ValueKey('save_event_button'));
    expect(frequencyCard, findsOneWidget);
    expect(timeRect.top, greaterThanOrEqualTo(0));
    expect(timeRect.bottom, lessThanOrEqualTo(568));
    expect(frequencyRect.top, greaterThanOrEqualTo(0));
    expect(frequencyRect.bottom, lessThanOrEqualTo(568));
    expect(
      tester.getRect(frequencyCard).bottom,
      lessThanOrEqualTo(tester.getRect(save).top),
    );

    await tester.tap(find.byIcon(Icons.schedule));
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(frequencyText);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bi-weekly'));
    await tester.pumpAndSettle();
    expect(find.text('Bi-weekly'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'Small Screen Event');
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(repository.createCount, 1);
    expect(repository.events.single.title, 'Small Screen Event');
    expect(repository.events.single.frequency, 'Bi-weekly');
    expect(tester.takeException(), isNull);
  });

  testWidgets('small large-font edit view stacks fields above the save button',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final createdAt = DateTime(2025, 1, 1);
    final event = Event(
      id: 'event-compact',
      title: 'Choir',
      time: const TimeOfDay(hour: 9, minute: 30),
      frequency: 'Weekly',
      repeatingDays: const ['Sunday'],
      memberIds: const ['m1'],
      createdAt: createdAt,
    );
    final repository = _EventRepository([event]);

    await tester.pumpWidget(
      _wrap(
        AddEventPage(
          eventRepository: repository,
          attendanceRepository: MockAttendanceRepository(),
          eventToEdit: event,
          disableAnimations: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('EDIT EVENT'), findsOneWidget);

    expect(
      tester.getRect(find.text('TIME')).bottom,
      lessThanOrEqualTo(tester.getRect(find.text('FREQUENCY')).top),
    );
    final heading = tester.widget<Text>(find.text('What are we\ntracking?'));
    expect(heading.style?.fontSize, 28);

    final timeText = find.text('9:30 AM');
    final frequencyText = find.text('Weekly');
    expect(timeText, findsOneWidget);
    expect(frequencyText, findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(timeText).didExceedMaxLines,
      isFalse,
    );
    expect(
      tester.renderObject<RenderParagraph>(frequencyText).didExceedMaxLines,
      isFalse,
    );

    final frequencyCard = find.ancestor(
      of: frequencyText,
      matching: find.byType(ConvCardSoft),
    );
    final save = find.byKey(const ValueKey('save_event_button'));
    expect(find.text('Save changes'), findsOneWidget);
    expect(
      tester.getRect(frequencyCard).bottom,
      lessThanOrEqualTo(tester.getRect(save).top),
    );

    await tester.tap(find.byIcon(Icons.schedule));
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'Choir Updated');
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(repository.updateCount, 1);
    expect(repository.events.single.id, 'event-compact');
    expect(repository.events.single.title, 'Choir Updated');
    expect(tester.takeException(), isNull);
  });

  for (final (label, size, stacked) in [
    ('phone', const Size(390, 844), false),
    ('tall narrow', const Size(320, 700), true),
  ]) {
    testWidgets('non-compact $label layout adapts at 1.0x', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrap(
          AddEventPage(
            eventRepository: _EventRepository(),
            attendanceRepository: MockAttendanceRepository(),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('skeleton')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final heading = tester.widget<Text>(
        find.text('What are we\ntracking?'),
      );
      expect(heading.style?.fontSize, 36);
      final timeLabel = tester.getRect(find.text('TIME'));
      final frequencyLabel = tester.getRect(find.text('FREQUENCY'));
      if (stacked) {
        expect(
          timeLabel.bottom,
          lessThanOrEqualTo(frequencyLabel.top),
        );
      } else {
        expect(timeLabel.top, frequencyLabel.top);
        expect(timeLabel.right, lessThan(frequencyLabel.left));
      }
    });
  }
}
