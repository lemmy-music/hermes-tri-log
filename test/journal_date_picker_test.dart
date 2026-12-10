import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tri_log/main.dart';
import 'package:tri_log/models/models.dart';
import 'package:tri_log/state/app_repository.dart';
import 'package:tri_log/utils/formats.dart';

/// Tageswechsel über den Datums-Picker im Kopf des Tagebuch-Sheets.
void main() {
  final today = DateTime(2026, 11, 23, 9, 45);

  Future<AppRepository> pumpApp(
    WidgetTester tester, {
    List<JournalEntry> journal = const <JournalEntry>[],
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final repository = AppRepository(
      clock: () => today,
      saveDebounce: const Duration(milliseconds: 1),
    );
    await repository.load();
    for (final entry in journal) {
      repository.saveJournalEntry(entry);
    }
    await repository.flush();

    await tester.pumpWidget(TriLogApp(repository: repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();
    return repository;
  }

  Future<void> setFeeling(WidgetTester tester, int value) async {
    final slider = tester.widget<Slider>(
      find.byKey(const Key('journalFeelingSlider')),
    );
    slider.onChanged!(value.toDouble());
    await tester.pumpAndSettle();
  }

  /// Öffnet den Picker im Kopf und übernimmt den angegebenen Kalendertag.
  Future<void> pickDay(WidgetTester tester, String day) async {
    await tester.tap(find.byKey(const Key('journalDateField')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.text(day),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
  }

  DateTime local(String iso) => DateTime.parse(iso).toLocal();

  testWidgets('Neuer Eintrag für vergangenen Tag landet an diesem Tag', (
    tester,
  ) async {
    final repository = await pumpApp(tester);
    await tester.tap(find.byKey(const Key('journalFab')));
    await tester.pumpAndSettle();

    await pickDay(tester, '20');
    expect(find.text('Neuer Eintrag für Fr, 20.11.2026'), findsOneWidget);
    // Vergangener Tag → „Tagebucheintrag“ statt „Tagesnotiz“.
    expect(find.text('Tagebucheintrag'), findsOneWidget);

    await setFeeling(tester, 70);
    await tester.enterText(
      find.byKey(const Key('journalTextField')),
      'Rückblick auf Freitag.',
    );
    await tester.tap(find.byKey(const Key('journalSaveButton')));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Gespeichert · Gesamtbefinden 70 % · Fr, 20.11.2026'),
      findsOneWidget,
    );

    final past = repository.journalEntriesForDate(DateTime(2026, 11, 20));
    expect(past, hasLength(1));
    expect(past.single.text, 'Rückblick auf Freitag.');
    expect(past.single.overallFeeling, 70);
    final stamp = local(past.single.timestamp);
    expect(<int>[stamp.year, stamp.month, stamp.day], <int>[2026, 11, 20]);
    expect(<int>[stamp.hour, stamp.minute], <int>[9, 45]);
    expect(repository.latestJournalEntryForDate(today), isNull);
  });

  testWidgets('Zieltag mit vorhandenem Eintrag wird geladen, kein Duplikat', (
    tester,
  ) async {
    final repository = await pumpApp(
      tester,
      journal: <JournalEntry>[
        JournalEntry(
          id: 'j-alt',
          timestamp: isoWithOffset(DateTime(2026, 11, 21, 18, 10)),
          overallFeeling: 55,
          text: 'Alter Eintrag',
        ),
      ],
    );
    await tester.tap(find.byKey(const Key('journalFab')));
    await tester.pumpAndSettle();

    await pickDay(tester, '21');
    expect(find.text('Eintrag vom Sa, 21.11.2026 geladen'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('journalTextField')))
          .controller!
          .text,
      'Alter Eintrag',
    );
    expect(find.text('55 %'), findsWidgets);

    await tester.tap(find.byKey(const Key('journalSaveButton')));
    await tester.pumpAndSettle();

    final entries = repository.journalEntriesForDate(DateTime(2026, 11, 21));
    expect(entries, hasLength(1));
    expect(entries.single.id, 'j-alt');
    expect(
      entries.single.timestamp,
      isoWithOffset(DateTime(2026, 11, 21, 18, 10)),
    );
    expect(repository.latestJournalEntryForDate(today), isNull);
  });

  testWidgets('Rückdatierter Entwurf lässt sich abschließen', (tester) async {
    final repository = await pumpApp(tester);
    await tester.tap(find.byKey(const Key('journalFab')));
    await tester.pumpAndSettle();

    await pickDay(tester, '20');
    expect(find.byKey(const Key('journalFinalizeButton')), findsOneWidget);

    await setFeeling(tester, 60);
    await tester.enterText(
      find.byKey(const Key('journalTextField')),
      'Nachtrag',
    );
    await tester.tap(find.byKey(const Key('journalFinalizeButton')));
    await tester.pumpAndSettle();

    final entries = repository.journalEntriesForDate(DateTime(2026, 11, 20));
    expect(entries, hasLength(1));
    expect(entries.single.finalizedAt, isNotNull);
    expect(entries.single.finalizedAutomatically, isFalse);
    expect(local(entries.single.timestamp).day, 20);
    expect(find.byKey(const Key('journalReopenButton')), findsOneWidget);
  });

  testWidgets('Bestehender, abgeschlossener Eintrag wandert mit Uhrzeit', (
    tester,
  ) async {
    final repository = await pumpApp(
      tester,
      journal: <JournalEntry>[
        JournalEntry(
          id: 'j-move',
          timestamp: isoWithOffset(DateTime(2026, 11, 21, 18, 10)),
          finalizedAt: isoWithOffset(DateTime(2026, 11, 21, 21, 0)),
          overallFeeling: 65,
          text: 'Bleibt abgeschlossen',
        ),
      ],
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('journal-entry-j-move')),
    );
    await tester.pumpAndSettle();

    await pickDay(tester, '20');
    await tester.tap(find.byKey(const Key('journalSaveButton')));
    await tester.pumpAndSettle();

    final moved = repository.journalEntryById('j-move')!;
    final stamp = local(moved.timestamp);
    expect(<int>[stamp.year, stamp.month, stamp.day], <int>[2026, 11, 20]);
    expect(<int>[stamp.hour, stamp.minute], <int>[18, 10]);
    expect(moved.finalizedAt, isoWithOffset(DateTime(2026, 11, 21, 21, 0)));
    expect(repository.state.journal, hasLength(1));
    expect(
      repository.journalEntriesForDate(DateTime(2026, 11, 20)),
      hasLength(1),
    );
  });

  testWidgets('Tageswechsel mit ungespeichertem Text fragt nach', (
    tester,
  ) async {
    final repository = await pumpApp(tester);
    await tester.tap(find.byKey(const Key('journalFab')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('journalTextField')),
      'Noch nicht gespeichert',
    );
    await pickDay(tester, '20');
    expect(find.text('Tag wechseln?'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Abbrechen'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('journalDateField')),
        matching: find.textContaining('23.11.2026'),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('journalTextField')))
          .controller!
          .text,
      'Noch nicht gespeichert',
    );

    await pickDay(tester, '20');
    await tester.tap(find.widgetWithText(FilledButton, 'Wechseln'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const Key('journalDateField')),
        matching: find.textContaining('20.11.2026'),
      ),
      findsOneWidget,
    );
    expect(find.text('Neuer Eintrag für Fr, 20.11.2026'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('journalTextField')))
          .controller!
          .text,
      isEmpty,
    );
    expect(repository.state.journal, isEmpty);
  });
}
