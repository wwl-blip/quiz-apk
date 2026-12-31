import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/import_service.dart';
import '../../core/theme.dart';
import '../app.dart';
import '../providers.dart';

class LibraryScreen extends ConsumerWidget {
  final void Function(String docId) onOpenReview;
  final VoidCallback onOpenImport;
  final VoidCallback onOpenBackup;

  const LibraryScreen({
    super.key,
    required this.onOpenReview,
    required this.onOpenImport,
    required this.onOpenBackup,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final docsAsync = ref.watch(documentsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的题库'),
        actions: [
          IconButton(
            icon: const Icon(Icons.file_upload_outlined),
            tooltip: '导入题库',
            onPressed: onOpenImport,
          ),
          IconButton(
            icon: const Icon(Icons.backup_outlined),
            tooltip: '备份与恢复',
            onPressed: onOpenBackup,
          ),
        ],
      ),
      body: docsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (docs) {
          if (docs.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.menu_book_outlined, size: 64, color: Colors.grey),
                    SizedBox(height: 16),
                    Text('还没有题库', style: TextStyle(fontSize: 18)),
                    SizedBox(height: 8),
                    Text('切换到「导入」页，选择本地 PDF / Word / HTML 题库文档',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey)),
                  ],
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(documentsProvider),
            child: ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: docs.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final d = docs[i];
                final needsReview = d.needsReviewCount > 0 || d.status.name == 'failed';
                return Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    title: Text(d.fileName, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(d.format.label,
                              style: const TextStyle(fontSize: 12, color: Colors.grey)),
                          Text('${d.questionCount} 题',
                              style: const TextStyle(fontSize: 12)),
                          if (d.needsReviewCount > 0)
                            StatusChip('${d.needsReviewCount} 题待校对', AppTheme.primary),
                          if (d.status.name == 'failed')
                            const StatusChip('解析失败', Colors.red),
                          if (d.status.name == 'parsing')
                            const StatusChip('解析中', Colors.orange),
                        ],
                      ),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, size: 20),
                      onPressed: () => _confirmDelete(context, ref, d.id, d.fileName),
                    ),
                    onTap: () => onOpenReview(d.id),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    String docId,
    String name,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除题库'),
        content: Text('确定删除「$name」及其全部题目和原始文件？此操作不可撤销。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true), child: const Text('删除')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(docRepoProvider.future).then((r) => r.delete(docId));
    await ImportService.deleteDocument(docId);
    ref.invalidate(documentsProvider);
  }
}
