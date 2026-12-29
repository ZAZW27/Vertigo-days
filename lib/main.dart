import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/ui/screens/app_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: RemahColors.bg,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: RemahColors.surface,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  final db = AppDatabase();
  runApp(RemahApp(db: db));
}

class RemahApp extends StatelessWidget {
  const RemahApp({super.key, required this.db});

  final AppDatabase db;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppLang>(
      valueListenable: AppLanguageController.instance,
      builder: (context, lang, _) {
        return MaterialApp(
          title: 'Vertigo',
          debugShowCheckedModeBanner: false,
          theme: buildRemahTheme(),
          home: AppShell(db: db),
        );
      },
    );
  }
}
