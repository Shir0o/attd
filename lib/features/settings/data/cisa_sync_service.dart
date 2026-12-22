import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/logging/app_logger.dart';
import '../../../data/session.dart';
import '../../hub/domain/event.dart';
import 'cisa_token_store.dart';

final _log = AppLogger('CisaSync');

class CisaSyncConfig {
  const CisaSyncConfig({
    required this.cisaSyncUrl,
    required this.cisaSyncToken,
    this.tokenStatus = CisaTokenStatus.ok,
  });

  final String cisaSyncUrl;
  final String cisaSyncToken;

  /// Whether [cisaSyncToken] could be read from secure storage.
  final CisaTokenStatus tokenStatus;

  bool get isConfigured =>
      cisaSyncUrl.trim().isNotEmpty && cisaSyncToken.trim().isNotEmpty;
}

class CisaSyncResult {
  const CisaSyncResult({
    required this.success,
    required this.isConfigured,
    this.statusCode,
    this.errorMessage,
  });

  final bool success;
  final bool isConfigured;
  final int? statusCode;
  final String? errorMessage;
}

class CisaSyncService {
  CisaSyncService({http.Client? client, CisaTokenStore? tokenStore})
      : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _tokenStore = tokenStore ?? CisaTokenStore();

  final http.Client _client;
  final bool _ownsClient;
  final CisaTokenStore _tokenStore;

  static const String keyCisaSyncUrl = 'cisa_sync_url';

  /// The URL stays in `SharedPreferences`; the token lives in secure storage
  /// (see [CisaTokenStore]).
  Future<CisaSyncConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final token = await _tokenStore.read();
    return CisaSyncConfig(
      cisaSyncUrl: prefs.getString(keyCisaSyncUrl) ?? '',
      cisaSyncToken: token.token,
      tokenStatus: token.status,
    );
  }

  Future<void> saveUrl(String cisaSyncUrl) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(keyCisaSyncUrl, cisaSyncUrl.trim());
  }

  /// Stores the token in secure storage. An empty token clears it; that throws
  /// [CisaTokenClearException] if the secure copy could not be deleted.
  Future<void> saveToken(String cisaSyncToken) =>
      _tokenStore.write(cisaSyncToken.trim());

  Future<void> saveConfig({
    required String cisaSyncUrl,
    required String cisaSyncToken,
  }) async {
    await saveUrl(cisaSyncUrl);
    await saveToken(cisaSyncToken);
  }

  Map<String, dynamic> buildPayload({
    required Session session,
    Event? event,
  }) {
    final attdEventId = event?.id ?? session.eventId ?? session.id;
    final eventName = session.title;
    final frequency = event?.frequency ?? 'One-time';
    final repeatingDays = event?.repeatingDays ?? const <String>[];

    String eventTime;
    if (event != null) {
      final hourStr = event.time.hour.toString().padLeft(2, '0');
      final minStr = event.time.minute.toString().padLeft(2, '0');
      eventTime = '$hourStr:$minStr';
    } else {
      final hourStr = session.sessionDate.hour.toString().padLeft(2, '0');
      final minStr = session.sessionDate.minute.toString().padLeft(2, '0');
      eventTime = '$hourStr:$minStr';
    }

    final sessionDate = DateFormat('yyyy-MM-dd').format(session.sessionDate);

    final records = session.records.map((r) {
      final statusStr = r.isLate ? 'late' : r.status.name;
      return {
        'memberId': r.memberId,
        'attendee': r.attendee,
        'status': statusStr,
        'isLate': r.isLate,
        'recordedAt': r.recordedAt.toIso8601String(),
      };
    }).toList();

    return {
      'attdEventId': attdEventId,
      'eventName': eventName,
      'frequency': frequency,
      'repeatingDays': repeatingDays,
      'eventTime': eventTime,
      'sessionDate': sessionDate,
      'records': records,
    };
  }

  Future<CisaSyncResult> syncSession({
    required Session session,
    Event? event,
  }) async {
    final config = await loadConfig();
    switch (config.tokenStatus) {
      case CisaTokenStatus.unavailable:
        return const CisaSyncResult(
          success: false,
          isConfigured: true,
          errorMessage:
              'Could not read the CISA Sync Token from secure storage. Try again.',
        );
      case CisaTokenStatus.lost:
        return const CisaSyncResult(
          success: false,
          isConfigured: false,
          errorMessage:
              'The saved CISA Sync Token could not be recovered. Enter it again in Settings.',
        );
      case CisaTokenStatus.ok:
        break;
    }
    if (!config.isConfigured) {
      return const CisaSyncResult(
        success: false,
        isConfigured: false,
        errorMessage: 'CISA Sync URL and Token must be configured in Settings.',
      );
    }

    final uri = Uri.tryParse(config.cisaSyncUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return const CisaSyncResult(
        success: false,
        isConfigured: true,
        errorMessage: 'CISA Sync URL must use HTTPS (https://).',
      );
    }

    try {
      final payload = buildPayload(session: session, event: event);
      final request = http.Request('POST', uri)
        ..followRedirects = false
        ..headers.addAll({
          'Content-Type': 'application/json',
          'x-sync-token': config.cisaSyncToken,
        })
        ..body = jsonEncode(payload);
      final streamed = await _client.send(request);
      final response = await http.Response.fromStream(streamed);

      _log.info('CISA Sync response: ${response.statusCode}');

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return CisaSyncResult(
          success: true,
          isConfigured: true,
          statusCode: response.statusCode,
        );
      } else if (response.statusCode == 401) {
        return CisaSyncResult(
          success: false,
          isConfigured: true,
          statusCode: response.statusCode,
          errorMessage: 'Unauthorized: Invalid CISA Sync Token.',
        );
      } else {
        return CisaSyncResult(
          success: false,
          isConfigured: true,
          statusCode: response.statusCode,
          errorMessage:
              'Server error (${response.statusCode}): ${response.body.isNotEmpty ? response.body : "Request failed."}',
        );
      }
    } catch (e, st) {
      _log.warning('CISA Sync network or client failure', e, st);
      return CisaSyncResult(
        success: false,
        isConfigured: true,
        errorMessage: 'Sync failed due to a network failure: $e',
      );
    }
  }

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
