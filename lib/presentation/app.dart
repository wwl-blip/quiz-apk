import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import 'screens/backup_screen.dart';
import 'screens/import_screen.dart';
import 'screens/library_screen.dart';
import 'screens/review_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tab = 0;
  String? _reviewDocId;

  void openReview(String docId) {
    setState(() {
      _reviewDocId = docId;
      _tab = 3;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      LibraryScreen(onOpenReview: openReview),
      const ImportScreen(),
      const BackupScreen(),
      if (_reviewDocId != null)
        ReviewScreen(documentId: _reviewDocId!, onBack: () => setState(() => _tab = 0)),
    ];
    final safeTab = _tab < pages.length ? _tab : 0;

    return Scaffold(
      body: IndexedStack(index: safeTab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: safeTab >= 3 ? 0 : safeTab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.library_books_outlined), label: '题库'),
          NavigationDestination(icon: Icon(Icons.file_upload_outlined), label: '导入'),
          NavigationDestination(icon: Icon(Icons.backup_outlined), label: '备份'),
        ],
      ),
    );
  }
}

/// 供各页面复用的状态标签。
class StatusChip extends StatelessWidget {
  final String label;
  final Color color;

  const StatusChip(this.label, this.color, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(label, style: TextStyle(fontSize: 11, color: color)),
      );
}

Color statusColor(bool needsAttention) =>
    needsAttention ? AppTheme.primary : Colors.green.shade700;
