import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import 'screens/backup_screen.dart';
import 'screens/import_screen.dart';
import 'screens/library_screen.dart';
import 'screens/mistakes_screen.dart';
import 'screens/quiz_setup_screen.dart';
import 'screens/recite_screen.dart';
import 'screens/review_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tab = 0;

  void openReview(String docId) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ReviewScreen(documentId: docId, onBack: () => Navigator.pop(context)),
      ),
    );
  }

  void openImport() {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => const ImportScreen()),
    );
  }

  void openBackup() {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => const BackupScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      LibraryScreen(
        onOpenReview: openReview,
        onOpenImport: openImport,
        onOpenBackup: openBackup,
      ),
      const QuizSetupScreen(),
      const ReciteScreen(),
      const MistakesScreen(),
    ];

    return Scaffold(
      body: IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.library_books_outlined), label: '题库'),
          NavigationDestination(icon: Icon(Icons.edit_note_outlined), label: '刷题'),
          NavigationDestination(icon: Icon(Icons.menu_book_outlined), label: '背诵'),
          NavigationDestination(icon: Icon(Icons.error_outline), label: '错题'),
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
