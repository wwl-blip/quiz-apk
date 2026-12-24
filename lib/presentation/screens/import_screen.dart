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
      withData: true,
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
    final errors = <String>[];
    try {
      for (final f in res.files) {
        try {
          final report = await service.importFile(
            f.path,
            f.name,
            sourceBytes: f.bytes,
            onProgress: (p) => setState(() => _progress = p),
          );
          summaries.add('${f.name}：${report.toString()}，耗时 ${(report.elapsedMs / 1000).toStringAsFixed(1)}s');
          warnings.addAll(report.warnings);
          if (report.totalQuestions == 0) {
            warnings.add('抽取诊断（${f.name}）：${report.textLines} 行 / ${report.textChars} 字符'
                '${report.sampleLines.isEmpty ? '' : '；首行样本：${report.sampleLines.first}'}');
          }
        } catch (e) {
          errors.add('${f.name}：$e');
        }
      }
      ref.invalidate(documentsProvider);
      setState(() {
        _resultText = summaries.isEmpty ? null : summaries.join('\n');
        _warnings = warnings;
        _error = errors.isEmpty
            ? (summaries.isEmpty ? '未成功导入任何文件，请查看下方错误提示' : null)
            : errors.join('\n');
      });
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
                          '• HTML / .htm（保留 LaTeX 公式，兼容 GBK）\n'
                          '• 纯文本 .txt / Markdown .md（自动识别 UTF-8 / GBK）'),
                      const SizedBox(height: 8),
                      Text('不支持 .doc 旧格式与加密 PDF；文件仅保存在本机，不上传网络。'
                          '若从微信/网盘打开后提示无法读取，请改用系统「文件管理」选择，或先保存到本地再导入。',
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
