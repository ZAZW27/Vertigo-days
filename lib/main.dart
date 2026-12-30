import 'package:flutter/material.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/db/starter_foods_seed.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/screens/app_shell.dart';
import 'package:remah/ui/screens/first_launch_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppThemeController.instance.load();
  final db = AppDatabase();
  runApp(RemahApp(db: db));
}

class RemahApp extends StatefulWidget {
  const RemahApp({
    super.key,
    required this.db,
    this.skipOnboardingForTest = false,
  });

  final AppDatabase db;
  final bool skipOnboardingForTest;

  @override
  State<RemahApp> createState() => _RemahAppState();
}

class _RemahAppState extends State<RemahApp> {
  bool _ready = false;
  bool _showOnboarding = false;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    var showOnboarding = false;
    try {
      await seedStarterFoodsIfEmpty(widget.db);
      final settings = await widget.db.getSettings();
      showOnboarding =
          !widget.skipOnboardingForTest && !settings.onboardingCompleted;
    } catch (_) {
      // Never trap the user on an infinite loading spinner if bootstrap fails.
    }
    if (!mounted) return;
    setState(() {
      _showOnboarding = showOnboarding;
      _ready = true;
    });
    // Run non-blocking price backfill after first frame so startup stays fast.
    Future.microtask(() async {
      try {
        await VertigoRepository(widget.db).backfillAllFoodPrices();
      } catch (_) {}
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppThemeController.instance,
      builder: (context, isDark, _) {
        return ValueListenableBuilder<AppLang>(
          valueListenable: AppLanguageController.instance,
          builder: (context, lang, _) {
            return MaterialApp(
              title: 'Vertigo',
              debugShowCheckedModeBanner: false,
              theme: buildRemahTheme(dark: isDark),
              home: !_ready
                  ? const Scaffold(
                      body: Center(
                        child: CircularProgressIndicator(
                          color: RemahColors.accent,
                        ),
                      ),
                    )
                  : _showOnboarding
                      ? FirstLaunchScreen(
                          db: widget.db,
                          isInitialFlow: true,
                          onCompleted: () =>
                              setState(() => _showOnboarding = false),
                        )
                      : AppShell(db: widget.db),
            );
          },
        );
      },
    );
  }
}
