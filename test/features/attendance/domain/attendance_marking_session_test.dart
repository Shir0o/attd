import 'dart:async';

import 'package:attendance_tracker/data/session.dart';
import 'package:attendance_tracker/data/session_record.dart';
import 'package:attendance_tracker/data/session_repository.dart';
import 'package:attendance_tracker/data/session_version.dart';
import 'package:attendance_tracker/features/attendance/data/attendance_repository.dart';
import 'package:attendance_tracker/features/attendance/domain/attendance_marking_session.dart';
import 'package:attendance_tracker/features/attendance/models/attendance_status.dart';
import 'package:attendance_tracker/features/attendance/models/family.dart';
import 'package:attendance_tracker/features/attendance/models/member.dart';
import 'package:attendance_tracker/features/hub/data/event_repository.dart';
import 'package:attendance_tracker/features/hub/domain/event.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSessionRepository extends SessionRepository {
  List<Session> savedSnapshots = [];
  final List<String> deletedSessionIds = [];
  final List<Completer<void>> pendingSaveCompleters = [];
  bool simulateSlowSaves = false;
  Object? errorToThrow;

  @override
  Future<Session> saveSnapshot(Session session, {required String actor}) async {
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    if (simulateSlowSaves) {
      final completer = Completer<void>();
      pendingSaveCompleters.add(completer);
      await completer.future;
    }
    savedSnapshots.add(session);
    return session.copyWith(
      currentVersion: session.currentVersion + 1,
      updatedAt: DateTime.now(),
    );
  }

  @override
  Future<void> deleteSession(String sessionId, {required String actor}) async {
    deletedSessionIds.add(sessionId);
  }

  @override
  Future<Session> createSession({
    required String title,
    String? eventId,
    required DateTime sessionDate,
    required String actor,
    required List<SessionRecord> records,
  }) =>
      throw UnimplementedError();

  @override
  Future<Session> duplicate(String sessionId, {required String actor}) =>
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
  Future<void> pruneSoftDeleted(DateTime threshold) async {}

  @override
  Future<void> refresh() async {}

  @override
  Stream<List<Session>> streamSessions() => Stream.value([]);
}

class _FakeAttendanceRepository extends AttendanceRepository {
  List<Family> families = [];
  final List<Family> addedFamilies = [];
  final List<({String familyId, Member member})> addedMembers = [];

  @override
  Future<List<Family>> fetchFamilies() async => families;

  @override
  Future<void> saveFamilies(List<Family> updated) async {
    families = updated;
  }

  @override
  Future<Family> addFamily(String displayName, {bool isAutoSingleton = false}) async {
    final family = Family(
      id: 'fam-${addedFamilies.length + 1}',
      displayName: displayName,
      isAutoSingleton: isAutoSingleton,
      members: const [],
    );
    addedFamilies.add(family);
    families.add(family);
    return family;
  }

  @override
  Future<Family> addMember(String familyId, Member member) async {
    addedMembers.add((familyId: familyId, member: member));
    final index = families.indexWhere((f) => f.id == familyId);
    if (index >= 0) {
      final updated = families[index].copyWith(
        members: [...families[index].members, member],
      );
      families[index] = updated;
      return updated;
    }
    return Family(id: familyId, displayName: member.displayName, members: [member]);
  }

  @override
  Future<void> pruneSoftDeleted(DateTime threshold) async {}

  @override
  Future<void> refresh() async {}

  @override
  Stream<List<Family>> streamFamilies() => Stream.value(families);
}

class _FakeEventRepository extends EventRepository {
  List<Event> events = [];
  final List<Event> updatedEvents = [];

  @override
  Future<void> createEvent(Event event) async {
    events.add(event);
  }

  @override
  Future<void> updateEvent(Event event) async {
    updatedEvents.add(event);
    final index = events.indexWhere((e) => e.id == event.id);
    if (index >= 0) {
      events[index] = event;
    } else {
      events.add(event);
    }
  }

  @override
  Future<void> deleteEvent(String eventId) async {}

  @override
  Future<Event?> findEventById(String eventId) async {
    try {
      return events.firstWhere((e) => e.id == eventId);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> pruneSoftDeleted(DateTime threshold) async {}

  @override
  Future<void> refresh() async {}

  @override
  Stream<List<Event>> streamEvents() => Stream.value(events);
}

void main() {
  group('AttendanceMarkingSession', () {
    late _FakeSessionRepository sessionRepo;
    late _FakeAttendanceRepository attendanceRepo;
    late _FakeEventRepository eventRepo;
    late Member memberA;
    late Member memberB;
    late Member memberC;
    late Session baseSession;
    late Event baseEvent;
    late List<Family> baseFamilies;

    setUp(() {
      sessionRepo = _FakeSessionRepository();
      attendanceRepo = _FakeAttendanceRepository();
      eventRepo = _FakeEventRepository();

      memberA = Member(id: 'm1', displayName: 'Alice Adams');
      memberB = Member(id: 'm2', displayName: 'Bob Brown');
      memberC = Member(id: 'm3', displayName: 'Charlie Clark');

      baseEvent = Event(
        id: 'event-1',
        title: 'Sunday Service',
        time: const TimeOfDay(hour: 9, minute: 0),
        frequency: 'Weekly',
        memberIds: ['m1', 'm2'],
        createdAt: DateTime(2026, 1, 1),
      );
      eventRepo.events.add(baseEvent);

      baseFamilies = [
        Family(id: 'fam-a', displayName: 'Adams Family', members: [memberA]),
        Family(id: 'fam-b', displayName: 'Brown Family', members: [memberB]),
      ];
      attendanceRepo.families.addAll(baseFamilies);

      baseSession = Session(
        id: 'session-100',
        eventId: 'event-1',
        title: 'Sunday Service',
        sessionDate: DateTime(2026, 10, 14),
        createdBy: 'User',
        createdAt: DateTime(2026, 10, 14, 9, 0),
        updatedAt: DateTime(2026, 10, 14, 9, 0),
        records: [
          SessionRecord(
            memberId: 'm1',
            attendee: 'Alice Adams',
            status: AttendanceStatus.present,
            recordedAt: DateTime(2026, 10, 14, 9, 0),
            recordedBy: 'User',
          ),
          SessionRecord(
            memberId: 'm2',
            attendee: 'Bob Brown',
            status: AttendanceStatus.absent,
            recordedAt: DateTime(2026, 10, 14, 9, 0),
            recordedBy: 'User',
          ),
        ],
      );
    });

    test('a new session starts with nobody marked', () async {
      final fresh = baseSession.copyWith(records: const []);
      final markingSession = AttendanceMarkingSession(
        session: fresh,
        baseMembers: [memberA, memberB],
        sessionRepository: sessionRepo,
      );

      expect(markingSession.hasUserEdits, isFalse);
      expect(markingSession.getStatus(memberA), AttendanceStatus.absent);
      expect(markingSession.getStatus(memberB), AttendanceStatus.absent);

      await markingSession.markMember(memberA, AttendanceStatus.present);
      expect(markingSession.hasUserEdits, isTrue);
    });

    test('initializes with the session records and nothing to undo', () {
      final markingSession = AttendanceMarkingSession(
        session: baseSession,
        baseMembers: [memberA, memberB],
        event: baseEvent,
        sessionRepository: sessionRepo,
        attendanceRepository: attendanceRepo,
        eventRepository: eventRepo,
      );

      expect(markingSession.session.id, 'session-100');
      expect(markingSession.sessionMembers.length, 2);
      expect(markingSession.getStatus(memberA), AttendanceStatus.present);
      expect(markingSession.getStatus(memberB), AttendanceStatus.absent);
      expect(markingSession.canUndo, isFalse);
    });

    test('optimistic marking updates state immediately and enqueues background save', () async {
      final markingSession = AttendanceMarkingSession(
        session: baseSession,
        baseMembers: [memberA, memberB],
        event: baseEvent,
        sessionRepository: sessionRepo,
        attendanceRepository: attendanceRepo,
        eventRepository: eventRepo,
      );

      var notified = false;
      markingSession.addListener(() => notified = true);

      // Optimistic mark
      markingSession.markMember(memberB, AttendanceStatus.present);

      expect(notified, isTrue);
      expect(markingSession.getStatus(memberB), AttendanceStatus.present);
      expect(markingSession.hasUserEdits, isTrue);
      expect(markingSession.canUndo, isTrue);

      // Await pending saves
      await markingSession.drain();
      expect(sessionRepo.savedSnapshots.length, 1);
      expect(
        sessionRepo.savedSnapshots.first.records
            .firstWhere((r) => r.memberId == 'm2')
            .status,
        AttendanceStatus.present,
      );
    });

    test('consecutive marks are serialized strictly in FIFO order', () async {
      sessionRepo.simulateSlowSaves = true;
      final markingSession = AttendanceMarkingSession(
        session: baseSession,
        baseMembers: [memberA, memberB],
        sessionRepository: sessionRepo,
      );

      // Rapid swipes without awaiting
      final f1 = markingSession.markMember(memberA, AttendanceStatus.absent);
      final f2 = markingSession.markMember(memberB, AttendanceStatus.present);
      final f3 = markingSession.markMember(memberA, AttendanceStatus.present);

      // Session state is immediately optimistic
      expect(markingSession.getStatus(memberA), AttendanceStatus.present);
      expect(markingSession.getStatus(memberB), AttendanceStatus.present);

      // Yield event loop so the first queued save runs
      await Future<void>.delayed(Duration.zero);
      expect(sessionRepo.pendingSaveCompleters.length, 1);
      sessionRepo.pendingSaveCompleters[0].complete();
      await Future<void>.delayed(Duration.zero);

      expect(sessionRepo.pendingSaveCompleters.length, 2);
      sessionRepo.pendingSaveCompleters[1].complete();
      await Future<void>.delayed(Duration.zero);

      expect(sessionRepo.pendingSaveCompleters.length, 3);
      sessionRepo.pendingSaveCompleters[2].complete();
      await Future<void>.delayed(Duration.zero);

      await Future.wait([f1, f2, f3]);
      expect(sessionRepo.savedSnapshots.length, 3);

      // Verify sequence of saved snapshots
      expect(
        sessionRepo.savedSnapshots[0].records
            .firstWhere((r) => r.memberId == 'm1')
            .status,
        AttendanceStatus.absent,
      );
      expect(
        sessionRepo.savedSnapshots[1].records
            .firstWhere((r) => r.memberId == 'm2')
            .status,
        AttendanceStatus.present,
      );
      expect(
        sessionRepo.savedSnapshots[2].records
            .firstWhere((r) => r.memberId == 'm1')
            .status,
        AttendanceStatus.present,
      );
    });

    test('addGuest records mark with null memberId without modifying Event or Directory', () async {
      final markingSession = AttendanceMarkingSession(
        session: baseSession,
        baseMembers: [memberA, memberB],
        event: baseEvent,
        sessionRepository: sessionRepo,
        attendanceRepository: attendanceRepo,
        eventRepository: eventRepo,
      );

      final guest = await markingSession.addGuest('Walkin Wendy');
      await markingSession.drain();

      expect(guest.isVisitor, isTrue);
      expect(guest.displayName, 'Walkin Wendy');
      expect(guest.id, isEmpty);

      // Guest added to sessionMembers
      expect(
        markingSession.sessionMembers.any((m) => m.displayName == 'Walkin Wendy'),
        isTrue,
      );

      // Record in session has null memberId
      final guestRecord = markingSession.session.records.firstWhere(
        (r) => r.attendee == 'Walkin Wendy',
      );
      expect(guestRecord.memberId, isNull);
      expect(guestRecord.status, AttendanceStatus.present);

      // Zero calls to attendanceRepository or eventRepository
      expect(attendanceRepo.addedFamilies, isEmpty);
      expect(attendanceRepo.addedMembers, isEmpty);
      expect(eventRepo.updatedEvents, isEmpty);
      expect(baseEvent.memberIds, isNot(contains('')));
    });

    test('addAttendee for regular member creates global directory member and updates event roster', () async {
      final markingSession = AttendanceMarkingSession(
        session: baseSession,
        baseMembers: [memberA, memberB],
        event: baseEvent,
        sessionRepository: sessionRepo,
        attendanceRepository: attendanceRepo,
        eventRepository: eventRepo,
      );

      final newRegular = await markingSession.addAttendee(
        'David Daniels',
        isPresent: true,
        isGuest: false,
      );
      await markingSession.drain();

      expect(newRegular.isVisitor, isFalse);
      expect(newRegular.displayName, 'David Daniels');
      expect(newRegular.id, isNotEmpty);

      // Created in attendance repo
      expect(attendanceRepo.addedFamilies.length, 1);
      expect(attendanceRepo.addedFamilies.first.displayName, 'David Daniels');
      expect(attendanceRepo.addedMembers.length, 1);
      expect(attendanceRepo.addedMembers.first.member.id, newRegular.id);

      // Added to event roster
      expect(eventRepo.updatedEvents.length, 1);
      expect(eventRepo.updatedEvents.first.memberIds, contains(newRegular.id));
      expect(markingSession.event?.memberIds, contains(newRegular.id));

      // Recorded in session with stable memberId
      final record = markingSession.session.records.firstWhere(
        (r) => r.memberId == newRegular.id,
      );
      expect(record.attendee, 'David Daniels');
      expect(record.status, AttendanceStatus.present);
    });

    test('addAttendee with existingMember ensures member is in event roster', () async {
      final markingSession = AttendanceMarkingSession(
        session: baseSession,
        baseMembers: [memberA, memberB],
        event: baseEvent,
        sessionRepository: sessionRepo,
        attendanceRepository: attendanceRepo,
        eventRepository: eventRepo,
      );

      // memberC is not yet in baseEvent
      expect(baseEvent.memberIds, isNot(contains(memberC.id)));

      final added = await markingSession.addAttendee(
        memberC.displayName,
        isPresent: true,
        isGuest: false,
        existingMember: memberC,
      );
      await markingSession.drain();

      expect(added.id, memberC.id);
      expect(eventRepo.updatedEvents.length, 1);
      expect(eventRepo.updatedEvents.first.memberIds, contains(memberC.id));

      final record = markingSession.session.records.firstWhere(
        (r) => r.memberId == memberC.id,
      );
      expect(record.status, AttendanceStatus.present);
    });

    group('matchGuest', () {
      final guestMark = SessionRecord(
        attendee: 'Charlie C',
        status: AttendanceStatus.present,
        isLate: true,
        recordedAt: DateTime(2026, 10, 14, 9, 5),
        recordedBy: 'User',
      );
      final guest =
          Member(id: 'visitor_Charlie C', displayName: 'Charlie C', isVisitor: true);

      AttendanceMarkingSession start(
        List<SessionRecord> extra, {
        List<String> excluded = const [],
      }) =>
          AttendanceMarkingSession(
            session: baseSession.copyWith(
              records: [...baseSession.records, ...extra],
              excludedMemberIds: excluded,
            ),
            baseMembers: [memberA, memberB],
            event: baseEvent,
            sessionRepository: sessionRepo,
            attendanceRepository: attendanceRepo,
            eventRepository: eventRepo,
          );

      test('turns the guest mark into the member\'s own and joins the roster',
          () async {
        final marking = start([guestMark]);

        final match = await marking.matchGuest(guest, memberC);

        expect(match, isNotNull);
        final saved = sessionRepo.savedSnapshots.last.records;
        expect(saved, hasLength(3));
        final mark = saved.singleWhere((r) => r.memberId == 'm3');
        expect(mark.attendee, 'Charlie Clark');
        expect(mark.status, AttendanceStatus.present);
        expect(mark.isLate, isTrue);
        expect(mark.recordedAt, guestMark.recordedAt);
        expect(saved.where(AttendanceMarkingSession.isGuestRecord), isEmpty);
        expect(eventRepo.events.single.memberIds, ['m1', 'm2', 'm3']);
        expect(marking.sessionMembers.map((m) => m.id), ['m1', 'm2', 'm3']);
      });

      test('a guest marked here wins over the member\'s own absence', () async {
        final marking = start([guestMark]);

        await marking.matchGuest(guest, memberB);

        final saved = sessionRepo.savedSnapshots.last.records;
        expect(saved, hasLength(2));
        expect(marking.getStatus(memberB), AttendanceStatus.present);
        expect(eventRepo.updatedEvents, isEmpty);
      });

      test('keeps the member\'s own mark when both are here', () async {
        final marking = start([guestMark]);

        await marking.matchGuest(guest, memberA);

        final saved = sessionRepo.savedSnapshots.last.records;
        expect(saved, hasLength(2));
        final mark = saved.singleWhere((r) => r.memberId == 'm1');
        expect(mark.isLate, isFalse);
        expect(mark.recordedAt, DateTime(2026, 10, 14, 9, 0));
      });

      test('works when the guest was typed with the member\'s exact name',
          () async {
        final marking =
            start([guestMark.copyWith(attendee: 'Charlie Clark')]);

        await marking.matchGuest(
          guest.copyWith(displayName: 'Charlie Clark'),
          memberC,
        );

        final saved = sessionRepo.savedSnapshots.last.records;
        expect(saved, hasLength(3));
        expect(saved.last.memberId, 'm3');
      });

      test('undo puts back both marks and the roster, and keeps later marks',
          () async {
        final marking = start([guestMark], excluded: ['m3']);

        final match = (await marking.matchGuest(guest, memberC))!;
        expect(marking.session.excludedMemberIds, isEmpty);
        await marking.markMember(memberB, AttendanceStatus.present);
        await marking.undoMatchGuest(match);

        final saved = sessionRepo.savedSnapshots.last;
        expect(saved.records, hasLength(3));
        expect(saved.records, contains(same(guestMark)));
        expect(saved.records.where((r) => r.memberId == 'm3'), isEmpty);
        expect(saved.excludedMemberIds, ['m3']);
        expect(marking.getStatus(memberB), AttendanceStatus.present);
        expect(eventRepo.events.single.memberIds, ['m1', 'm2']);
      });

      test('undo leaves someone who was already on the roster there', () async {
        final marking = start([guestMark]);

        final match = (await marking.matchGuest(guest, memberB))!;
        await marking.undoMatchGuest(match);

        expect(marking.getStatus(memberB), AttendanceStatus.absent);
        expect(marking.session.records, hasLength(3));
        expect(eventRepo.updatedEvents, isEmpty);
      });

      test('changes nothing when there is no such guest', () async {
        final marking = start(const []);

        expect(await marking.matchGuest(guest, memberC), isNull);
        expect(sessionRepo.savedSnapshots, isEmpty);
        expect(eventRepo.updatedEvents, isEmpty);
      });
    });

    test('undo rolls back session to exact prior state and persists restored snapshot', () async {
      final markingSession = AttendanceMarkingSession(
        session: baseSession,
        baseMembers: [memberA, memberB],
        sessionRepository: sessionRepo,
      );

      expect(markingSession.canUndo, isFalse);
      expect(markingSession.getStatus(memberB), AttendanceStatus.absent);

      // Mark member B present
      await markingSession.markMember(memberB, AttendanceStatus.present);
      expect(markingSession.canUndo, isTrue);
      expect(markingSession.getStatus(memberB), AttendanceStatus.present);

      // Undo
      final restored = await markingSession.undo();
      await markingSession.drain();

      expect(restored, isNotNull);
      expect(markingSession.getStatus(memberB), AttendanceStatus.absent);
      expect(markingSession.canUndo, isFalse);

      // Verifies that a restore snapshot write was persisted
      expect(sessionRepo.savedSnapshots.length, 2);
      expect(
        sessionRepo.savedSnapshots.last.records
            .firstWhere((r) => r.memberId == 'm2')
            .status,
        AttendanceStatus.absent,
      );
    });

    test('editMemberName and removeMemberFromSession update records properly', () async {
      final markingSession = AttendanceMarkingSession(
        session: baseSession,
        baseMembers: [memberA, memberB],
        sessionRepository: sessionRepo,
      );

      await markingSession.editMemberName(memberA, 'Alice Alison');
      expect(
        markingSession.session.records.firstWhere((r) => r.memberId == 'm1').attendee,
        'Alice Alison',
      );

      await markingSession.removeMemberFromSession(memberA);
      expect(
        markingSession.session.records.any((r) => r.memberId == 'm1'),
        isFalse,
      );
      expect(markingSession.session.excludedMemberIds, contains('m1'));
    });

    test('drain and discardSession cleanly drain pending background writes before delete', () async {
      final markingSession = AttendanceMarkingSession(
        session: baseSession,
        baseMembers: [memberA, memberB],
        sessionRepository: sessionRepo,
      );

      // Start an un-awaited mark
      markingSession.markMember(memberA, AttendanceStatus.absent);

      // Discard session
      await markingSession.discardSession(actor: 'System (Cleanup)');

      // Verify that save snapshot finished first, and then deleteSession was called
      expect(sessionRepo.savedSnapshots.length, 1);
      expect(sessionRepo.deletedSessionIds, ['session-100']);
    });

    test('save error is captured and broadcast on saveErrors stream without breaking queue', () async {
      sessionRepo.errorToThrow = StateError('Disk full');
      final markingSession = AttendanceMarkingSession(
        session: baseSession,
        baseMembers: [memberA, memberB],
        sessionRepository: sessionRepo,
      );

      Object? receivedError;
      final sub = markingSession.saveErrors.listen((e) => receivedError = e);

      markingSession.markMember(memberA, AttendanceStatus.absent);
      await markingSession.drain();
      await Future<void>.delayed(Duration.zero);

      expect(receivedError, isA<StateError>());
      await sub.cancel();
      markingSession.dispose();
    });
  });

  group('recordAbsencesForUnmarked', () {
    late _FakeSessionRepository repo;
    late Session base;
    final a = Member(id: 'm1', displayName: 'Alice');
    final b = Member(id: 'm2', displayName: 'Bob');
    final c = Member(id: 'm3', displayName: 'Cara');

    setUp(() {
      repo = _FakeSessionRepository();
      base = Session(
        id: 's',
        title: 'T',
        sessionDate: DateTime(2026, 1, 1),
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
        createdBy: 'User',
        currentVersion: 1,
        records: const [],
      );
    });

    AttendanceMarkingSession build(List<Member> members, {Session? session}) =>
        AttendanceMarkingSession(
          session: session ?? base,
          baseMembers: members,
          sessionRepository: repo,
        );

    test('fills only missing members and leaves existing records unchanged',
        () async {
      final s = build([a, b, c]);
      await s.markMember(a, AttendanceStatus.present, isLate: true);
      final before = s.findRecordFor(a)!;

      await s.recordAbsencesForUnmarked();

      expect(s.session.records, hasLength(3));
      expect(s.findRecordFor(a), before);
      for (final m in [b, c]) {
        final r = s.findRecordFor(m)!;
        expect(r.status, AttendanceStatus.absent);
        expect(r.memberId, m.id);
        expect(r.attendee, m.displayName);
        expect(r.recordedBy, 'System (Preseed)');
      }
      expect(repo.savedSnapshots.last.records, hasLength(3));
      s.dispose();
    });

    test('is idempotent', () async {
      final s = build([a, b]);
      await s.recordAbsencesForUnmarked();
      final saves = repo.savedSnapshots.length;
      await s.recordAbsencesForUnmarked();
      expect(s.session.records, hasLength(2));
      expect(repo.savedSnapshots.length, saves);
      s.dispose();
    });

    test('counts a member listed under two families once', () async {
      final s = build([a, b, a]);
      await s.recordAbsencesForUnmarked();
      expect(s.session.records.where((r) => r.memberId == 'm1'), hasLength(1));
      expect(s.session.records, hasLength(2));
      s.dispose();
    });

    test('skips guests and excluded members', () async {
      final guest = Member(id: '', displayName: 'Walk-in', isVisitor: true);
      final s = build(
        [a, b, guest],
        session: base.copyWith(excludedMemberIds: ['m2']),
      );
      await s.recordAbsencesForUnmarked();
      expect(s.session.records.map((r) => r.memberId), ['m1']);
      s.dispose();
    });

    test('does not count as user edits until called, and writes nothing at start',
        () {
      final s = build([a, b]);
      expect(s.hasUserEdits, isFalse);
      expect(repo.savedSnapshots, isEmpty);
      s.dispose();
    });
  });
}
