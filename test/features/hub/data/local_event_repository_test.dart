import 'dart:convert';
import 'dart:io';

import 'package:attendance_tracker/features/checkon/domain/check_on_follow_up.dart';
import 'package:attendance_tracker/features/hub/data/local_event_repository.dart';
import 'package:attendance_tracker/features/hub/domain/event.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LocalJsonEventRepository', () {
    late Directory tempDir;
    late LocalJsonEventRepository repository;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('event_repo_test');
      repository = LocalJsonEventRepository(storagePath: tempDir.path);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('streamEvents emits empty list initially', () async {
      expectLater(
        repository.streamEvents(),
        emits(isEmpty),
      );
    });

    test('fetchAllEvents does not re-emit on streamEvents', () async {
      // A read that emits feeds a loop: reminder sync reads events on every
      // sessions emission, and the hub reloads sessions on every events one.
      await repository.fetchAllEvents();
      var emissions = 0;
      final sub = repository.streamEvents().listen((_) => emissions++);
      await pumpEventQueue();
      final before = emissions;

      await repository.fetchAllEvents();
      await pumpEventQueue();

      expect(emissions, before);
      await sub.cancel();
    });

    test('createEvent adds event', () async {
      final now = DateTime.now();
      final event = Event(
        id: '1',
        title: 'New Event',
        time: const TimeOfDay(hour: 10, minute: 0),
        frequency: 'Weekly',
        repeatingDays: ['Monday'],
        createdAt: now,
      );

      await repository.createEvent(event);

      final events = await repository.streamEvents().first;
      expect(events.length, 1);
      expect(events.first.id, '1');
    });

    test('updateEvent modifies existing event', () async {
      final now = DateTime.now();
      final event = Event(
        id: '1',
        title: 'Original Title',
        time: const TimeOfDay(hour: 10, minute: 0),
        frequency: 'Weekly',
        createdAt: now,
      );

      await repository.createEvent(event);

      final updated = Event(
        id: '1',
        title: 'Updated Title',
        time: const TimeOfDay(hour: 11, minute: 0),
        frequency: 'Monthly',
        createdAt: now,
      );

      await repository.updateEvent(updated);

      final events = await repository.streamEvents().first;
      expect(events.first.title, 'Updated Title');
      expect(events.first.time.hour, 11);
    });

    test('deleteEvent removes event', () async {
      final now = DateTime.now();
      final event = Event(
        id: '1',
        title: 'To Delete',
        time: const TimeOfDay(hour: 10, minute: 0),
        frequency: 'Weekly',
        createdAt: now,
      );

      await repository.createEvent(event);
      await repository.deleteEvent('1');

      final events = await repository.streamEvents().first;
      expect(events, isEmpty);
    });

    test('persistence works across instances', () async {
      final now = DateTime.now();
      final event = Event(
        id: '1',
        title: 'Persisted Event',
        time: const TimeOfDay(hour: 10, minute: 0),
        frequency: 'Weekly',
        createdAt: now,
      );

      await repository.createEvent(event);

      final newRepo = LocalJsonEventRepository(storagePath: tempDir.path);

      // Wait for first emission
      final events = await newRepo.streamEvents().first;

      expect(events.length, 1);
      expect(events.first.title, 'Persisted Event');
    });

    test('ignores empty and malformed storage files', () async {
      final file = File('${tempDir.path}/events.json');
      await file.writeAsString('');

      expect(await repository.streamEvents().first, isEmpty);

      await file.writeAsString('{not json');
      await repository.refresh();

      expect(await repository.streamEvents().first, isEmpty);
    });

    test('findEventById returns existing event and null for missing event',
        () async {
      final now = DateTime.now();
      final event = Event(
        id: '1',
        title: 'Find Me',
        time: const TimeOfDay(hour: 10, minute: 0),
        frequency: 'Weekly',
        createdAt: now,
      );

      await repository.createEvent(event);

      expect((await repository.findEventById('1'))?.title, 'Find Me');
      expect(await repository.findEventById('missing'), isNull);
    });

    test('updateEvent and deleteEvent ignore missing events', () async {
      final now = DateTime.now();
      final event = Event(
        id: '1',
        title: 'Only Event',
        time: const TimeOfDay(hour: 10, minute: 0),
        frequency: 'Weekly',
        createdAt: now,
      );

      await repository.createEvent(event);
      await repository.updateEvent(
        Event(
          id: 'missing',
          title: 'Missing',
          time: const TimeOfDay(hour: 11, minute: 0),
          frequency: 'Weekly',
          createdAt: now,
        ),
      );
      await repository.deleteEvent('missing');

      final events = await repository.streamEvents().first;
      expect(events, hasLength(1));
      expect(events.single.title, 'Only Event');
    });

    test('pruneSoftDeleted removes only old deleted events', () async {
      final now = DateTime(2026, 5, 17);
      final staleDeleted = Event(
        id: 'old',
        title: 'Old Deleted',
        time: const TimeOfDay(hour: 9, minute: 0),
        frequency: 'Weekly',
        createdAt: now,
        deletedAt: now.subtract(const Duration(days: 30)),
      );
      final recentDeleted = Event(
        id: 'recent',
        title: 'Recent Deleted',
        time: const TimeOfDay(hour: 10, minute: 0),
        frequency: 'Weekly',
        createdAt: now,
        deletedAt: now.subtract(const Duration(days: 1)),
      );
      final active = Event(
        id: 'active',
        title: 'Active',
        time: const TimeOfDay(hour: 11, minute: 0),
        frequency: 'Weekly',
        createdAt: now,
      );
      await File('${tempDir.path}/events.json').writeAsString(
        jsonEncode([
          staleDeleted.toJson(),
          recentDeleted.toJson(),
          active.toJson(),
        ]),
      );

      await repository.pruneSoftDeleted(now.subtract(const Duration(days: 7)));

      final reloaded = LocalJsonEventRepository(storagePath: tempDir.path);
      expect(await reloaded.findEventById('old'), isNull);
      expect((await reloaded.findEventById('recent'))?.deletedAt, isNotNull);
      expect((await reloaded.findEventById('active'))?.title, 'Active');
    });

    test('pruneSoftDeleted deletes .bak snapshots that retain tombstones',
        () async {
      final now = DateTime(2026, 5, 17);
      final staleDeleted = Event(
        id: 'old',
        title: 'Old Deleted',
        time: const TimeOfDay(hour: 9, minute: 0),
        frequency: 'Weekly',
        createdAt: now.subtract(const Duration(days: 40)),
        deletedAt: now.subtract(const Duration(days: 30)),
      );
      final main = File('${tempDir.path}/events.json');
      final backup = File('${tempDir.path}/events.json.bak');
      await main.writeAsString(jsonEncode([staleDeleted.toJson()]));
      await backup.writeAsString(jsonEncode([staleDeleted.toJson()]));

      await repository.pruneSoftDeleted(now.subtract(const Duration(days: 7)));

      expect(backup.existsSync(), isFalse);
      final raw = jsonDecode(await main.readAsString()) as List;
      expect(raw, isEmpty);
    });

    test('pruneSoftDeleted removes stale .bak even when main is already clean',
        () async {
      final now = DateTime(2026, 5, 17);
      final main = File('${tempDir.path}/events.json');
      final backup = File('${tempDir.path}/events.json.bak');
      await main.writeAsString('[]');
      await backup.writeAsString(jsonEncode([
        {
          'id': 'old',
          'title': 'Old Deleted',
          'time': '09:00',
          'frequency': 'Weekly',
          'createdAt': now.subtract(const Duration(days: 40)).toIso8601String(),
          'deletedAt': now.subtract(const Duration(days: 30)).toIso8601String(),
        }
      ]));

      await repository.pruneSoftDeleted(now.subtract(const Duration(days: 7)));

      expect(backup.existsSync(), isFalse);
      expect(await main.readAsString(), '[]');
    });

    test('loadRawEvents recovers from healthy backup file when main file is corrupted', () async {
      final mainFile = File('${tempDir.path}/events.json');
      final backupFile = File('${tempDir.path}/events.json.bak');

      // Create a valid backup
      final now = DateTime.now();
      final events = [
        Event(
          id: 'test-event-id',
          title: 'From Backup Event',
          time: const TimeOfDay(hour: 9, minute: 30),
          frequency: 'Weekly',
          createdAt: now,
        )
      ];
      await backupFile.writeAsString(jsonEncode(events.map((e) => e.toJson()).toList()));

      // Corrupt the main file
      await mainFile.writeAsString('{corrupted json');

      await repository.refresh();
      final loaded = await repository.streamEvents().first;

      expect(loaded.length, 1);
      expect(loaded.first.title, 'From Backup Event');

      // Verify main file has been healed
      expect(mainFile.existsSync(), isTrue);
      expect(jsonDecode(mainFile.readAsStringSync()), isList);
    });

    test('loadRawEvents recovers from healthy backup file when main file is missing', () async {
      final mainFile = File('${tempDir.path}/events.json');
      final backupFile = File('${tempDir.path}/events.json.bak');

      if (mainFile.existsSync()) {
        mainFile.deleteSync();
      }

      // Create a valid backup
      final now = DateTime.now();
      final events = [
        Event(
          id: 'test-event-id-2',
          title: 'From Backup Event 2',
          time: const TimeOfDay(hour: 9, minute: 30),
          frequency: 'Weekly',
          createdAt: now,
        )
      ];
      await backupFile.writeAsString(jsonEncode(events.map((e) => e.toJson()).toList()));

      await repository.refresh();
      final loaded = await repository.streamEvents().first;

      expect(loaded.length, 1);
      expect(loaded.first.title, 'From Backup Event 2');

      // Verify main file has been restored
      expect(mainFile.existsSync(), isTrue);
    });

    test('loadRawEvents catches backup recovery error when main file is missing and backup is corrupted', () async {
      final mainFile = File('${tempDir.path}/events.json');
      final backupFile = File('${tempDir.path}/events.json.bak');

      if (mainFile.existsSync()) {
        mainFile.deleteSync();
      }
      await backupFile.writeAsString('invalid json');

      await repository.refresh();
      final loaded = await repository.streamEvents().first;
      expect(loaded, isEmpty);
    });

    test('loadRawEvents catches backup recovery error when main file is corrupted and backup is corrupted', () async {
      final mainFile = File('${tempDir.path}/events.json');
      final backupFile = File('${tempDir.path}/events.json.bak');

      await mainFile.writeAsString('invalid json');
      await backupFile.writeAsString('invalid json');

      await repository.refresh();
      final loaded = await repository.streamEvents().first;
      expect(loaded, isEmpty);
    });

    test('save error is caught and logged', () async {
      final invalidRepo = LocalJsonEventRepository(storagePath: '/non_existent_directory/events.json');
      // Should not throw because save catches error
      await invalidRepo.createEvent(Event(
        id: 'test',
        title: 'Test',
        time: const TimeOfDay(hour: 9, minute: 0),
        frequency: 'Weekly',
        createdAt: DateTime.now(),
      ));
    });

    test('fetchAllEvents and saveEvents work correctly', () async {
      final now = DateTime.now();
      final events = [
        Event(
          id: 'e-1',
          title: 'Custom Event',
          time: const TimeOfDay(hour: 10, minute: 0),
          frequency: 'One-time',
          createdAt: now,
        )
      ];
      await repository.saveEvents(events);
      final fetched = await repository.fetchAllEvents();
      expect(fetched.length, 1);
      expect(fetched.first.title, 'Custom Event');
    });

    test('save error restores from backup', () async {
      final subDir = Directory('${tempDir.path}/restore_test');
      await subDir.create(recursive: true);
      final repo = LocalJsonEventRepository(storagePath: subDir.path);
      
      await repo.createEvent(Event(
        id: 'initial',
        title: 'Initial Event',
        time: const TimeOfDay(hour: 9, minute: 0),
        frequency: 'Weekly',
        createdAt: DateTime.now(),
      ));
      
      await repo.createEvent(Event(
        id: 'initial2',
        title: 'Initial Event 2',
        time: const TimeOfDay(hour: 9, minute: 0),
        frequency: 'Weekly',
        createdAt: DateTime.now(),
      ));

      final backupFile = File('${subDir.path}/events.json.bak');
      expect(backupFile.existsSync(), isTrue);

      final mainFile = File('${subDir.path}/events.json');
      if (mainFile.existsSync()) {
        mainFile.deleteSync();
      }

      final tempDirVar = Directory('${mainFile.path}.tmp');
      await tempDirVar.create(recursive: true);

      await repo.createEvent(Event(
        id: 'fail',
        title: 'Fail Event',
        time: const TimeOfDay(hour: 9, minute: 0),
        frequency: 'Weekly',
        createdAt: DateTime.now(),
      ));

      expect(mainFile.existsSync(), isTrue);
      // Clean up the directory created at tmp path so it doesn't block other tests
      await tempDirVar.delete(recursive: true);
    });

    test('Who to check on answers survive a restart', () async {
      final event = Event(
        id: 'e1',
        title: 'Study',
        time: const TimeOfDay(hour: 9, minute: 0),
        frequency: 'Weekly',
        createdAt: DateTime(2026, 1, 1),
      );
      await repository.createEvent(event);
      await repository.updateEvent(event.copyWith(
        checkOnFollowUps: {
          'm1': CheckOnFollowUp(
            flag: 'goneQuiet',
            lastPresent: DateTime(2026, 3, 4),
          ),
        },
        checkOnStopFlagging: {'m2'},
      ));

      final reopened = LocalJsonEventRepository(storagePath: tempDir.path);
      final loaded = (await reopened.fetchAllEvents()).single;
      expect(loaded.checkOnFollowUps['m1']!.flag, 'goneQuiet');
      expect(loaded.checkOnFollowUps['m1']!.lastPresent, DateTime(2026, 3, 4));
      expect(loaded.checkOnStopFlagging, {'m2'});
    });
  });
}
