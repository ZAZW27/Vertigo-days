import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remah/core/services/food_input_parser.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/db/starter_foods_seed.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/main.dart';

void main() {
  test('FoodInputParser splits Indonesian & English items and amounts', () {
    final items = FoodInputParser.parse(
      'yogurt 150g, 2 butir telur rebus dan 1 sdm madu',
    );
    expect(items.length, 3);
    expect(items[0].query, 'yogurt');
    expect(items[0].grams, 150);
    expect(items[1].query, 'telur rebus');
    expect(items[1].quantity, 2);
    expect(items[1].unit, 'butir');
    expect(items[2].query, 'madu');
    expect(items[2].quantity, 1);
    expect(items[2].unit, 'sdm');
  });

  test('FTS5 autocomplete, vague variants, and snapshot-safe diary logging',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await seedStarterFoodsIfEmpty(db);
    final repo = VertigoRepository(db);

    // Offline FTS5 prefix search
    final matches = await repo.searchFoods('nasi gor');
    expect(matches.length, greaterThanOrEqualTo(3));

    // Vague food detection
    final variants = await repo.findVariantsForVagueQuery('nasi goreng');
    expect(variants.length, greaterThanOrEqualTo(3));

    // Log a food entry, then delete the food from library -> diary snapshot stays intact
    final tempe = (await repo.searchFoods('tempe')).first;
    final entryId = await repo.createFoodEntry(
      entryDate: '2026-12-29',
      rawText: '100g tempe',
      items: [PendingFoodDraft.fromFood(tempe, grams: 100)],
    );

    await repo.deleteFood(tempe.id);
    final entries = await repo.getEntriesForDate('2026-12-29');
    expect(entries.length, 1);
    expect(entries.first.entry.id, entryId);
    expect(entries.first.items.first.name, tempe.name);
    expect(entries.first.totalKcal.round(), 225);

    // Edit grams -> totals scale proportionally
    await repo.updateEntryItemGrams(entries.first.items.first, 200);
    final updated = await repo.getEntriesForDate('2026-12-29');
    expect(updated.first.totalKcal.round(), 450);

    // Delete entry
    await repo.deleteEntry(entryId);
    expect(await repo.getEntriesForDate('2026-12-29'), isEmpty);
  });

  testWidgets('Vertigo shell renders all 5 tabs', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());

    await tester.runAsync(() async {
      await seedStarterFoodsIfEmpty(db);
      await db.getSettings();
    });

    await tester.pumpWidget(RemahApp(db: db, skipOnboardingForTest: true));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Diary'), findsOneWidget);
    expect(find.text('Foods'), findsOneWidget);
    expect(find.text('Weight'), findsOneWidget);
    expect(find.text('Plan'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Calories'), findsOneWidget);

    await tester.runAsync(db.close);
  });
}
