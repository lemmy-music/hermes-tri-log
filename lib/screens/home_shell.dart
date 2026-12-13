import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_repository.dart';
import 'activity_sheet.dart';
import 'data_screen.dart';
import 'history_screen.dart';
import 'journal_screen.dart';
import 'journal_sheet.dart';
import 'settings_screen.dart';
import 'today_screen.dart';

/// Rahmen mit NavigationBar: Heute · Tagebuch · Verlauf · Daten.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final repository = context.watch<AppRepository>();
    final warning = repository.storageWarning;
    final errorColor = Theme.of(context).colorScheme.error;
    final hasForgotten = repository.forgottenSessionCount > 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tri-Log'),
        actions: <Widget>[
          IconButton(
            key: const Key('settingsButton'),
            tooltip: 'Einstellungen',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (warning != null)
            MaterialBanner(
              leading: const Icon(Icons.warning_amber_rounded),
              content: Text(warning),
              actions: <Widget>[
                TextButton(
                  onPressed: repository.dismissStorageWarning,
                  child: const Text('OK'),
                ),
              ],
            ),
          Expanded(
            child: IndexedStack(
              index: _index,
              children: const <Widget>[
                TodayScreen(),
                JournalScreen(),
                HistoryScreen(),
                DataScreen(),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: _fabFor(context, repository),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (index) => setState(() => _index = index),
        destinations: <NavigationDestination>[
          const NavigationDestination(
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today),
            label: 'Heute',
          ),
          const NavigationDestination(
            icon: Icon(Icons.book_outlined),
            selectedIcon: Icon(Icons.book),
            label: 'Tagebuch',
          ),
          NavigationDestination(
            icon: Badge(
              key: const Key('historyNavBadge'),
              isLabelVisible: hasForgotten,
              smallSize: 8,
              backgroundColor: errorColor,
              child: const Icon(Icons.insights_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: hasForgotten,
              smallSize: 8,
              backgroundColor: errorColor,
              child: const Icon(Icons.insights),
            ),
            label: 'Verlauf',
          ),
          const NavigationDestination(
            icon: Icon(Icons.storage_outlined),
            selectedIcon: Icon(Icons.storage),
            label: 'Daten',
          ),
        ],
      ),
    );
  }

  /// Heute → „+“ (ungeplante Einheit), Tagebuch → Stift (neuer Eintrag),
  /// Verlauf und Daten ohne FAB.
  Widget? _fabFor(BuildContext context, AppRepository repository) {
    return switch (_index) {
      0 => FloatingActionButton(
        key: const Key('unplannedFab'),
        tooltip: 'Ungeplante Einheit erfassen',
        onPressed: () => showActivityEntrySheet(context, day: repository.now),
        child: const Icon(Icons.add),
      ),
      1 => FloatingActionButton(
        key: const Key('journalFab'),
        tooltip: 'Tagebucheintrag',
        onPressed: () => showJournalEntrySheet(context),
        child: const Icon(Icons.edit_note),
      ),
      _ => null,
    };
  }
}
