import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/logging/app_logger.dart';

final _log = AppLogger('LocalBackup');

typedef DocumentsDirectoryProvider = Future<Directory> Function();
typedef ShareFiles = Future<ShareResult> Function(
  List<XFile> files, {
  String? text,
});
typedef PickBackupFile = Future<File?> Function();

class LocalBackupShareText {
  const LocalBackupShareText({
    this.backup = 'Attendance Tracker Backup',
  });

  final String backup;
}

class LocalBackupService {
  LocalBackupService({
    DocumentsDirectoryProvider? documentsDirectoryProvider,
    DocumentsDirectoryProvider? tempDirectoryProvider,
    ShareFiles? shareFiles,
    PickBackupFile? pickBackupFile,
    LocalBackupShareText shareText = const LocalBackupShareText(),
  })  : _documentsDirectoryProvider =
            documentsDirectoryProvider ?? getApplicationDocumentsDirectory,
        _tempDirectoryProvider =
            tempDirectoryProvider ?? getTemporaryDirectory,
        _shareFiles = shareFiles ??
            ((files, {text}) => Share.shareXFiles(files, text: text)),
        _pickBackupFile = pickBackupFile ?? _pickWithFilePicker,
        _shareText = shareText;

  final DocumentsDirectoryProvider _documentsDirectoryProvider;
  final DocumentsDirectoryProvider _tempDirectoryProvider;
  final ShareFiles _shareFiles;
  final PickBackupFile _pickBackupFile;
  final LocalBackupShareText _shareText;

  static const backupFiles = {
    'sessions.json',
    'families.json',
    'events.json',
    'sessions_history.json',
  };

  static Future<File?> _pickWithFilePicker() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
    final path = files.isEmpty ? null : files.first.path;
    return path == null ? null : File(path);
  }

  Future<File?> pickBackupFile() => _pickBackupFile();

  /// Extracts [zipFile] over the local data files. The current files are
  /// copied to `<name>.restore.bak` first; a malformed archive is rejected
  /// before anything is written. The copies are deleted once every file has
  /// been replaced. Returns the names of the restored files.
  Future<List<String>> restoreFromBackup(File zipFile) async {
    final docsDir = await _documentsDirectoryProvider();
    final archive = ZipDecoder().decodeBytes(await zipFile.readAsBytes());
    final contents = <String, List<int>>{};

    for (final file in archive) {
      if (!file.isFile) continue;
      final name = p.basename(file.name);
      if (!backupFiles.contains(name)) continue;
      final data = file.content as List<int>;
      try {
        final decoded = jsonDecode(utf8.decode(data));
        final valid =
            name == 'sessions_history.json' ? decoded is Map : decoded is List;
        if (!valid) {
          throw FormatException('$name has the wrong shape');
        }
      } on FormatException catch (e) {
        throw FormatException('Invalid backup file $name: ${e.message}');
      }
      contents[name] = data;
    }

    if (contents.isEmpty) {
      throw const FormatException(
        'That ZIP has no attendance backup files. Choose attendance_backup.zip.',
      );
    }

    final staged = <String, File>{};
    final backups = <String, File>{};
    final replaced = <String>[];
    try {
      for (final entry in contents.entries) {
        final temp = File(p.join(docsDir.path, '.${entry.key}.restore-new'));
        await temp.writeAsBytes(entry.value, flush: true);
        staged[entry.key] = temp;
      }

      for (final entry in contents.entries) {
        final target = File(p.join(docsDir.path, entry.key));
        final backup = File('${target.path}.restore.bak');
        if (await target.exists()) {
          if (await backup.exists()) await backup.delete();
          await target.copy(backup.path);
          backups[entry.key] = backup;
        }
        await staged[entry.key]!.rename(target.path);
        replaced.add(entry.key);
      }
    } catch (e, st) {
      for (final name in replaced) {
        final backup = backups[name];
        if (backup != null && await backup.exists()) {
          await backup.copy(p.join(docsDir.path, name));
        }
      }
      _log.error('Restore failed', e, st);
      rethrow;
    } finally {
      for (final file in staged.values) {
        if (await file.exists()) {
          await file.delete();
        }
      }
    }

    // The restore is complete; the rollback copies would otherwise keep old
    // plaintext JSON (including tombstones) past the retention window.
    for (final name in contents.keys) {
      final backup = File(p.join(docsDir.path, '$name.restore.bak'));
      try {
        if (await backup.exists()) {
          await backup.delete();
        }
      } catch (e, st) {
        _log.warning('Could not remove restore backup for $name', e, st);
      }
    }

    _log.info('Restored local backup files: ${contents.keys.join(', ')}');
    return contents.keys.toList();
  }

  Future<void> createBackup() async {
    try {
      final docsDir = await _documentsDirectoryProvider();
      final tempDir = await _tempDirectoryProvider();
      final filesToBackup = [
        'sessions.json',
        'families.json',
        'events.json',
        'sessions_history.json',
      ];

      final encoder = ZipFileEncoder();
      final backupPath = p.join(tempDir.path, 'attendance_backup.zip');
      encoder.create(backupPath);

      try {
        for (final fileName in filesToBackup) {
          final file = File(p.join(docsDir.path, fileName));
          if (await file.exists()) {
            await encoder.addFile(file);
          }
        }
      } finally {
        await encoder.close();
      }

      final backupFile = File(backupPath);
      if (await backupFile.exists()) {
        try {
          final result = await _shareFiles(
            [XFile(backupPath)],
            text: _shareText.backup,
          );

          if (result.status == ShareResultStatus.success) {
            _log.info('Backup shared successfully');
          }
        } finally {
          // The ZIP holds plaintext attendance data; remove it once shared.
          if (await backupFile.exists()) {
            await backupFile.delete();
          }
        }
      } else {
        throw Exception('Backup file creation failed');
      }
    } catch (e, st) {
      _log.error('Backup failed', e, st);
      rethrow;
    }
  }
}
