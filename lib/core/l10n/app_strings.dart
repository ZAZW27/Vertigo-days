import 'package:flutter/foundation.dart';

enum AppLang { en, id }

/// Lightweight in-memory + live-reactive language controller (zero bloat).
class AppLanguageController extends ValueNotifier<AppLang> {
  AppLanguageController() : super(AppLang.en);

  static final AppLanguageController instance = AppLanguageController();

  bool get isId => value == AppLang.id;

  void setLang(AppLang lang) {
    if (value != lang) value = lang;
  }

  void toggle() {
    value = isId ? AppLang.en : AppLang.id;
  }
}

/// Centralized English / Indonesian UI strings.
abstract final class S {
  static bool get _id => AppLanguageController.instance.isId;

  // Navigation
  static String get tabDiary => _id ? 'Catatan' : 'Diary';
  static String get tabFoods => _id ? 'Makanan' : 'Foods';
  static String get tabWeight => _id ? 'Berat' : 'Weight';
  static String get tabPlan => _id ? 'Rencana' : 'Plan';
  static String get tabSettings => _id ? 'Pengaturan' : 'Settings';

  // Dates
  static String get today => _id ? 'Hari ini,' : 'Today,';
  static String get todayPrefix => _id ? 'Hari ini' : 'Today';
  static String get planPrefix => _id ? 'Rencana' : 'Plan';
  static String get yesterday => _id ? 'Kemarin,' : 'Yesterday,';
  static String get tomorrow => _id ? 'Besok,' : 'Tomorrow,';
  static String get backToToday => _id ? 'Hari ini' : 'Today';
  static String get noPlanForThisDay =>
      _id ? 'Belum ada rencana untuk hari ini' : 'No plan for this day';
  static String get edit => _id ? 'Ubah' : 'Edit';
  static String get done => _id ? 'Selesai' : 'Done';
  static String get openTodayPlan =>
      _id ? 'Buka rencana hari ini' : "Open today's plan";
  static String allFoodsCount(int count) =>
      _id ? 'Semua makanan ($count)' : 'All foods ($count)';

  static String weekdayShort(int weekday) {
    if (_id) {
      const days = [
        'Senin',
        'Selasa',
        'Rabu',
        'Kamis',
        'Jumat',
        'Sabtu',
        'Minggu',
      ];
      return days[(weekday - 1).clamp(0, 6)];
    }
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return days[(weekday - 1).clamp(0, 6)];
  }

  static String monthShort(int month) {
    if (_id) {
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
        'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
      ];
      return months[(month - 1).clamp(0, 11)];
    }
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return months[(month - 1).clamp(0, 11)];
  }

  // Diary
  static String get calories => _id ? 'Kalori' : 'Calories';
  static String get goal => _id ? 'Target' : 'Goal';
  static String get food => _id ? 'Makanan' : 'Food';
  static String get exercise => _id ? 'Olahraga' : 'Exercise';
  static String get remaining => _id ? 'Sisa' : 'Remaining';
  static String get carbs => _id ? 'Karbo' : 'Carbs';
  static String get protein => 'Protein';
  static String get fat => _id ? 'Lemak' : 'Fat';
  static String get water => _id ? 'Air' : 'Water';
  static String get glasses => _id ? 'gelas' : 'glasses';
  static String get nothingLoggedYet =>
      _id ? 'Belum ada catatan' : 'Nothing logged yet';
  static String get noLogs => _id ? 'Kosong' : 'No logs';
  static String get diaryEmptyHint => _id
      ? 'Ketik makanan atau olahraga di bawah untuk mulai mencatat.'
      : 'Type what you ate or did below to start logging.';
  static String get recent => _id ? 'Terbaru' : 'Recent';
  static String get chatHint =>
      _id ? 'Makan atau olahraga apa hari ini?' : 'What did you eat or do?';

  // Settings
  static String get language => _id ? 'Bahasa' : 'Language';
  static String get dailyGoals => _id ? 'Target harian' : 'Daily goals';
  static String get goalCalculator =>
      _id ? 'Kalkulator target' : 'Goal calculator';
  static String get bodyAndMeasurements =>
      _id ? 'Tubuh & ukuran' : 'Body & measurements';
  static String get reminders => _id ? 'Pengingat' : 'Reminders';
  static String get saveFoodsTitle =>
      _id ? 'Simpan makanan di HP ini' : 'Save foods on this phone';
  static String get saveFoodsSubtitle => _id
      ? 'Lebih cepat, bisa offline, hemat kuota AI'
      : 'Faster, works offline, uses less AI quota';
}
