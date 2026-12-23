import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/import_service.dart';
import '../providers.dart';

class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key});

  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  ImportProgress? _progress;
  String? _resultText;
  List<String> _warnings = [];
  String? _error;
  bool _busy = false;

  Future<void> _pickAndImport() async {
    final res = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: supportedExtensions,
    );
    if (res == null || res.files.isEmpty) return;

    setState(() {
      _busy = true;
      _error = null;
      _resultText = null;
      _warnings = [];
    });

    final service = await ref.read(importServiceProvider.future);
    final summaries = <String>[];
    final warnings = <String>[];
    try {
      for (final f in res.files) {
        if (f.path == null) continue;
        final report = await service.importFile(
          f.path!,
          f.name,
          onProgress: (p) => setState(() => _progress = p),
        );
        summaries.add('${f.name}：${report.toString()}，耗时 ${(report.elapsedMs / 1000).toStringAsFixed(1)}s');
        warnings.addAll(report.warnings);
      }
      ref.invalidate(documentsProvider);
      setState(() {
        _resultText = summaries.join('\n');
        _warnings = warnings;
      });
    } catch (e) {
      setState(() => _error = '导入失败：$e');
    } finally {
      setState(() {
        _busy = false;
        _progress = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('导入题库')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('支持格式', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      const Text('• 文本型 PDF 与扫描件 PDF（端侧 OCR）\n'
                          '• Word .docx（含 OMML 数学公式）\n'
                          '• HTML / .htm（保留 LaTeX 公式）'),
                      const SizedBox(height: 8),
                      Text('不支持 .doc 旧格式与加密 PDF；文件仅保存在本机，不上传网络。',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _busy ? null : _pickAndImport,
                icon: const Icon(Icons.file_open_outlined),
                label: Text(_busy ? '正在导入…' : '选择本地题库文档'),
              ),
              if (_busy && _progress != null) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(value: _progress!.percent),
                const SizedBox(height: 8),
                Text('${_progress!.fileName} · ${_progress!.stage}',
                    style: const TextStyle(fontSize: 12)),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
              if (_resultText != null) ...[
                const SizedBox(height: 20),
                const Text('导入结果', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_resultText!),
                  ),
                ),
                if (_warnings.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text('提示', style: TextStyle(fontWeight: FontWeight.bold)),
                  ..._warnings.map((w) => Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('• $w', style: const TextStyle(fontSize: 12, color: Colors.orange)),
                      )),
                ],
                const SizedBox(height: 12),
                const Text('请到「题库」打开文档，优先校对黄色标记的题目。',
                    style: TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
