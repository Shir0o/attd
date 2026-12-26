import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../core/logging/app_logger.dart';
import '../models/family.dart';
import '../models/member.dart';

final _log = AppLogger('AttendanceRepository');

abstract class AttendanceRepository {
  Future<List<Family>> fetchFamilies();

  Future<void> saveFamilies(List<Family> families);

  Future<Family> addMember(String familyId, Member member);

  Future<Family> addFamily(String displayName, {bool isAutoSingleton = false});

  Stream<List<Family>> streamFamilies();

  Future<void> refresh();

  /// Permanently removes items that were marked as deleted before [threshold].
  Future<void> pruneSoftDeleted(DateTime threshold);

  /// Fetches all families including soft-deleted ones (tombstones).
  Future<List<Family>> fetchAllFamilies() => fetchFamilies();
}

class LocalJsonAttendanceRepository extends AttendanceRepository {
  LocalJsonAttendanceRepository({this.storagePath});

  final String? storagePath;
  List<Family>? _allFamilies;
  final _controller = StreamController<List<Family>>.broadcast();

  @override
  Future<void> refresh() async {
    _allFamilies = null;
    await fetchFamilies();
  }

  Future<File> get _file async {
    if (storagePath != null) return File(storagePath!);
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/families.json');
  }

  Future<List<Family>> _loadRawFamilies() async {
    if (_allFamilies != null) return List<Family>.from(_allFamilies!);
    
    final file = await _file;
    if (!await file.exists()) {
      final backupFile = File('${file.path}.bak');
      if (await backupFile.exists()) {
        _log.warning('Main families file missing, attempting recovery from backup');
        try {
          final backupContent = await backupFile.readAsString();
          if (backupContent.trim().isNotEmpty) {
            final decoded = jsonDecode(backupContent);
            if (decoded is List) {
              final families = decoded
                  .map((entry) => Family.fromJson(entry as Map<String, dynamic>))
                  .toList();
              _allFamilies = families;
              await backupFile.copy(file.path);
              return List<Family>.from(families);
            }
          }
        } catch (backupError, backupSt) {
          _log.error('Failed to recover families from backup file', backupError, backupSt);
        }
      }
      return [];
    }

    try {
      final content = await file.readAsString();
      if (content.trim().isEmpty) return [];

      final decoded = jsonDecode(content);
      if (decoded is! List) return [];

      final families = decoded
          .map((entry) => Family.fromJson(entry as Map<String, dynamic>))
          .toList();
      _allFamilies = families;
      return List<Family>.from(families);
    } catch (e, st) {
      _log.error('Error loading raw families, attempting recovery from backup', e, st);
      final backupFile = File('${file.path}.bak');
      if (await backupFile.exists()) {
        try {
          final backupContent = await backupFile.readAsString();
          if (backupContent.trim().isNotEmpty) {
            final decoded = jsonDecode(backupContent);
            if (decoded is List) {
              final families = decoded
                  .map((entry) => Family.fromJson(entry as Map<String, dynamic>))
                  .toList();
              _allFamilies = families;
              await backupFile.copy(file.path);
              _log.info('Successfully recovered families from backup');
              return List<Family>.from(families);
            }
          }
        } catch (backupError, backupSt) {
          _log.error('Failed to recover families from backup file', backupError, backupSt);
        }
      }
      return [];
    }
  }

  @override
  Future<void> pruneSoftDeleted(DateTime threshold) async {
    final allFamilies = await _loadRawFamilies();
    bool changed = false;

    final prunedFamilies = <Family>[];
    for (final family in allFamilies) {
      if (family.deletedAt != null && family.deletedAt!.isBefore(threshold)) {
        changed = true;
        continue;
      }

      final members = family.members;
      List<Member>? prunedMembers;
      for (var i = 0; i < members.length; i++) {
        final member = members[i];
        final deletedAt = member.deletedAt;
        if (deletedAt != null && deletedAt.isBefore(threshold)) {
          prunedMembers ??= members.sublist(0, i);
          changed = true;
        } else if (prunedMembers != null) {
          prunedMembers.add(member);
        }
      }

      if (prunedMembers != null) {
        prunedFamilies.add(family.copyWith(members: prunedMembers));
      } else {
        prunedFamilies.add(family);
      }
    }

    if (changed) {
      final saved = await _persistFamilies(prunedFamilies);
      if (saved) {
        await _deleteBackupFile();
      }
    } else {
      // The main file may already be clean while a rotated backup still holds
      // expired tombstones from an earlier save.
      await _deleteBackupFile();
    }
  }

  /// Deletes the rotated backup so it cannot keep expired tombstones.
  Future<void> _deleteBackupFile() async {
    try {
      final backupFile = File('${(await _file).path}.bak');
      if (await backupFile.exists()) {
        await backupFile.delete();
      }
    } catch (e, st) {
      _log.warning('Could not remove families backup file', e, st);
    }
  }

  @override
  Future<List<Family>> fetchFamilies() async {
    final all = await _loadRawFamilies();
    final visible = all
        .where((f) => f.deletedAt == null)
        .map((f) => f.copyWith(
          members: f.members.where((m) => m.deletedAt == null).toList(),
        ))
        .toList();

    return List<Family>.from(visible);
  }

  @override
  Future<List<Family>> fetchAllFamilies() async {
    return _loadRawFamilies();
  }

  @override
  Future<void> saveFamilies(List<Family> families) async {
    await _persistFamilies(families);
  }

  Future<bool> _persistFamilies(List<Family> families) async {
    _allFamilies = families;
    final file = await _file;
    final tempFile = File('${file.path}.tmp');
    final backupFile = File('${file.path}.bak');

    bool saved = false;
    try {
      final payload = families.map((family) => family.toJson()).toList();
      final content = jsonEncode(payload);

      // 1. Write to temp file
      await tempFile.writeAsString(content);

      // 2. Rotate current to backup
      if (await file.exists()) {
        await file.rename(backupFile.path);
      }

      // 3. Move temp to current (Atomic rename)
      await tempFile.rename(file.path);
      saved = true;
    } catch (e, st) {
      _log.error('Error during attendance save', e, st);
      // Restore from backup if possible
      if (await backupFile.exists() && !await file.exists()) {
        await backupFile.copy(file.path);
      }
    }
    
    _controller.add(await fetchFamilies());
    return saved;
  }

  @override
  Future<Family> addMember(String familyId, Member member) async {
    final families = await _loadRawFamilies();
    final now = DateTime.now();
    final memberWithTimestamp = member.copyWith(updatedAt: now);
    final updated = families.map((family) {
      if (family.id != familyId) return family;
      final newMembers = [...family.members, memberWithTimestamp];
      final liveCount = newMembers.where((m) => m.deletedAt == null).length;
      return family.copyWith(
        members: newMembers,
        updatedAt: now,
        // Adding a second live member promotes the family out of singleton.
        isAutoSingleton: family.isAutoSingleton && liveCount <= 1,
      );
    }).toList();
    await saveFamilies(updated);

    // We need to return the family as visible to the UI (without deleted members)
    final savedFamily = updated.firstWhere((family) => family.id == familyId);
    return savedFamily.copyWith(
      members: savedFamily.members.where((m) => m.deletedAt == null).toList(),
    );
  }

  @override
  Future<Family> addFamily(
    String displayName, {
    bool isAutoSingleton = false,
  }) async {
    final now = DateTime.now();
    final family = Family(
      id: const Uuid().v4(),
      displayName: displayName,
      members: const [],
      updatedAt: now,
      isAutoSingleton: isAutoSingleton,
    );
    final families = await _loadRawFamilies();
    await saveFamilies([...families, family]);
    return family;
  }

  @override
  Stream<List<Family>> streamFamilies() {
    final controller = StreamController<List<Family>>();

    fetchFamilies().then((families) {
      if (!controller.isClosed) {
        controller.add(families);
      }
    });

    final subscription = _controller.stream.listen((families) {
      if (!controller.isClosed) {
        controller.add(families);
      }
    });

    controller.onCancel = () => subscription.cancel();

    return controller.stream;
  }
}
