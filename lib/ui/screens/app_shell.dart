import 'package:flutter/material.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/theme/remah_theme.dart';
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
  DateTime? _diaryInitialDate;
  bool _diaryOpenTodayPanel = false;
  bool _diaryScrollToPlanCard = false;
  int _diaryJumpNonce = 0;

  void _selectTab(RemahTab tab) {
    if (tab == _activeTab) return;
    setState(() {
      _tabDirection = tab.index > _activeTab.index ? 1 : -1;
      if (tab == RemahTab.diary) {
        _diaryInitialDate = null;
        _diaryOpenTodayPanel = false;
        _diaryScrollToPlanCard = false;
      }
      _activeTab = tab;
    });
  }

  void _jumpToDiaryDate(
    DateTime date, {
    bool openTodayPanel = false,
    bool scrollToPlanCard = false,
  }) {
    setState(() {
      _diaryInitialDate = date;
      _diaryOpenTodayPanel = openTodayPanel;
      _diaryScrollToPlanCard = scrollToPlanCard;
      _diaryJumpNonce++;
      _tabDirection = -1;
      _activeTab = RemahTab.diary;
    });
  }

  Widget _buildActiveScreen() {
    return switch (_activeTab) {
      RemahTab.diary => DiaryScreen(
          key: ValueKey(
            'diary-${_diaryInitialDate?.toIso8601String() ?? "default"}-$_diaryJumpNonce',
          ),
          db: widget.db,
          initialDate: _diaryInitialDate,
          openTodayPanelOnInit: _diaryOpenTodayPanel,
          scrollToPlanCardOnInit: _diaryScrollToPlanCard,
        ),
      RemahTab.foods => FoodsScreen(db: widget.db),
      RemahTab.weight => WeightScreen(db: widget.db),
      RemahTab.plan => PlanScreen(
          db: widget.db,
          onJumpToDiaryDate: _jumpToDiaryDate,
        ),
      RemahTab.settings => SettingsScreen(db: widget.db),
    };
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppThemeController.instance,
      builder: (context, isDark, _) {
        return ValueListenableBuilder<AppLang>(
          valueListenable: AppLanguageController.instance,
          builder: (context, lang, _) {
            return Scaffold(
              backgroundColor: RemahColors.bg,
              body: SafeArea(
                bottom: false,
                child: RemahFadeSlideSwitcher(
                  direction: _tabDirection,
                  child: KeyedSubtree(
                    key: ValueKey(_activeTab),
                    child: _buildActiveScreen(),
                  ),
                ),
              ),
              bottomNavigationBar: RemahBottomBar(
                activeTab: _activeTab,
                onSelect: _selectTab,
              ),
            );
          },
        );
      },
    );
  }
}
