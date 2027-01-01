import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import 'package:attendance_tracker/data/session.dart';
import 'package:attendance_tracker/data/session_record.dart';
import 'package:attendance_tracker/data/session_repository.dart';
import 'package:attendance_tracker/features/attendance/models/attendance_status.dart';
import 'package:attendance_tracker/features/hub/data/event_repository.dart';
import 'package:attendance_tracker/features/hub/domain/event.dart';
import 'package:attendance_tracker/features/reminders/application/attendance_reminder_service.dart';
import 'package:attendance_tracker/features/reminders/application/reminder_settings_controller.dart';

class MockFlutterLocalNotificationsPlugin extends Mock
    implements FlutterLocalNotificationsPlugin {}

class MockAndroidFlutterLocalNotificationsPlugin extends Mock
    implements AndroidFlutterLocalNotificationsPlugin {}

class MockIOSFlutterLocalNotificationsPlugin extends Mock
    implements IOSFlutterLocalNotificationsPlugin {}

class MockEventRepository extends Mock implements EventRepository {}

class MockSessionRepository extends Mock implements SessionRepository {}

void main() {
  setUpAll(() {
    tz.initializeTimeZones();
    registerFallbackValue(
      const InitializationSettings(),
    );
    registerFallbackValue(
      const NotificationDetails(),
    );
    registerFallbackValue(
      AndroidScheduleMode.exactAllowWhileIdle,
    );
    registerFallbackValue(
      tz.TZDateTime.now(tz.local),
    );
  });

  group('AttendanceReminderPayload', () {
    test('serializes and deserializes cleanly', () {
      const payload = AttendanceReminderPayload(
        eventId: 'evt-123',
        targetDateIso: '2026-10-25T00:00:00.000',
      );
      final json = payload.serialize();
      final parsed = AttendanceReminderPayload.deserialize(json);

      expect(parsed, isNotNull);
      expect(parsed!.eventId, 'evt-123');
      expect(parsed.targetDateIso, '2026-10-25T00:00:00.000');
    });

    test('returns null for empty or invalid json', () {
      expect(AttendanceReminderPayload.deserialize(null), isNull);
      expect(AttendanceReminderPayload.deserialize(''), isNull);
      expect(AttendanceReminderPayload.deserialize('invalid json'), isNull);
    });
  });

  group('AttendanceReminderService', () {
    late MockFlutterLocalNotificationsPlugin mockNotifications;
    late MockEventRepository mockEventRepo;
    late MockSessionRepository mockSessionRepo;
    late ReminderSettingsController settingsController;
    late SharedPreferences prefs;

    setUp(() async {
      mockNotifications = MockFlutterLocalNotificationsPlugin();
      mockEventRepo = MockEventRepository();
      mockSessionRepo = MockSessionRepository();
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      settingsController = ReminderSettingsController(prefs: prefs);

      when(() => mockNotifications.cancel(id: any(named: 'id'))).thenAnswer((_) async {});
      when(() => mockNotifications.cancelAll()).thenAnswer((_) async {});
    });

    test('calculateReminderTime is one hour after the event start time', () {
      final service = AttendanceReminderService(
        notificationsPlugin: mockNotifications,
        settingsController: settingsController,
        eventRepository: mockEventRepo,
        sessionRepository: mockSessionRepo,
      );

      final event = Event(
        id: 'e1',
        title: 'Sunday Service',
        time: const TimeOfDay(hour: 10, minute: 0),
        frequency: 'Weekly',
        repeatingDays: ['Sunday'],
        createdAt: DateTime(2026, 1, 1),
      );

      final sessionDate = DateTime(2026, 10, 25);
      final reminderTime = service.calculateReminderTime(
        event: event,
        targetDate: sessionDate,
      );

      expect(reminderTime, DateTime(2026, 10, 25, 11, 0));
    });

    test('scheduled reminder hides event title on the lock screen', () async {
      await settingsController.setEnabled(true);

      final event = Event(
        id: 'e1',
        title: 'Midweek Study',
        time: const TimeOfDay(hour: 19, minute: 0),
        frequency: 'One-time',
        oneTimeDate: DateTime(2026, 10, 25),
        createdAt: DateTime(2026, 1, 1),
      );

      when(() => mockEventRepo.fetchAllEvents()).thenAnswer((_) async => [event]);
      when(() => mockSessionRepo.fetchAllSessions()).thenAnswer((_) async => []);
      when(() => mockNotifications.zonedSchedule(
            id: any(named: 'id'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledDate: any(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            payload: any(named: 'payload'),
          )).thenAnswer((_) async {});

      final service = AttendanceReminderService(
        notificationsPlugin: mockNotifications,
        settingsController: settingsController,
        eventRepository: mockEventRepo,
        sessionRepository: mockSessionRepo,
      );

      await service.syncReminders(currentTime: DateTime(2026, 10, 25, 18, 0));

      final details = verify(() => mockNotifications.zonedSchedule(
            id: any(named: 'id'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledDate: any(named: 'scheduledDate'),
            notificationDetails: captureAny(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            payload: any(named: 'payload'),
          )).captured.single as NotificationDetails;
      expect(details.android?.visibility, NotificationVisibility.private);
    });

    test('syncReminders cancels all when settingsController is disabled', () async {
      final service = AttendanceReminderService(
        notificationsPlugin: mockNotifications,
        settingsController: settingsController,
        eventRepository: mockEventRepo,
        sessionRepository: mockSessionRepo,
      );

      await service.syncReminders();

      verify(() => mockNotifications.cancelAll()).called(1);
    });

    test('syncReminders cancels notification when session attendance is already recorded', () async {
      await settingsController.setEnabled(true);

      final event = Event(
        id: 'e1',
        title: 'Prayer Meeting',
        time: const TimeOfDay(hour: 19, minute: 0),
        frequency: 'One-time',
        oneTimeDate: DateTime(2026, 10, 25),
        createdAt: DateTime(2026, 1, 1),
      );

      final recordedSession = Session(
        id: 's1',
        title: 'Prayer Meeting',
        eventId: 'e1',
        sessionDate: DateTime(2026, 10, 25),
        records: [
          SessionRecord(
            attendee: 'John Doe',
            memberId: 'm1',
            status: AttendanceStatus.present,
            recordedAt: DateTime(2026, 10, 25, 19, 15),
            recordedBy: 'Admin',
          ),
        ],
        createdAt: DateTime(2026, 10, 25),
        updatedAt: DateTime(2026, 10, 25),
        createdBy: 'Admin',
      );

      when(() => mockEventRepo.fetchAllEvents()).thenAnswer((_) async => [event]);
      when(() => mockSessionRepo.fetchAllSessions())
          .thenAnswer((_) async => [recordedSession]);

      final service = AttendanceReminderService(
        notificationsPlugin: mockNotifications,
        settingsController: settingsController,
        eventRepository: mockEventRepo,
        sessionRepository: mockSessionRepo,
      );

      final now = DateTime(2026, 10, 25, 18, 0);
      await service.syncReminders(currentTime: now);

      final expectedId = service.getNotificationId(event.id, DateTime(2026, 10, 25));
      verify(() => mockNotifications.cancel(id: expectedId)).called(1);
    });

    test('syncReminders schedules notification when reminder time is in future and unrecorded', () async {
      await settingsController.setEnabled(true);

      final event = Event(
        id: 'e1',
        title: 'Midweek Study',
        time: const TimeOfDay(hour: 19, minute: 0),
        frequency: 'One-time',
        oneTimeDate: DateTime(2026, 10, 25),
        createdAt: DateTime(2026, 1, 1),
      );

      when(() => mockEventRepo.fetchAllEvents()).thenAnswer((_) async => [event]);
      when(() => mockSessionRepo.fetchAllSessions()).thenAnswer((_) async => []);
      when(() => mockNotifications.zonedSchedule(
            id: any(named: 'id'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledDate: any(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            payload: any(named: 'payload'),
          )).thenAnswer((_) async {});

      final service = AttendanceReminderService(
        notificationsPlugin: mockNotifications,
        settingsController: settingsController,
        eventRepository: mockEventRepo,
        sessionRepository: mockSessionRepo,
      );

      // Now is 18:00, event is at 19:00, the fixed 1h delay makes it 20:00.
      final now = DateTime(2026, 10, 25, 18, 0);
      await service.syncReminders(currentTime: now);

      final expectedId = service.getNotificationId(event.id, DateTime(2026, 10, 25));
      verify(() => mockNotifications.zonedSchedule(
            id: expectedId,
            title: 'Reminder: Midweek Study',
            body: any(named: 'body'),
            scheduledDate: any(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            // Inexact: exact alarms need a permission the app doesn't hold.
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            payload: any(named: 'payload'),
          )).called(1);
    });

    test(
        'syncReminders cancels today\'s pending reminder when attendance is '
        'taken after the session starts', () async {
      await settingsController.setEnabled(true);

      final event = Event(
        id: 'e1',
        title: 'Sunday Service',
        time: const TimeOfDay(hour: 10, minute: 0),
        frequency: 'Weekly',
        repeatingDays: ['Sunday'],
        createdAt: DateTime(2026, 1, 1),
      );

      final recordedSession = Session(
        id: 's1',
        title: 'Sunday Service',
        eventId: 'e1',
        sessionDate: DateTime(2026, 10, 25),
        records: [
          SessionRecord(
            attendee: 'John Doe',
            memberId: 'm1',
            status: AttendanceStatus.present,
            recordedAt: DateTime(2026, 10, 25, 10, 20),
            recordedBy: 'Admin',
          ),
        ],
        createdAt: DateTime(2026, 10, 25),
        updatedAt: DateTime(2026, 10, 25),
        createdBy: 'Admin',
      );

      when(() => mockEventRepo.fetchAllEvents()).thenAnswer((_) async => [event]);
      when(() => mockSessionRepo.fetchAllSessions())
          .thenAnswer((_) async => [recordedSession]);
      when(() => mockNotifications.zonedSchedule(
            id: any(named: 'id'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledDate: any(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            payload: any(named: 'payload'),
          )).thenAnswer((_) async {});

      final service = AttendanceReminderService(
        notificationsPlugin: mockNotifications,
        settingsController: settingsController,
        eventRepository: mockEventRepo,
        sessionRepository: mockSessionRepo,
      );

      // 10:20, after the 10:00 start and before the 11:00 reminder.
      await service.syncReminders(currentTime: DateTime(2026, 10, 25, 10, 20));

      final todayId = service.getNotificationId(event.id, DateTime(2026, 10, 25));
      final nextWeekId =
          service.getNotificationId(event.id, DateTime(2026, 11, 1));
      verify(() => mockNotifications.cancel(id: todayId)).called(1);
      verifyNever(() => mockNotifications.zonedSchedule(
            id: todayId,
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledDate: any(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            payload: any(named: 'payload'),
          ));
      verify(() => mockNotifications.zonedSchedule(
            id: nextWeekId,
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledDate: any(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            payload: any(named: 'payload'),
          )).called(1);
    });

    test(
        'syncReminders keeps today\'s reminder after the session starts while '
        'attendance is not taken', () async {
      await settingsController.setEnabled(true);

      final event = Event(
        id: 'e1',
        title: 'Sunday Service',
        time: const TimeOfDay(hour: 10, minute: 0),
        frequency: 'Weekly',
        repeatingDays: ['Sunday'],
        createdAt: DateTime(2026, 1, 1),
      );

      when(() => mockEventRepo.fetchAllEvents()).thenAnswer((_) async => [event]);
      when(() => mockSessionRepo.fetchAllSessions()).thenAnswer((_) async => []);
      when(() => mockNotifications.zonedSchedule(
            id: any(named: 'id'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledDate: any(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            payload: any(named: 'payload'),
          )).thenAnswer((_) async {});

      final service = AttendanceReminderService(
        notificationsPlugin: mockNotifications,
        settingsController: settingsController,
        eventRepository: mockEventRepo,
        sessionRepository: mockSessionRepo,
      );

      await service.syncReminders(currentTime: DateTime(2026, 10, 25, 10, 20));

      final todayId = service.getNotificationId(event.id, DateTime(2026, 10, 25));
      verify(() => mockNotifications.zonedSchedule(
            id: todayId,
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledDate: any(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            payload: any(named: 'payload'),
          )).called(1);
      verifyNever(() => mockNotifications.cancel(id: todayId));
    });

    test('syncReminders skips an event handed off by someone else', () async {
      await settingsController.setEnabled(true);

      final handedOff = Event(
        id: 'handoff:e1',
        title: 'Borrowed',
        time: const TimeOfDay(hour: 0, minute: 0),
        frequency: 'One-time',
        oneTimeDate: DateTime(2026, 10, 25),
        handoffEventId: 'e1',
        createdAt: DateTime(2026, 1, 1),
      );

      when(() => mockEventRepo.fetchAllEvents())
          .thenAnswer((_) async => [handedOff]);
      when(() => mockSessionRepo.fetchAllSessions())
          .thenAnswer((_) async => []);

      final service = AttendanceReminderService(
        notificationsPlugin: mockNotifications,
        settingsController: settingsController,
        eventRepository: mockEventRepo,
        sessionRepository: mockSessionRepo,
      );
      await service.syncReminders(currentTime: DateTime(2026, 10, 25, 18, 0));

      verifyNever(() => mockNotifications.zonedSchedule(
            id: any(named: 'id'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledDate: any(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            payload: any(named: 'payload'),
          ));
    });

    test('syncReminders ignores a stored offset and fires one hour after start',
        () async {
      SharedPreferences.setMockInitialValues({
        ReminderSettingsController.enabledKey: true,
        // Retired offset selector; a stored 15-minute choice is ignored.
        'attendance_reminders_offset_minutes': 15,
      });
      final storedPrefs = await SharedPreferences.getInstance();
      final controller = ReminderSettingsController(prefs: storedPrefs);

      final event = Event(
        id: 'e1',
        title: 'Midweek Study',
        time: const TimeOfDay(hour: 19, minute: 0),
        frequency: 'One-time',
        oneTimeDate: DateTime(2026, 10, 25),
        createdAt: DateTime(2026, 1, 1),
      );

      when(() => mockEventRepo.fetchAllEvents()).thenAnswer((_) async => [event]);
      when(() => mockSessionRepo.fetchAllSessions()).thenAnswer((_) async => []);
      when(() => mockNotifications.zonedSchedule(
            id: any(named: 'id'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledDate: any(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            payload: any(named: 'payload'),
          )).thenAnswer((_) async {});

      final service = AttendanceReminderService(
        notificationsPlugin: mockNotifications,
        settingsController: controller,
        eventRepository: mockEventRepo,
        sessionRepository: mockSessionRepo,
      );

      await service.syncReminders(currentTime: DateTime(2026, 10, 25, 18, 0));

      final captured = verify(() => mockNotifications.zonedSchedule(
            id: any(named: 'id'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledDate: captureAny(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            payload: any(named: 'payload'),
          )).captured.single as DateTime;
      expect(
        captured.millisecondsSinceEpoch,
        DateTime(2026, 10, 25, 20, 0).millisecondsSinceEpoch,
      );
    });

    test('requestPermissions delegates to android implementation when present', () async {
      final mockAndroid = MockAndroidFlutterLocalNotificationsPlugin();
      when(() => mockNotifications.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>())
          .thenReturn(mockAndroid);
      when(() => mockNotifications.resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>())
          .thenReturn(null);
      when(() => mockAndroid.requestNotificationsPermission())
          .thenAnswer((_) async => true);

      final service = AttendanceReminderService(
        notificationsPlugin: mockNotifications,
        settingsController: settingsController,
        eventRepository: mockEventRepo,
        sessionRepository: mockSessionRepo,
      );

      final granted = await service.requestPermissions();
      expect(granted, isTrue);
      verify(() => mockAndroid.requestNotificationsPermission()).called(1);
    });

    test('requestPermissions delegates to iOS implementation when present', () async {
      final mockIOS = MockIOSFlutterLocalNotificationsPlugin();
      when(() => mockNotifications.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>())
          .thenReturn(null);
      when(() => mockNotifications.resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>())
          .thenReturn(mockIOS);
      when(() => mockIOS.requestPermissions(
            alert: any(named: 'alert'),
            badge: any(named: 'badge'),
            sound: any(named: 'sound'),
          )).thenAnswer((_) async => true);

      final service = AttendanceReminderService(
        notificationsPlugin: mockNotifications,
        settingsController: settingsController,
        eventRepository: mockEventRepo,
        sessionRepository: mockSessionRepo,
      );

      final granted = await service.requestPermissions();
      expect(granted, isTrue);
      verify(() => mockIOS.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          )).called(1);
    });

    test('initialize subscribes to streamSessions and triggers syncReminders on change', () async {
      final sessionController = StreamController<List<Session>>.broadcast();
      when(() => mockSessionRepo.streamSessions())
          .thenAnswer((_) => sessionController.stream);
      when(() => mockNotifications.initialize(
            settings: any(named: 'settings'),
            onDidReceiveNotificationResponse:
                any(named: 'onDidReceiveNotificationResponse'),
          )).thenAnswer((_) async => true);

      final service = AttendanceReminderService(
        notificationsPlugin: mockNotifications,
        settingsController: settingsController,
        eventRepository: mockEventRepo,
        sessionRepository: mockSessionRepo,
      );

      await service.initialize();

      // Controller is disabled by default, syncReminders calls cancelAll()
      sessionController.add([]);
      await Future<void>.delayed(Duration.zero);

      verify(() => mockNotifications.cancelAll()).called(1);
      service.dispose();
      await sessionController.close();
    });
  });
}
