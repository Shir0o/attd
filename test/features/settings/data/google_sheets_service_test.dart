import 'dart:convert';
import 'dart:io';

import 'package:attendance_tracker/features/settings/data/google_sheets_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePathProviderPlatform extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProviderPlatform(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GoogleSheetsService', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('google_sheets_test');
      PathProviderPlatform.instance = _FakePathProviderPlatform(tempDir.path);
      SharedPreferences.setMockInitialValues({});
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('returns early for a blank Apps Script URL', () async {
      await GoogleSheetsService().syncAttendance('  ');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('last_sheets_sync_time'), isNull);
    });

    test('rejects non-HTTPS URLs without posting', () async {
      await File(p.join(tempDir.path, 'sessions.json')).writeAsString(
        jsonEncode([
          {
            'title': 'Sunday Service',
            'sessionDate': '2026-05-17T09:00:00.000',
            'updatedAt': '2026-05-17T10:00:00.000',
            'records': [
              {'attendee': 'Alex', 'status': 'present'},
            ],
          },
        ]),
      );
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        return http.Response('', HttpStatus.ok);
      });

      await GoogleSheetsService(client: client).syncAttendance(
        'http://script.google.test/sync',
      );

      expect(requestCount, 0);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('last_sheets_sync_time'), isNull);
    });

    test('returns without posting when there are no local sessions', () async {
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        return http.Response('', HttpStatus.ok);
      });

      await GoogleSheetsService(client: client).syncAttendance(
        'https://script.google.test/sync',
      );

      expect(requestCount, 0);
    });

    test('posts changed attendance records and stores sync time', () async {
      final sessionsFile = File(p.join(tempDir.path, 'sessions.json'));
      await File(p.join(tempDir.path, 'families.json')).writeAsString(
        jsonEncode([
          {
            'id': 'family-1',
            'members': [
              {'id': 'member-1', 'displayName': 'Alex'},
            ],
          },
        ]),
      );
      await sessionsFile.writeAsString(
        jsonEncode([
          {
            'title': 'Sunday Service',
            'sessionDate': '2026-05-17T09:00:00.000',
            'updatedAt': '2026-05-17T10:00:00.000',
            'records': [
              {'attendee': 'Alex', 'status': 'present'},
              {'attendee': 'Jordan', 'status': 'absent'},
            ],
          },
          {
            'title': 'Old Session',
            'sessionDate': '2026-05-10T09:00:00.000',
            'updatedAt': '2026-05-10T10:00:00.000',
            'records': [
              {'attendee': 'Taylor', 'status': 'present'},
            ],
          },
        ]),
      );
      SharedPreferences.setMockInitialValues({
        'last_sheets_sync_time': '2026-05-16T00:00:00.000',
      });

      http.Request? capturedRequest;
      final receivedBodies = <String>[];
      final client = MockClient((request) async {
        capturedRequest = request;
        receivedBodies.add(request.body);
        return http.Response('', HttpStatus.ok);
      });

      await GoogleSheetsService(client: client).syncAttendance(
        'https://script.google.test/sync',
      );

      expect(receivedBodies, hasLength(1));
      expect(capturedRequest, isNotNull);
      expect(capturedRequest!.followRedirects, isFalse);
      final payload = jsonDecode(receivedBodies.single) as Map<String, dynamic>;
      final records = payload['records'] as List<dynamic>;
      expect(records, hasLength(2));
      expect(records.first, {
        'date': '2026-05-17',
        'event': 'Sunday Service',
        'member': 'Alex',
        'name': '[2026-05-17] Sunday Service - Alex',
        'status': 'present',
        'late': false,
      });
      expect(
        records.map((record) => record['name']),
        isNot(contains('[2026-05-10] Old Session - Taylor')),
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('last_sheets_sync_time'), isNotNull);
    });

    test('sheets payload carries the late flag per record', () async {
      final sessionsFile = File(p.join(tempDir.path, 'sessions.json'));
      await sessionsFile.writeAsString(
        jsonEncode([
          {
            'title': 'Sunday Service',
            'sessionDate': '2026-05-17T09:00:00.000',
            'updatedAt': '2026-05-17T10:00:00.000',
            'records': [
              {
                'attendee': 'Late Larry',
                'status': 'present',
                'isLate': true,
              },
              {
                'attendee': 'On Time Ollie',
                'status': 'present',
                'isLate': false,
              },
              {
                'attendee': 'Legacy Lena',
                'status': 'present',
              },
            ],
          },
        ]),
      );

      final receivedBodies = <String>[];
      final client = MockClient((request) async {
        receivedBodies.add(request.body);
        return http.Response('', HttpStatus.ok);
      });

      await GoogleSheetsService(client: client).syncAttendance(
        'https://script.google.test/sync',
      );

      expect(receivedBodies, hasLength(1));
      final payload = jsonDecode(receivedBodies.single) as Map<String, dynamic>;
      final records = payload['records'] as List<dynamic>;
      expect(records, hasLength(3));
      expect(records[0]['late'], true);
      expect(records[1]['late'], false);
      // A record saved before the lateness feature syncs as not-late.
      expect(records[2]['late'], false);
    });

    test(
        'correctly populates structured fields for hyphenated event names like check-in',
        () async {
      final sessionsFile = File(p.join(tempDir.path, 'sessions.json'));
      await sessionsFile.writeAsString(
        jsonEncode([
          {
            'title': 'check-in',
            'sessionDate': '2026-05-17T09:00:00.000',
            'updatedAt': '2026-05-17T10:00:00.000',
            'records': [
              {'attendee': 'Alex Smith', 'status': 'present'},
            ],
          },
        ]),
      );

      final receivedBodies = <String>[];
      final client = MockClient((request) async {
        receivedBodies.add(request.body);
        return http.Response('', HttpStatus.ok);
      });

      await GoogleSheetsService(client: client).syncAttendance(
        'https://script.google.test/sync',
      );

      expect(receivedBodies, hasLength(1));
      final payload = jsonDecode(receivedBodies.single) as Map<String, dynamic>;
      final records = payload['records'] as List<dynamic>;
      expect(records.single, {
        'date': '2026-05-17',
        'event': 'check-in',
        'member': 'Alex Smith',
        'name': '[2026-05-17] check-in - Alex Smith',
        'status': 'present',
        'late': false,
      });
    });

    test('skips sessions without updatedAt or sessionDate', () async {
      final sessionsFile = File(p.join(tempDir.path, 'sessions.json'));
      await sessionsFile.writeAsString(
        jsonEncode([
          {
            'title': 'Missing Updated At',
            'sessionDate': '2026-05-17T09:00:00.000',
            'records': [
              {'attendee': 'Alex', 'status': 'present'},
            ],
          },
          {
            'title': 'Missing Date',
            'updatedAt': '2026-05-17T10:00:00.000',
            'records': [
              {'attendee': 'Jordan', 'status': 'absent'},
            ],
          },
        ]),
      );
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        return http.Response('', HttpStatus.ok);
      });

      await GoogleSheetsService(client: client).syncAttendance(
        'https://script.google.test/sync',
      );

      expect(requestCount, 0);
    });

    test('uses fallback title, attendee, and status values', () async {
      await File(p.join(tempDir.path, 'sessions.json')).writeAsString(
        jsonEncode([
          {
            'sessionDate': '2026-05-17T09:00:00.000',
            'updatedAt': '2026-05-17T10:00:00.000',
            'records': [{}],
          },
        ]),
      );
      await File(p.join(tempDir.path, 'families.json')).writeAsString(
        '{not json',
      );

      final receivedBodies = <String>[];
      final client = MockClient((request) async {
        receivedBodies.add(request.body);
        return http.Response('', HttpStatus.ok);
      });

      await GoogleSheetsService(client: client).syncAttendance(
        'https://script.google.test/sync',
      );

      final payload = jsonDecode(receivedBodies.single) as Map<String, dynamic>;
      expect((payload['records'] as List).single, {
        'date': '2026-05-17',
        'event': 'Untitled',
        'member': 'Unknown',
        'name': '[2026-05-17] Untitled - Unknown',
        'status': 'absent',
        'late': false,
      });
    });

    test('does not store sync time when server returns an error', () async {
      await File(p.join(tempDir.path, 'sessions.json')).writeAsString(
        jsonEncode([
          {
            'title': 'Sunday Service',
            'sessionDate': '2026-05-17T09:00:00.000',
            'updatedAt': '2026-05-17T10:00:00.000',
            'records': [
              {'attendee': 'Alex', 'status': 'present'},
            ],
          },
        ]),
      );
      final client = MockClient((request) async {
        return http.Response('bad', HttpStatus.internalServerError);
      });

      await GoogleSheetsService(client: client).syncAttendance(
        'https://script.google.test/sync',
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('last_sheets_sync_time'), isNull);
    });

    test('rethrows client errors', () async {
      await File(p.join(tempDir.path, 'sessions.json')).writeAsString(
        jsonEncode([
          {
            'title': 'Sunday Service',
            'sessionDate': '2026-05-17T09:00:00.000',
            'updatedAt': '2026-05-17T10:00:00.000',
            'records': [
              {'attendee': 'Alex', 'status': 'present'},
            ],
          },
        ]),
      );
      final client = MockClient((request) async {
        throw const SocketException('offline');
      });

      await expectLater(
        GoogleSheetsService(client: client).syncAttendance(
          'https://script.google.test/sync',
        ),
        throwsA(isA<SocketException>()),
      );
    });

    test('handles corrupted sessions.json file gracefully', () async {
      await File(p.join(tempDir.path, 'sessions.json')).writeAsString(
        '{not json',
      );
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        return http.Response('', HttpStatus.ok);
      });

      await GoogleSheetsService(client: client).syncAttendance(
        'https://script.google.test/sync',
      );

      expect(requestCount, 0);
    });

    test('ignores soft-deleted sessions during Google Sheets sync', () async {
      await File(p.join(tempDir.path, 'sessions.json')).writeAsString(
        jsonEncode([
          {
            'id': '9ea23756-5b3b-44a8-a4ce-9ef690422b86',
            'title': 'YA Meeting',
            'sessionDate': '2026-05-17T18:00:00.000',
            'updatedAt': '2026-06-25T01:52:16.892',
            'deletedAt': '2026-06-25T01:52:16.892',
            'records': [
              {'attendee': 'Alex', 'status': 'present'},
              {'attendee': 'Jordan', 'status': 'present'},
            ],
          },
          {
            'id': 'active-session-1',
            'title': 'Sunday Service',
            'sessionDate': '2026-05-18T10:00:00.000',
            'updatedAt': '2026-05-18T11:00:00.000',
            'records': [
              {'attendee': 'Sam', 'status': 'present'},
            ],
          },
        ]),
      );

      http.Request? capturedRequest;
      final client = MockClient((request) async {
        capturedRequest = request;
        return http.Response('{"status":"ok"}', HttpStatus.ok);
      });

      await GoogleSheetsService(client: client).syncAttendance(
        'https://script.google.test/sync',
      );

      expect(capturedRequest, isNotNull);
      final body = jsonDecode(capturedRequest!.body) as Map<String, dynamic>;
      final records = body['records'] as List<dynamic>;
      expect(records, hasLength(1));
      expect(records.first['member'], 'Sam');
      expect(records.first['event'], 'Sunday Service');
      // YA Meeting records must NOT be present
      expect(records.any((r) => r['event'] == 'YA Meeting'), isFalse);
    });

    test('sends syncToken when a secret is configured', () async {
      await File(p.join(tempDir.path, 'sessions.json')).writeAsString(
        jsonEncode([
          {
            'title': 'Sunday Service',
            'sessionDate': '2026-05-17T09:00:00.000',
            'updatedAt': '2026-05-17T10:00:00.000',
            'records': [
              {'attendee': 'Alex', 'status': 'present'},
            ],
          },
        ]),
      );
      final receivedBodies = <String>[];
      final client = MockClient((request) async {
        receivedBodies.add(request.body);
        return http.Response('', HttpStatus.ok);
      });

      await GoogleSheetsService(client: client).syncAttendance(
        'https://script.google.test/sync',
        secret: '  shared-secret  ',
      );

      final payload = jsonDecode(receivedBodies.single) as Map<String, dynamic>;
      expect(payload['syncToken'], 'shared-secret');
    });

    test('omits syncToken when no secret is configured', () async {
      await File(p.join(tempDir.path, 'sessions.json')).writeAsString(
        jsonEncode([
          {
            'title': 'Sunday Service',
            'sessionDate': '2026-05-17T09:00:00.000',
            'updatedAt': '2026-05-17T10:00:00.000',
            'records': [
              {'attendee': 'Alex', 'status': 'present'},
            ],
          },
        ]),
      );
      final receivedBodies = <String>[];
      final client = MockClient((request) async {
        receivedBodies.add(request.body);
        return http.Response('', HttpStatus.ok);
      });

      await GoogleSheetsService(client: client).syncAttendance(
        'https://script.google.test/sync',
      );

      final payload = jsonDecode(receivedBodies.single) as Map<String, dynamic>;
      expect(payload.containsKey('syncToken'), isFalse);
    });

    test('throws and does not store sync time when script rejects the request',
        () async {
      await File(p.join(tempDir.path, 'sessions.json')).writeAsString(
        jsonEncode([
          {
            'title': 'Sunday Service',
            'sessionDate': '2026-05-17T09:00:00.000',
            'updatedAt': '2026-05-17T10:00:00.000',
            'records': [
              {'attendee': 'Alex', 'status': 'present'},
            ],
          },
        ]),
      );
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({'status': 'error', 'message': 'Unauthorized'}),
          HttpStatus.ok,
        );
      });

      await expectLater(
        GoogleSheetsService(client: client).syncAttendance(
          'https://script.google.test/sync',
          secret: 'wrong',
        ),
        throwsA(
          isA<GoogleSheetsSyncException>().having(
            (e) => e.message,
            'message',
            'Unauthorized',
          ),
        ),
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('last_sheets_sync_time'), isNull);
    });
  });
}
