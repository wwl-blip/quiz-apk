import 'dart:io';

import 'package:archive/archive.dart';
import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../infrastructure/database/app_database.dart';

/// 手动备份与恢复：导出 zip（数据库 + 原始导入文件），恢复时按 id 去重合并不覆盖已有数据。
class BackupService {
  final AppDatabase db;

  BackupService(this.db);

  Future<String> createBackupZip() async {
    final database = await db.database;
    final appDir = await getApplicationDocumentsDirectory();
    final dbPath = database.path;
    final archive = Archive();

    archive.addFile(ArchiveFile('quiz_app.db', await File(dbPath).length(),
        await File(dbPath).readAsBytes()));

    final importsDir = Directory(p.join(appDir.path, 'imports'));
    if (await importsDir.exists()) {
      await for (final entity in importsDir.list(recursive: true)) {
        if (entity is File) {
          final rel = p.relative(entity.path, from: appDir.path);
          archive.addFile(ArchiveFile(
              rel, await entity.length(), await entity.readAsBytes()));
        }
      }
    }

    final outDir = await getTemporaryDirectory();
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
    final outPath = p.join(outDir.path, 'quiz_backup_$stamp.zip');
    final bytes = ZipEncoder().encode(archive);
    await File(outPath).writeAsBytes(bytes!);
    return outPath;
  }

  /// 合并恢复：只插入主库中不存在的文档、题目与作答记录。
  Future<int> restoreFromZip(String zipPath) async {
    final bytes = await File(zipPath).readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    final tmpDir = await getTemporaryDirectory();
    final restoreDir = Directory(p.join(tmpDir.path, 'restore_${DateTime.now().microsecondsSinceEpoch}'));
    await restoreDir.create(recursive: true);

    final dbEntry = archive.files.firstWhere(
      (f) => f.name == 'quiz_app.db',
      orElse: () => throw const FormatException('备份包中缺少 quiz_app.db'),
    );
    final backupDbPath = p.join(restoreDir.path, 'quiz_app.db');
    await File(backupDbPath).writeAsBytes(dbEntry.content as List<int>);

    final backupDb = await openDatabase(backupDbPath, readOnly: true);
    final mainDb = await db.database;
    var restoredDocs = 0;
    try {
      await mainDb.transaction((txn) async {
        final docs = await backupDb.query('documents');
        for (final d in docs) {
          final inserted = await txn.insert('documents', d,
              conflictAlgorithm: ConflictAlgorithm.ignore);
          if (inserted > 0) restoredDocs++;
        }
        for (final table in [
          'questions',
          'attempts',
          'mistakes',
          'recite_progress',
          'recite_marks',
        ]) {
          final rows = await backupDb.query(table);
          for (final r in rows) {
            await txn.insert(table, r,
                conflictAlgorithm: ConflictAlgorithm.ignore);
          }
        }
      });

      // 恢复原始导入文件（仅补齐缺失文件）
      final appDir = await getApplicationDocumentsDirectory();
      for (final f in archive.files) {
        if (f.name == 'quiz_app.db' || f.isFile == false) continue;
        if (!f.name.startsWith('imports/')) continue;
        final target = File(p.join(appDir.path, f.name));
        if (!await target.exists()) {
          await target.parent.create(recursive: true);
          await target.writeAsBytes(f.content as List<int>);
        }
      }
    } finally {
      await backupDb.close();
      await restoreDir.delete(recursive: true);
    }
    return restoredDocs;
  }
}
