import 'package:flutter/material.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/ui/screens/diary_screen.dart';
import 'package:remah/ui/screens/foods_screen.dart';
import 'package:remah/ui/screens/plan_screen.dart';
import 'package:remah/ui/screens/settings_screen.dart';
import 'package:remah/ui/screens/weight_screen.dart';
import 'package:remah/ui/widgets/remah_bottom_bar.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.db});

  final AppDatabase db;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  RemahTab _activeTab = RemahTab.diary;
  int _tabDirection = 1;

  late final List<Widget> _pages = [
    DiaryScreen(db: widget.db),
    FoodsScreen(db: widget.db),
    WeightScreen(db: widget.db),
    const PlanScreen(),
    SettingsScreen(db: widget.db),
  ];

  void _selectTab(RemahTab tab) {
    if (tab == _activeTab) return;
    setState(() {
      _tabDirection = tab.index > _activeTab.index ? 1 : -1;
      _activeTab = tab;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RemahFadeSlideSwitcher(
          direction: _tabDirection,
          child: KeyedSubtree(
            key: ValueKey(_activeTab),
            child: _pages[_activeTab.index],
          ),
        ),
      ),
      bottomNavigationBar: RemahBottomBar(
        activeTab: _activeTab,
        onSelect: _selectTab,
      ),
    );
  }
}
