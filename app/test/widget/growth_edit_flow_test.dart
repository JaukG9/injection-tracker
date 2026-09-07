import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:injection_tracker/app/providers.dart';
import 'package:injection_tracker/app/theme/app_theme.dart';
import 'package:injection_tracker/data/local/database/app_database.dart';
import 'package:injection_tracker/domain/models/enums.dart';
import 'package:injection_tracker/features/growth/presentation/growth_entry_form.dart';

/// The edit sheet, driven end to end against a real database.
///
/// The unit system is overridden with a plain value rather than left to come
/// from the profile stream: drift's streams do not advance under the widget
/// tester's fake clock, so a widget test that waits on one never settles.
void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() => db.close());

  Widget harness(GrowthEntryRow entry, {required void Function(bool) onDone}) {
    return ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        activeUnitSystemProvider.overrideWithValue(UnitSystem.imperial),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async =>
                    onDone(await editGrowthEntry(context, ref, entry)),
                child: const Text('edit'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  GrowthEntryRow entryRow({
    double? heightCm = 130,
    double? weightKg = 28,
    String? notes = 'clinic',
  }) {
    return GrowthEntryRow(
      id: 'g1',
      profileId: 'p1',
      measuredAt: DateTime(2026, 6, 1),
      heightCm: heightCm,
      weightKg: weightKg,
      notes: notes,
      source: 'manual',
      tags: '[]',
    );
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.tap(find.text('edit'));
    await tester.pumpAndSettle();
  }

  testWidgets('opens prefilled with the existing measurement', (tester) async {
    await tester.pumpWidget(harness(entryRow(), onDone: (_) {}));
    await open(tester);

    expect(find.text('Edit measurement'), findsOneWidget);
    // Imperial is the default unit system, so 130 cm shows as 51.2 in.
    expect(find.widgetWithText(TextField, '51.2'), findsOneWidget);
    expect(find.widgetWithText(TextField, '61.7'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'clinic'), findsOneWidget);
    expect(find.textContaining('Jun 1, 2026'), findsOneWidget);
  });

  testWidgets('saving writes the corrected values back to the same row',
      (tester) async {
    // The row has to exist for the update to land on something.
    await db.into(db.profiles).insert(
          ProfilesCompanion.insert(
            id: 'p1',
            name: 'Test',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        );
    await db.into(db.growthEntries).insert(entryRow().toCompanion(false));

    bool? saved;
    await tester.pumpWidget(harness(entryRow(), onDone: (v) => saved = v));
    await open(tester);

    await tester.enterText(find.widgetWithText(TextField, '51.2'), '52.0');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(saved, isTrue);
    final row = await (db.select(db.growthEntries)
          ..where((t) => t.id.equals('g1')))
        .getSingle();
    expect(row.heightCm, closeTo(52.0 * 2.54, 1e-6));
    // The weight and notes came along unchanged.
    expect(row.weightKg, closeTo(28, 0.01));
    expect(row.notes, 'clinic');
  });

  testWidgets('cancelling changes nothing', (tester) async {
    await db.into(db.profiles).insert(
          ProfilesCompanion.insert(
            id: 'p1',
            name: 'Test',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        );
    await db.into(db.growthEntries).insert(entryRow().toCompanion(false));

    bool? saved;
    await tester.pumpWidget(harness(entryRow(), onDone: (v) => saved = v));
    await open(tester);

    await tester.enterText(find.widgetWithText(TextField, '51.2'), '99');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(saved, isFalse);
    final row = await (db.select(db.growthEntries)
          ..where((t) => t.id.equals('g1')))
        .getSingle();
    expect(row.heightCm, 130);
  });

  testWidgets('an entry cleared of both values will not save', (tester) async {
    await tester.pumpWidget(harness(entryRow(), onDone: (_) {}));
    await open(tester);

    await tester.enterText(find.widgetWithText(TextField, '51.2'), '');
    await tester.enterText(find.widgetWithText(TextField, '61.7'), '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(find.text('Enter a height, a weight, or both.'), findsOneWidget);
    expect(find.text('Edit measurement'), findsOneWidget);
  });

  testWidgets('an out-of-range value is flagged under its own field',
      (tester) async {
    await tester.pumpWidget(harness(entryRow(), onDone: (_) {}));
    await open(tester);

    await tester.enterText(find.widgetWithText(TextField, '51.2'), '5000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(find.textContaining('out of range'), findsOneWidget);
    expect(find.text('Edit measurement'), findsOneWidget);
  });

  testWidgets('an entry with only a weight opens with the height blank',
      (tester) async {
    await tester.pumpWidget(
      harness(entryRow(heightCm: null, notes: null), onDone: (_) {}),
    );
    await open(tester);

    expect(find.widgetWithText(TextField, '61.7'), findsOneWidget);
    // Nothing stale left in the height field.
    expect(find.widgetWithText(TextField, '51.2'), findsNothing);
  });
}
