import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:attendance_tracker/features/settings/data/local_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

void main() {
  late Directory tempDir;
  late List<XFile> sharedFiles;
  late String? sharedText;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('local_backup_service_');
    sharedFiles = [];
    sharedText = null;
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  LocalBackupService service() {
    return LocalBackupService(
      documentsDirectoryProvider: () async => tempDir,
      shareFiles: (files, {text}) async {
        sharedFiles = files;
        sharedText = text;
        return const ShareResult('success', ShareResultStatus.success);
      },
    );
  }

  LocalBackupService serviceWithShareText(LocalBackupShareText shareText) {
    return LocalBackupService(
      documentsDirectoryProvider: () async => tempDir,
      shareText: shareText,
      shareFiles: (files, {text}) async {
        sharedFiles = files;
        sharedText = text;
        return const ShareResult('success', ShareResultStatus.success);
      },
    );
  }

  test('createBackup zips existing local data files and shares the zip',
      () async {
    await File(p.join(tempDir.path, 'sessions.json')).writeAsString('[]');
    await File(p.join(tempDir.path, 'families.json')).writeAsString('[]');

    await service().createBackup();

    expect(sharedText, 'Attendance Tracker Backup');
    expect(sharedFiles, hasLength(1));
    expect(p.basename(sharedFiles.single.path), 'attendance_backup.zip');

    final bytes = await File(sharedFiles.single.path).readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    expect(archive.files.map((file) => file.name), contains('sessions.json'));
    expect(archive.files.map((file) => file.name), contains('families.json'));
  });

  test('createBackup uses injected share text', () async {
    await File(p.join(tempDir.path, 'sessions.json')).writeAsString('[]');

    await serviceWithShareText(
      const LocalBackupShareText(backup: 'Localized backup'),
    ).createBackup();

    expect(sharedText, 'Localized backup');
  });

  test('restoreFromBackup replaces files and keeps .restore.bak copies',
      () async {
    await File(p.join(tempDir.path, 'sessions.json'))
        .writeAsString('[{"id":"old"}]');
    await File(p.join(tempDir.path, 'families.json')).writeAsString('[]');
    final zip = File(p.join(tempDir.path, 'restore.zip'));
    await zip.writeAsBytes(_zip({
      'sessions.json': '[{"id":"new"}]',
      'families.json': '[{"id":"family"}]',
      'sessions_history.json': '{"sessions":[]}',
    }));

    final restored = await service().restoreFromBackup(zip);

    expect(
        restored,
        containsAll(
            ['sessions.json', 'families.json', 'sessions_history.json']));
    expect(
      await File(p.join(tempDir.path, 'sessions.json')).readAsString(),
      '[{"id":"new"}]',
    );
    expect(
      await File(p.join(tempDir.path, 'sessions.json.restore.bak'))
          .readAsString(),
      '[{"id":"old"}]',
    );
    expect(
      File(p.join(tempDir.path, 'sessions_history.json')).existsSync(),
      isTrue,
    );
  });

  test('restoreFromBackup rejects malformed JSON without touching local data',
      () async {
    final local = File(p.join(tempDir.path, 'sessions.json'));
    await local.writeAsString('[{"id":"keep"}]');
    final zip = File(p.join(tempDir.path, 'bad.zip'));
    await zip.writeAsBytes(_zip({'sessions.json': 'not json'}));

    await expectLater(
      service().restoreFromBackup(zip),
      throwsA(isA<FormatException>()),
    );
    expect(await local.readAsString(), '[{"id":"keep"}]');
  });

  test('restoreFromBackup rejects a ZIP with no backup files', () async {
    final zip = File(p.join(tempDir.path, 'empty.zip'));
    await zip.writeAsBytes(_zip({'readme.txt': 'not a backup'}));

    await expectLater(
      service().restoreFromBackup(zip),
      throwsA(isA<FormatException>()),
    );
  });
}

List<int> _zip(Map<String, String> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    final bytes = utf8.encode(entry.value);
    archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
  }
  return ZipEncoder().encode(archive);
}
