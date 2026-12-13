import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../config/backend.dart';

class BackupDownload {
  const BackupDownload({required this.filename, required this.bytes});
  final String filename;
  final Uint8List bytes;
}

class ImportResult {
  const ImportResult({
    required this.dryRun,
    required this.counts,
    required this.total,
    this.skipped = const {},
  });
  final bool dryRun;
  final Map<String, int> counts;
  final int total;

  /// Collection path -> documents in the file that are deliberately not restored.
  final Map<String, int> skipped;
}

class BackupRun {
  const BackupRun({this.at, this.trigger, this.status, this.error, this.total, this.sizeBytes});

  final DateTime? at;
  final String? trigger;
  final String? status;
  final String? error;
  final int? total;
  final int? sizeBytes;

  bool get succeeded => status == 'success';

  static BackupRun fromJson(Map<dynamic, dynamic> m) => BackupRun(
        at: m['at'] == null ? null : DateTime.tryParse(m['at'].toString()),
        trigger: m['trigger']?.toString(),
        status: m['status']?.toString(),
        error: m['error']?.toString(),
        total: (m['total'] as num?)?.toInt(),
        sizeBytes: (m['sizeBytes'] as num?)?.toInt(),
      );
}

class BackupStatus {
  const BackupStatus({
    required this.telegramConfigured,
    required this.autoBackup,
    required this.backupTime,
    this.lastRun,
  });

  final bool telegramConfigured;
  final bool autoBackup;
  final String backupTime;
  final BackupRun? lastRun;

  static BackupStatus fromJson(Map<dynamic, dynamic> m) => BackupStatus(
        telegramConfigured: m['telegramConfigured'] == true,
        autoBackup: m['autoBackup'] == true,
        backupTime: (m['backupTime'] ?? '02:00').toString(),
        lastRun: m['lastRun'] is Map ? BackupRun.fromJson(m['lastRun'] as Map) : null,
      );
}

/// Admin full-database backup via the backend (`/api/admin/backup/*`).
class BackupService {
  BackupService({http.Client? client, Future<String?> Function()? idToken})
      : _client = client ?? http.Client(),
        _idToken = idToken ?? (() async => FirebaseAuth.instance.currentUser?.getIdToken());

  final http.Client _client;
  final Future<String?> Function() _idToken;

  static const _long = Duration(minutes: 3);
  static const _short = Duration(seconds: 20);

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('${BackendConfig.apiBaseUrl}/admin/backup/$path').replace(queryParameters: query);

  Future<Map<String, String>> _auth() async {
    final token = await _idToken();
    if (token == null || token.isEmpty) throw Exception('Not authenticated');
    return {'Authorization': 'Bearer $token'};
  }

  static String errorMessage(http.Response r) {
    try {
      final body = jsonDecode(r.body);
      if (body is Map && body['error'] != null) return body['error'].toString();
    } catch (_) {}
    return 'Request failed (${r.statusCode})';
  }

  static String filenameFrom(String? contentDisposition, {required String fallback}) {
    if (contentDisposition == null) return fallback;
    final match = RegExp(r'filename="?([^";]+)"?').firstMatch(contentDisposition);
    final name = match?.group(1)?.trim();
    return (name == null || name.isEmpty) ? fallback : name;
  }

  Map<String, dynamic> _json(http.Response r) {
    if (r.statusCode != 200) throw Exception(errorMessage(r));
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }

  Future<BackupStatus> status() async {
    final r = await _client.get(_uri('status'), headers: await _auth()).timeout(_short);
    return BackupStatus.fromJson(_json(r));
  }

  Future<BackupDownload> downloadBackup() async {
    final r = await _client.get(_uri('export'), headers: await _auth()).timeout(_long);
    if (r.statusCode != 200) throw Exception(errorMessage(r));
    return BackupDownload(
      filename: filenameFrom(r.headers['content-disposition'], fallback: 'parish-backup.json.gz'),
      bytes: r.bodyBytes,
    );
  }

  Future<ImportResult> importBackup(Uint8List bytes, {required bool dryRun}) async {
    final r = await _client
        .post(
          _uri('import', {'dryRun': dryRun ? 'true' : 'false'}),
          headers: {...await _auth(), 'Content-Type': 'application/gzip'},
          body: bytes,
        )
        .timeout(_long);
    final m = _json(r);
    final counts = <String, int>{};
    (m['counts'] as Map? ?? {}).forEach((k, v) => counts[k.toString()] = (v as num).toInt());
    final skipped = <String, int>{};
    (m['skipped'] as Map? ?? {}).forEach((k, v) => skipped[k.toString()] = (v as num).toInt());
    return ImportResult(
      dryRun: m['dryRun'] == true,
      counts: counts,
      total: (m['total'] as num? ?? 0).toInt(),
      skipped: skipped,
    );
  }

  Future<BackupRun> sendToTelegram() async {
    final r = await _client.post(_uri('telegram'), headers: await _auth()).timeout(_long);
    return BackupRun.fromJson(_json(r));
  }
}
