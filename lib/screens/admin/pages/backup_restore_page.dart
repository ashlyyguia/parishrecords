import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../services/backup_service.dart';
import '../../../services/export_service.dart';
import '../widgets/full_backup_panel.dart';

class AdminBackupRestorePage extends StatefulWidget {
  const AdminBackupRestorePage({super.key});

  @override
  State<AdminBackupRestorePage> createState() => _AdminBackupRestorePageState();
}

class _AdminBackupRestorePageState extends State<AdminBackupRestorePage> {
  final BackupService _service = BackupService();

  static Future<PickedBackupFile?> _pick() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final file = result?.files.single;
    if (file == null || file.bytes == null) return null;
    return PickedBackupFile(name: file.name, bytes: file.bytes!);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Backup & Restore', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 16),
              FullBackupPanel(
                service: _service,
                pickFile: _pick,
                saveFile: (d) => ExportService.saveBytes(d.bytes, d.filename, mimeType: 'application/gzip'),
                onOpenRecordExports: () => context.go('/admin/backup/records'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
