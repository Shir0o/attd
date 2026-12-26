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
  late List<int>? sharedBytes;
  late String? sharedText;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('local_backup_service_');
    sharedFiles = [];
    sharedBytes = null;
    sharedText = null;
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  LocalBackupService service({Directory? tempDirectory}) {
    return LocalBackupService(
      documentsDirectoryProvider: () async => tempDir,
      tempDirectoryProvider: () async => tempDirectory ?? tempDir,
      shareFiles: (files, {text}) async {
        sharedFiles = files;
        sharedText = text;
        sharedBytes = await File(files.single.path).readAsBytes();
        return const ShareResult('success', ShareResultStatus.success);
      },
    );
  }

  LocalBackupService serviceWithShareText(LocalBackupShareText shareText) {
    return LocalBackupService(
      documentsDirectoryProvider: () async => tempDir,
      tempDirectoryProvider: () async => tempDir,
      shareText: shareText,
      shareFiles: (files, {text}) async {
        sharedFiles = files;
        sharedText = text;
        sharedBytes = await File(files.single.path).readAsBytes();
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

    final archive = ZipDecoder().decodeBytes(sharedBytes!);
    expect(archive.files.map((file) => file.name), contains('sessions.json'));
    expect(archive.files.map((file) => file.name), contains('families.json'));
    // No plaintext ZIP stays behind after sharing.
    expect(File(sharedFiles.single.path).existsSync(), isFalse);
  });

  test('createBackup writes the ZIP to temporary storage, not documents',
      () async {
    final tempDir_ = await Directory.systemTemp.createTemp('backup_tmp_');
    addTearDown(() async {
      if (await tempDir_.exists()) await tempDir_.delete(recursive: true);
    });
    await File(p.join(tempDir.path, 'sessions.json')).writeAsString('[]');

    await service(tempDirectory: tempDir_).createBackup();

    expect(sharedFiles.single.path, startsWith(tempDir_.path));
    expect(
      File(p.join(tempDir.path, 'attendance_backup.zip')).existsSync(),
      isFalse,
    );
    expect(Directory(tempDir_.path).listSync(), isEmpty);
  });

  test('createBackup removes the ZIP even when sharing throws', () async {
    await File(p.join(tempDir.path, 'sessions.json')).writeAsString('[]');
    final service = LocalBackupService(
      documentsDirectoryProvider: () async => tempDir,
      tempDirectoryProvider: () async => tempDir,
      shareFiles: (files, {text}) async => throw StateError('share failed'),
    );

    await expectLater(service.createBackup(), throwsStateError);

    expect(File(p.join(tempDir.path, 'attendance_backup.zip')).existsSync(),
        isFalse);
  });

  test('createBackup uses injected share text', () async {
    await File(p.join(tempDir.path, 'sessions.json')).writeAsString('[]');

    await serviceWithShareText(
      const LocalBackupShareText(backup: 'Localized backup'),
    ).createBackup();

    expect(sharedText, 'Localized backup');
  });

  test('restoreFromBackup replaces files and removes .restore.bak copies',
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
      File(p.join(tempDir.path, 'sessions.json.restore.bak')).existsSync(),
      isFalse,
    );
    expect(
      File(p.join(tempDir.path, 'families.json.restore.bak')).existsSync(),
      isFalse,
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
