import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../providers.dart';

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  String? _message;
  bool _busy = false;

  Future<void> _export() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final service = await ref.read(backupServiceProvider.future);
      final zip = await service.createBackupZip();
      await Share.shareXFiles([XFile(zip)], subject: '刷题背诵题库备份');
      setState(() => _message = '备份已生成并调起系统分享，请保存到网盘或本地');
    } catch (e) {
      setState(() => _message = '导出失败：$e');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    if (res?.files.single.path == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final service = await ref.read(backupServiceProvider.future);
      final count = await service.restoreFromZip(res!.files.single.path!);
      ref.invalidate(documentsProvider);
      setState(() => _message = '恢复完成：新增 $count 份文档（已有数据未被覆盖）');
    } catch (e) {
      setState(() => _message = '恢复失败：$e');
    } finally {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('本地备份')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  '本应用完全离线运行，所有题库与作答记录仅保存在手机本机。'
                  '建议定期导出备份 zip，避免卸载应用或更换手机时数据丢失。',
                ),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _busy ? null : _export,
              icon: const Icon(Icons.ios_share),
              label: const Text('导出备份 zip'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : _restore,
              icon: const Icon(Icons.restore),
              label: const Text('从备份 zip 恢复'),
            ),
            if (_busy) const Padding(
              padding: EdgeInsets.only(top: 16),
              child: LinearProgressIndicator(),
            ),
            if (_message != null) Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(_message!),
            ),
          ],
        ),
      ),
    );
  }
}
