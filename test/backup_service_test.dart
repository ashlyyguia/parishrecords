import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:parishrecord/services/backup_service.dart';

BackupService serviceWith(MockClientHandler handler) => BackupService(
      client: MockClient(handler),
      idToken: () async => 'tok',
    );

void main() {
  test('status parses settings and last run, sends the token', () async {
    late http.Request seen;
    final s = serviceWith((req) async {
      seen = req;
      return http.Response(
        jsonEncode({
          'telegramConfigured': true,
          'autoBackup': true,
          'backupTime': '05:15',
          'lastRun': {
            'at': '2026-12-12T18:00:00.000Z',
            'trigger': 'schedule',
            'status': 'success',
            'error': null,
            'total': 9,
            'sizeBytes': 100,
          },
        }),
        200,
      );
    });

    final st = await s.status();

    expect(seen.url.path, endsWith('/admin/backup/status'));
    expect(seen.headers['Authorization'], 'Bearer tok');
    expect(st.telegramConfigured, isTrue);
    expect(st.autoBackup, isTrue);
    expect(st.backupTime, '05:15');
    expect(st.lastRun!.at, DateTime.utc(2026, 12, 12, 18));
    expect(st.lastRun!.succeeded, isTrue);
    expect(st.lastRun!.total, 9);
  });

  test('status with no run', () async {
    final s = serviceWith((_) async => http.Response(
        jsonEncode({'telegramConfigured': false, 'autoBackup': false, 'backupTime': '02:00', 'lastRun': null}),
        200));
    expect((await s.status()).lastRun, isNull);
  });

  test('downloadBackup returns bytes and the server filename', () async {
    final s = serviceWith((req) async => http.Response.bytes(
          [1, 2, 3],
          200,
          headers: {'content-disposition': 'attachment; filename="parish-backup-2026-12-13-0200.json.gz"'},
        ));
    final d = await s.downloadBackup();
    expect(d.filename, 'parish-backup-2026-12-13-0200.json.gz');
    expect(d.bytes, Uint8List.fromList([1, 2, 3]));
  });

  test('filenameFrom falls back when the header is missing or odd', () {
    expect(BackupService.filenameFrom(null, fallback: 'x.gz'), 'x.gz');
    expect(BackupService.filenameFrom('attachment', fallback: 'x.gz'), 'x.gz');
    expect(BackupService.filenameFrom('attachment; filename=a.json.gz', fallback: 'x'), 'a.json.gz');
  });

  test('importBackup posts raw bytes with the dryRun flag', () async {
    late http.Request seen;
    final s = serviceWith((req) async {
      seen = req;
      return http.Response(jsonEncode({'dryRun': false, 'counts': {'users': 2, 'records': 1}, 'total': 3}), 200);
    });

    final r = await s.importBackup(Uint8List.fromList([9, 9]), dryRun: false);

    expect(seen.method, 'POST');
    expect(seen.url.path, endsWith('/admin/backup/import'));
    expect(seen.url.queryParameters['dryRun'], 'false');
    expect(seen.bodyBytes, [9, 9]);
    expect(seen.headers['Content-Type'], 'application/gzip');
    expect(r.dryRun, isFalse);
    expect(r.counts, {'users': 2, 'records': 1});
    expect(r.total, 3);
  });

  test('backend error messages surface as exceptions', () async {
    final s = serviceWith((_) async =>
        http.Response(jsonEncode({'error': 'This is not a Parish Record backup file'}), 400));
    expect(
      () => s.importBackup(Uint8List(1), dryRun: true),
      throwsA(predicate((e) => e.toString().contains('This is not a Parish Record backup file'))),
    );
  });

  test('sendToTelegram returns the run, or throws the Telegram error', () async {
    final ok = serviceWith((_) async => http.Response(
        jsonEncode({'at': '2026-12-12T18:00:00.000Z', 'trigger': 'manual', 'status': 'success', 'total': 4}), 200));
    expect((await ok.sendToTelegram()).trigger, 'manual');

    final bad = serviceWith((_) async => http.Response(
        jsonEncode({'error': 'Telegram rejected the backup: chat not found', 'run': {}}), 502));
    expect(
      () => bad.sendToTelegram(),
      throwsA(predicate((e) => e.toString().contains('chat not found'))),
    );
  });

  test('errorMessage falls back to the status code', () {
    expect(BackupService.errorMessage(http.Response('oops', 500)), 'Request failed (500)');
  });
}
