import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../services/backup_service.dart';

class PickedBackupFile {
  const PickedBackupFile({required this.name, required this.bytes});
  final String name;
  final Uint8List bytes;
}

/// Full-database backup: download, restore (merge) and Telegram status.
class FullBackupPanel extends StatefulWidget {
  const FullBackupPanel({
    super.key,
    required this.service,
    required this.pickFile,
    required this.saveFile,
    this.onOpenRecordExports,
  });

  final BackupService service;
  final Future<PickedBackupFile?> Function() pickFile;
  final Future<void> Function(BackupDownload) saveFile;
  final VoidCallback? onOpenRecordExports;

  @override
  State<FullBackupPanel> createState() => _FullBackupPanelState();
}

class _FullBackupPanelState extends State<FullBackupPanel> {
  BackupStatus? _status;
  String? _statusError;
  bool _downloading = false;
  bool _importing = false;
  bool _sending = false;
  PickedBackupFile? _picked;
  ImportResult? _preview;
  ImportResult? _result;
  String? _importError;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  String _message(Object e) => e.toString().replaceFirst('Exception: ', '');

  void _snack(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _loadStatus() async {
    try {
      final s = await widget.service.status();
      if (mounted) setState(() { _status = s; _statusError = null; });
    } catch (e) {
      if (mounted) setState(() => _statusError = _message(e));
    }
  }

  Future<void> _download() async {
    setState(() => _downloading = true);
    try {
      await widget.saveFile(await widget.service.downloadBackup());
      if (mounted) _snack('Backup downloaded');
    } catch (e) {
      if (mounted) _snack('Download failed: ${_message(e)}');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _pickAndPreview() async {
    final PickedBackupFile? file;
    try {
      file = await widget.pickFile();
    } catch (e) {
      if (mounted) setState(() => _importError = 'Could not open the file: ${_message(e)}');
      return;
    }
    if (file == null || !mounted) return;
    setState(() {
      _picked = file;
      _preview = null;
      _result = null;
      _importError = null;
      _importing = true;
    });
    try {
      final preview = await widget.service.importBackup(file.bytes, dryRun: true);
      if (mounted) setState(() => _preview = preview);
    } catch (e) {
      if (mounted) setState(() => _importError = _message(e));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _confirmAndRestore() async {
    final picked = _picked;
    final preview = _preview;
    if (picked == null || preview == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore backup?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This will overwrite ${preview.total} documents with the same IDs. Nothing will be deleted.',
            ),
            if (_usersLine(preview) != null) ...[
              const SizedBox(height: 8),
              Text(_usersLine(preview)!, key: const Key('backup-confirm-users')),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            key: const Key('backup-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() { _importing = true; _importError = null; });
    try {
      final result = await widget.service.importBackup(picked.bytes, dryRun: false);
      if (mounted) setState(() { _result = result; _preview = null; });
    } catch (e) {
      if (mounted) {
        setState(() => _importError =
            '${_message(e)}. Some documents may already be restored; running the same restore again is safe.');
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _sendNow() async {
    setState(() => _sending = true);
    try {
      await widget.service.sendToTelegram();
      if (mounted) _snack('Backup sent to Telegram');
    } catch (e) {
      if (mounted) _snack('Telegram backup failed: ${_message(e)}');
    } finally {
      await _loadStatus();
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _card(BuildContext context, String title, List<Widget> children) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }

  String? _usersLine(ImportResult r) {
    final n = r.counts['users'] ?? 0;
    if (n <= 0) return null;
    return 'Includes $n user accounts — their roles and profiles will be restored to the values in this file.';
  }

  String? _skippedLine(ImportResult r) {
    if (r.skipped.isEmpty) return null;
    final keys = r.skipped.keys.toList()..sort();
    return 'Not restored: ${keys.map((k) => '$k (${r.skipped[k]})').join(', ')}';
  }

  Widget _counts(Map<String, int> counts) {
    final keys = counts.keys.toList()..sort();
    return Column(
      children: [
        for (final k in keys)
          Row(children: [Expanded(child: Text(k)), Text('${counts[k]}')]),
      ],
    );
  }

  String _lastRunText(BackupRun run) {
    final when = run.at == null ? 'unknown time' : DateFormat('MMM d, yyyy h:mm a').format(run.at!.toLocal());
    final parts = <String>[when, run.trigger == 'schedule' ? 'automatic' : 'manual', run.status ?? 'unknown'];
    if (run.total != null) parts.add('${NumberFormat.decimalPattern().format(run.total)} documents');
    return 'Last run: ${parts.join(' · ')}';
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final errorColor = Theme.of(context).colorScheme.error;
    final busyRestore = _importing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(context, 'Full backup', [
          const Text('Download every collection in the database as one .json.gz file.'),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              key: const Key('backup-download'),
              onPressed: _downloading ? null : _download,
              icon: const Icon(Icons.download),
              label: Text(_downloading ? 'Preparing…' : 'Download full backup'),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        _card(context, 'Restore from backup', [
          const Text(
            'Documents in the file replace documents with the same ID. Nothing is deleted. '
            'You will see what the file contains before anything is written.',
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('backup-pick'),
              onPressed: busyRestore ? null : _pickAndPreview,
              icon: const Icon(Icons.upload_file),
              label: const Text('Choose backup file'),
            ),
          ),
          if (busyRestore) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          if (_importError != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_importError!, key: const Key('backup-error'), style: TextStyle(color: errorColor)),
            ),
          if (_preview != null)
            Padding(
              key: const Key('backup-preview'),
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${_picked?.name ?? 'File'} contains ${_preview!.total} documents:'),
                  const SizedBox(height: 8),
                  _counts(_preview!.counts),
                  if (_usersLine(_preview!) != null) ...[
                    const SizedBox(height: 8),
                    Text(_usersLine(_preview!)!, key: const Key('backup-preview-users')),
                  ],
                  if (_skippedLine(_preview!) != null) ...[
                    const SizedBox(height: 8),
                    Text(_skippedLine(_preview!)!, key: const Key('backup-preview-skipped')),
                  ],
                  const SizedBox(height: 12),
                  FilledButton(
                    key: const Key('backup-restore'),
                    onPressed: busyRestore ? null : _confirmAndRestore,
                    child: Text('Restore ${_preview!.total} documents'),
                  ),
                ],
              ),
            ),
          if (_result != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('Restored ${_result!.total} documents.', key: const Key('backup-result')),
            ),
        ]),
        const SizedBox(height: 16),
        _card(context, 'Telegram', [
          if (_statusError != null)
            Text('Could not load status: $_statusError', style: TextStyle(color: errorColor))
          else if (status == null)
            const LinearProgressIndicator()
          else ...[
            Chip(
              key: const Key('backup-telegram-status'),
              avatar: Icon(status.telegramConfigured ? Icons.check_circle : Icons.error_outline, size: 18),
              label: Text(status.telegramConfigured ? 'Telegram connected' : 'Telegram not configured'),
            ),
            const SizedBox(height: 8),
            Text(status.autoBackup
                ? 'Automatic backup: on, daily at ${status.backupTime} (Manila time).'
                : 'Automatic backup: off.'),
            const Text('Change the schedule in Settings.'),
            if (!status.telegramConfigured)
              const Text('Set TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID on the backend to enable Telegram.'),
            if (status.lastRun != null) ...[
              const SizedBox(height: 8),
              Text(_lastRunText(status.lastRun!), key: const Key('backup-last-run')),
              if (status.lastRun!.error != null)
                Text(status.lastRun!.error!, style: TextStyle(color: errorColor)),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const Key('backup-telegram'),
                onPressed: status.telegramConfigured && !_sending ? _sendNow : null,
                icon: const Icon(Icons.send),
                label: Text(_sending ? 'Sending…' : 'Send backup now'),
              ),
            ),
          ],
        ]),
        if (widget.onOpenRecordExports != null) ...[
          const SizedBox(height: 16),
          _card(context, 'Record exports', [
            const Text('Export sacramental records as CSV, JSON or PDF.'),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: widget.onOpenRecordExports,
                child: const Text('Open record exports'),
              ),
            ),
          ]),
        ],
      ],
    );
  }
}
