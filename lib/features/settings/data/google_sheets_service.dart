import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/logging/app_logger.dart';

final _log = AppLogger('GoogleSheets');

/// Thrown when the Apps Script rejects a sync with a JSON error response
/// (for example, an unauthorized or missing shared secret).
class GoogleSheetsSyncException implements Exception {
  const GoogleSheetsSyncException(this.message);

  final String message;

  @override
  String toString() => 'Google Sheets sync failed: $message';
}

class GoogleSheetsService {
  GoogleSheetsService({http.Client? client})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;

  static const String _lastSheetsSyncKey = 'last_sheets_sync_time';

  Future<void> syncAttendance(String webAppUrl, {String secret = ''}) async {
    final trimmedUrl = webAppUrl.trim();
    if (trimmedUrl.isEmpty) return;

    final uri = Uri.tryParse(trimmedUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      _log.warning('Google Sheets sync skipped: URL must use HTTPS (https://)');
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final lastSyncStr = prefs.getString(_lastSheetsSyncKey);
      final lastSync = lastSyncStr != null
          ? DateTime.parse(lastSyncStr)
          : DateTime.fromMillisecondsSinceEpoch(0);

      final payload = await _buildPayload(lastSync);
      if (payload == null) {
        _log.info('No new records to sync to Google Sheets');
        return;
      }

      final trimmedSecret = secret.trim();
      if (trimmedSecret.isNotEmpty) {
        payload['syncToken'] = trimmedSecret;
      }

      final request = http.Request('POST', uri)
        ..followRedirects = false
        ..headers.addAll({
          'Content-Type': 'text/plain',
        })
        ..body = jsonEncode(payload);
      final streamed = await _client.send(request);
      final response = await http.Response.fromStream(streamed);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final failure = _errorMessageFrom(response.body);
        if (failure != null) {
          _log.warning('Google Sheets sync rejected: $failure');
          throw GoogleSheetsSyncException(failure);
        }
        await prefs.setString(
            _lastSheetsSyncKey, DateTime.now().toIso8601String());
      }

      _log.info('Google Sheets sync response: ${response.statusCode}');
    } catch (e, st) {
      _log.error('Google Sheets sync failed', e, st);
      rethrow;
    }
  }

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }

  String? _errorMessageFrom(String body) {
    if (body.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['status'] == 'error') {
        final message = decoded['message'];
        return message is String && message.isNotEmpty ? message : 'error';
      }
    } catch (_) {
      // Plain-text or non-JSON success bodies are treated as success.
    }
    return null;
  }

  Future<Map<String, dynamic>?> _buildPayload(DateTime since) async {
    final docsDir = await getApplicationDocumentsDirectory();
    final sessionsFile = File(p.join(docsDir.path, 'sessions.json'));
    final familiesFile = File(p.join(docsDir.path, 'families.json'));

    if (!await sessionsFile.exists()) {
      return null;
    }

    final Map<String, String> memberNames = {};
    if (await familiesFile.exists()) {
      try {
        final content = await familiesFile.readAsString();
        final List<dynamic> familiesJson = jsonDecode(content);
        for (final f in familiesJson) {
          final members = f['members'] as List<dynamic>?;
          if (members != null) {
            for (final m in members) {
              memberNames[m['id']] = m['displayName'];
            }
          }
        }
      } catch (e, st) {
        _log.warning('Error loading families for Google Sheets sync', e, st);
      }
    }

    final List<dynamic> sessionsJson;
    try {
      final content = await sessionsFile.readAsString();
      if (content.isEmpty) return null;
      final decoded = jsonDecode(content);
      if (decoded is! List) return null;
      sessionsJson = decoded;
    } catch (e, st) {
      _log.warning('Error parsing sessions.json for Google Sheets sync', e, st);
      return null;
    }

    final dateFormat = DateFormat('yyyy-MM-dd');

    final List<Map<String, dynamic>> records = [];

    for (final s in sessionsJson) {
      if (s is! Map) continue;
      if (s['deletedAt'] != null) continue;

      final updatedAtStr = s['updatedAt'];
      if (updatedAtStr == null) continue;

      final updatedAt = DateTime.parse(updatedAtStr);
      // We sync if the session was UPDATED since the last sync.
      // This includes newly added historical sessions (since their updatedAt will be 'now').
      if (!updatedAt.isAfter(since)) continue;

      final sessionDateStr = s['sessionDate'];
      if (sessionDateStr == null) continue;

      final sessionDate = DateTime.parse(sessionDateStr);
      final dateStr = dateFormat.format(sessionDate);
      final title = s['title'] ?? 'Untitled';
      final sessionRecords = s['records'] as List<dynamic>?;

      if (sessionRecords != null) {
        for (final r in sessionRecords) {
          // The attendee field already contains the displayName (not the ID),
          // as per SessionRecord.toJson and its usage in the deck/summary pages.
          final attendeeName = r['attendee'] as String? ?? 'Unknown';
          final status = r['status'] as String? ?? 'absent';
          final isLate = r['isLate'] as bool? ?? false;

          records.add({
            'date': dateStr,
            'event': title,
            'member': attendeeName,
            'name': '[$dateStr] $title - $attendeeName',
            'status': status,
            'late': isLate,
          });
        }
      }
    }

    if (records.isEmpty) {
      return null;
    }

    final syncDate = DateTime.now();

    return {'date': syncDate.toIso8601String(), 'records': records};
  }
}
