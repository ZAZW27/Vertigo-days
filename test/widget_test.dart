import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/main.dart';

void main() {
  testWidgets('Remah Phase 1 shell renders all 5 tabs', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(RemahApp(db: db));
    await tester.pump();

    expect(find.text('Diary'), findsOneWidget);
    expect(find.text('Foods'), findsOneWidget);
    expect(find.text('Weight'), findsOneWidget);
    expect(find.text('Plan'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Calories'), findsOneWidget);
  });
}
