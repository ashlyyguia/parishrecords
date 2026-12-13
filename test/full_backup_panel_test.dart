import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:parishrecord/screens/admin/widgets/full_backup_panel.dart';
import 'package:parishrecord/services/backup_service.dart';

Map<String, dynamic> statusJson({bool configured = true, Map<String, dynamic>? lastRun}) => {
      'telegramConfigured': configured,
      'autoBackup': true,
      'backupTime': '02:00',
      'lastRun': lastRun,
    };

class _Fake {
  _Fake({this.configured = true});
  bool configured;
  final requests = <http.Request>[];

  MockClient get client => MockClient((req) async {
        requests.add(req);
        final path = req.url.path;
        if (path.endsWith('/status')) return http.Response(jsonEncode(statusJson(configured: configured)), 200);
        if (path.endsWith('/import')) {
          final dry = req.url.queryParameters['dryRun'] != 'false';
          return http.Response(jsonEncode({'dryRun': dry, 'counts': {'users': 2, 'records': 1}, 'total': 3, 'skipped': {'audit_logs': 4}}), 200);
        }
        if (path.endsWith('/telegram')) {
          return http.Response(
              jsonEncode({'at': '2026-12-12T18:00:00.000Z', 'trigger': 'manual', 'status': 'success', 'total': 3}), 200);
        }
        if (path.endsWith('/export')) {
          return http.Response.bytes([1, 2], 200, headers: {'content-disposition': 'attachment; filename="b.json.gz"'});
        }
        return http.Response('{}', 404);
      });
}

Future<void> _pump(WidgetTester tester, _Fake fake, {List<BackupDownload>? saved}) async {
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: FullBackupPanel(
          service: BackupService(client: fake.client, idToken: () async => 't'),
          pickFile: () async => PickedBackupFile(name: 'old.json.gz', bytes: Uint8List.fromList([7])),
          saveFile: (d) async => saved?.add(d),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('restore: preview counts, confirm, then import for real', (tester) async {
    final fake = _Fake();
    await _pump(tester, fake);

    await tester.tap(find.byKey(const Key('backup-pick')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('backup-preview')), findsOneWidget);
    expect(find.textContaining('old.json.gz'), findsOneWidget);
    expect(find.text('users'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(fake.requests.where((r) => r.url.path.endsWith('/import')).single.url.queryParameters['dryRun'], 'true');
    expect(find.byKey(const Key('backup-preview-users')), findsOneWidget);
    expect(find.text('Not restored: audit_logs (4)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('backup-restore')));
    await tester.pumpAndSettle();
    expect(find.textContaining('overwrite 3 documents'), findsOneWidget);
    expect(find.byKey(const Key('backup-confirm-users')), findsOneWidget);
    expect(find.textContaining('Includes 2 user accounts'), findsWidgets);

    await tester.tap(find.byKey(const Key('backup-confirm')));
    await tester.pumpAndSettle();

    final imports = fake.requests.where((r) => r.url.path.endsWith('/import')).toList();
    expect(imports, hasLength(2));
    expect(imports.last.url.queryParameters['dryRun'], 'false');
    expect(find.byKey(const Key('backup-result')), findsOneWidget);
    expect(find.text('Restored 3 documents.'), findsOneWidget);
  });

  testWidgets('cancelling the confirm dialog does not import', (tester) async {
    final fake = _Fake();
    await _pump(tester, fake);
    await tester.tap(find.byKey(const Key('backup-pick')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('backup-restore')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fake.requests.where((r) => r.url.path.endsWith('/import')), hasLength(1));
    expect(find.byKey(const Key('backup-result')), findsNothing);
  });

  testWidgets('download saves the server file', (tester) async {
    final fake = _Fake();
    final saved = <BackupDownload>[];
    await _pump(tester, fake, saved: saved);
    await tester.tap(find.byKey(const Key('backup-download')));
    await tester.pumpAndSettle();
    expect(saved.single.filename, 'b.json.gz');
  });

  testWidgets('Telegram: send now when configured', (tester) async {
    final fake = _Fake();
    await _pump(tester, fake);
    expect(find.text('Telegram connected'), findsOneWidget);
    await tester.tap(find.byKey(const Key('backup-telegram')));
    await tester.pumpAndSettle();
    expect(fake.requests.where((r) => r.url.path.endsWith('/telegram')), hasLength(1));
    expect(find.text('Backup sent to Telegram'), findsOneWidget);
  });

  testWidgets('Telegram: send button disabled when not configured', (tester) async {
    final off = _Fake(configured: false);
    await _pump(tester, off);
    expect(find.text('Telegram not configured'), findsOneWidget);
    final button = tester.widget<FilledButton>(find.byKey(const Key('backup-telegram')));
    expect(button.onPressed, isNull);
  });

  testWidgets('import errors are shown', (tester) async {
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/status')) return http.Response(jsonEncode(statusJson()), 200);
      return http.Response(jsonEncode({'error': 'This is not a Parish Record backup file'}), 400);
    });
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: FullBackupPanel(
            service: BackupService(client: client, idToken: () async => 't'),
            pickFile: () async => PickedBackupFile(name: 'x.json', bytes: Uint8List.fromList([1])),
            saveFile: (_) async {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('backup-pick')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('backup-error')), findsOneWidget);
    expect(find.textContaining('This is not a Parish Record backup file'), findsOneWidget);
    expect(find.byKey(const Key('backup-preview')), findsNothing);
  });

  testWidgets('a failing file picker shows a readable error', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: FullBackupPanel(
            service: BackupService(client: _Fake().client, idToken: () async => 't'),
            pickFile: () async => throw Exception('denied'),
            saveFile: (d) async {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('backup-pick')));
    await tester.pumpAndSettle();
    expect(find.text('Could not open the file: denied'), findsOneWidget);
  });
}
