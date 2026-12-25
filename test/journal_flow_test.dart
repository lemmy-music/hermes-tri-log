import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tri_log/main.dart';
import 'package:tri_log/models/models.dart';
import 'package:tri_log/services/storage.dart';
import 'package:tri_log/state/app_repository.dart';
import 'package:tri_log/utils/formats.dart';

/// Widget-Flows des Tagebuchs: FAB → Sheet, Speichern, Bearbeiten, Zurücksetzen.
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
    return repository;
  }

  Future<void> openJournalTab(WidgetTester tester) async {
    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();
  }

  /// Simuliert das Verschieben des Sliders (deterministisch, ohne Pixeljagd).
  Future<void> setFeeling(WidgetTester tester, int value) async {
    final slider = tester.widget<Slider>(
      find.byKey(const Key('journalFeelingSlider')),
    );
    slider.onChanged!(value.toDouble());
    await tester.pumpAndSettle();
  }

  testWidgets('Tagebuch-FAB öffnet das Sheet, Speichern zeigt „60 %“ + Text', (
    tester,
  ) async {
    final repository = await pumpApp(tester);
    await openJournalTab(tester);

    expect(find.byType(FloatingActionButton), findsOneWidget);
    await tester.tap(find.byKey(const Key('journalFab')));
    await tester.pumpAndSettle();

    // Neuer Eintrag am heutigen Tag → „Tagesnotiz“ (Karte + Sheet-Kopf).
    expect(find.text('Tagesnotiz'), findsWidgets);
    // Neuer Eintrag: Befinden ist NICHT gesetzt.
    expect(find.text('nicht angegeben'), findsOneWidget);

    await setFeeling(tester, 60);
    expect(find.text('60 %'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('journalTextField')),
      'Guter Tag, Beine frisch.',
    );
    await tester.tap(find.byKey(const Key('journalSaveButton')));
    await tester.pumpAndSettle();

    // Rückmeldung IM Sheet, Sheet bleibt offen.
    expect(find.byKey(const Key('journalFeedback')), findsOneWidget);
    expect(find.textContaining('Gespeichert'), findsOneWidget);
    expect(find.text('Tagesnotiz'), findsWidgets);
    expect(repository.state.journal, hasLength(1));
    expect(repository.state.journal.single.overallFeeling, 60);
    expect(repository.state.journal.single.text, 'Guter Tag, Beine frisch.');
    // Neuer Eintrag bekommt den aktuellen Zeitpunkt (lokaler Offset).
    expect(
      DateTime.parse(
        repository.state.journal.single.timestamp,
      ).isAtSameMomentAs(today),
      isTrue,
    );

    await tester.tap(find.byKey(const Key('journalDoneButton')));
    await tester.pumpAndSettle();

    // Der heutige Eintrag steht in der Tagesnotiz-Karte – nicht zusätzlich in
    // der chronologischen Liste (also kein Tageskopf mit Datum).
    expect(find.byKey(const Key('dailyNoteCard')), findsOneWidget);
    expect(find.byKey(const Key('dailyNoteDraftBadge')), findsOneWidget);
    expect(find.text('60 %'), findsOneWidget);
    expect(find.text('Guter Tag, Beine frisch.'), findsOneWidget);
    expect(find.textContaining('zuletzt geändert 09:45'), findsOneWidget);
    expect(find.text('Mo, 23.11.2026'), findsNothing);
  });

  testWidgets('Eintrag bearbeiten ändert den Wert, Zeitstempel bleibt', (
    tester,
  ) async {
    final repository = await pumpApp(
      tester,
      journal: <JournalEntry>[
        const JournalEntry(
          id: 'j1',
          timestamp: '2026-11-22T20:10:00+01:00',
          overallFeeling: 60,
          text: 'Erste Fassung',
        ),
      ],
    );
    await openJournalTab(tester);

    expect(find.text('60 %'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('journal-entry-j1')));
    await tester.pumpAndSettle();

    expect(find.text('60 %'), findsWidgets);
    await setFeeling(tester, 80);
    await tester.tap(find.byKey(const Key('journalSaveButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('journalDoneButton')));
    await tester.pumpAndSettle();

    expect(find.text('80 %'), findsOneWidget);
    expect(find.text('60 %'), findsNothing);
    final saved = repository.journalEntryById('j1')!;
    expect(saved.overallFeeling, 80);
    expect(saved.timestamp, '2026-11-22T20:10:00+01:00');
    expect(repository.state.journal, hasLength(1));
  });

  testWidgets('Zurücksetzen setzt das Befinden auf null → Anzeige „–“', (
    tester,
  ) async {
    final repository = await pumpApp(
      tester,
      journal: <JournalEntry>[
        const JournalEntry(
          id: 'j1',
          timestamp: '2026-11-22T20:10:00+01:00',
          overallFeeling: 60,
          text: 'Text bleibt',
        ),
      ],
    );
    await openJournalTab(tester);

    await tester.tap(find.byKey(const ValueKey<String>('journal-entry-j1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('journalResetFeeling')));
    await tester.pumpAndSettle();
    expect(find.text('nicht angegeben'), findsOneWidget);

    await tester.tap(find.byKey(const Key('journalSaveButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('journalDoneButton')));
    await tester.pumpAndSettle();

    expect(repository.journalEntryById('j1')!.overallFeeling, isNull);
    expect(repository.journalEntryById('j1')!.text, 'Text bleibt');
    final chip = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const Key('journalFeelingChip')),
        matching: find.byType(Text),
      ),
    );
    expect(chip.data, '–');
    expect(find.text('60 %'), findsNothing);
  });

  testWidgets('Löschen fragt nach und entfernt den Eintrag', (tester) async {
    final repository = await pumpApp(
      tester,
      journal: <JournalEntry>[
        const JournalEntry(
          id: 'j1',
          timestamp: '2026-11-22T20:10:00+01:00',
          overallFeeling: 55,
          text: 'weg damit',
        ),
      ],
    );
    await openJournalTab(tester);

    await tester.tap(find.byKey(const ValueKey<String>('journal-entry-j1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('journalDeleteButton')));
    await tester.pumpAndSettle();

    expect(find.text('Tagebucheintrag löschen?'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(repository.state.journal, hasLength(1));

    await tester.tap(find.byKey(const Key('journalDeleteButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Löschen'));
    await tester.pumpAndSettle();

    expect(repository.state.journal, isEmpty);
    expect(find.textContaining('Gelöscht'), findsOneWidget);

    await tester.tap(find.byKey(const Key('journalDoneButton')));
    await tester.pumpAndSettle();
    expect(find.text('Noch keine Einträge'), findsOneWidget);
  });

  testWidgets(
    'Ohne heutigen Eintrag zeigt die Karte „Tagesnotiz“ und „Noch nichts notiert“',
    (tester) async {
      await pumpApp(tester);
      await openJournalTab(tester);

      expect(find.byKey(const Key('dailyNoteCard')), findsOneWidget);
      expect(find.text('Tagesnotiz'), findsOneWidget);
      expect(find.text('Noch nichts notiert'), findsOneWidget);
      expect(find.byKey(const Key('dailyNoteDraftBadge')), findsNothing);
      // Der heutige Tag steht noch nicht als Tageskopf in der Liste.
      expect(find.text('Mo, 23.11.2026'), findsNothing);

      await tester.tap(find.byKey(const Key('dailyNoteCard')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('journalTextField')), findsOneWidget);
      // Neue Einträge am heutigen Tag können direkt abgeschlossen werden.
      expect(find.byKey(const Key('journalFinalizeButton')), findsOneWidget);
    },
  );

  testWidgets(
    'Nach dem Speichern zeigt die Karte „Entwurf“ und „zuletzt geändert“',
    (tester) async {
      final repository = await pumpApp(
        tester,
        journal: <JournalEntry>[
          JournalEntry(
            id: 'j-heute',
            timestamp: isoWithOffset(DateTime(2026, 11, 23, 7, 12)),
            overallFeeling: 60,
            text: 'Früh schon müde',
          ),
        ],
      );
      await openJournalTab(tester);

      expect(find.byKey(const Key('dailyNoteDraftBadge')), findsOneWidget);
      expect(find.text('Entwurf'), findsOneWidget);
      expect(find.text('Früh schon müde'), findsOneWidget);
      expect(find.textContaining('zuletzt geändert 09:45'), findsOneWidget);
      // Der Eintrag steht nur in der Karte, nicht zusätzlich in der Liste.
      expect(
        find.byKey(const ValueKey<String>('journal-entry-j-heute')),
        findsNothing,
      );

      // Weiterschreiben: Speichern lässt den Entwurf Entwurf.
      await tester.tap(find.byKey(const Key('dailyNoteCard')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('journalTextField')),
        'Früh schon müde, mittags besser.',
      );
      await tester.tap(find.byKey(const Key('journalSaveButton')));
      await tester.pumpAndSettle();

      final saved = repository.journalEntryById('j-heute')!;
      expect(saved.isFinalized, isFalse);
      expect(saved.text, 'Früh schon müde, mittags besser.');
      expect(saved.updatedAt, isNotNull);
      expect(
        DateTime.parse(
          saved.updatedAt!,
        ).isAtSameMomentAs(DateTime(2026, 11, 23, 9, 45)),
        isTrue,
      );
    },
  );

  testWidgets(
    '„Tag abschließen“ setzt finalized_at; die Liste zeigt den Eintrag nicht doppelt',
    (tester) async {
      final repository = await pumpApp(
        tester,
        journal: <JournalEntry>[
          JournalEntry(
            id: 'j-heute',
            timestamp: isoWithOffset(DateTime(2026, 11, 23, 7, 12)),
            overallFeeling: 60,
            text: 'Früh schon müde',
          ),
        ],
      );
      await openJournalTab(tester);

      await tester.tap(find.byKey(const Key('dailyNoteCard')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('journalFinalizeButton')), findsOneWidget);

      await tester.tap(find.byKey(const Key('journalFinalizeButton')));
      await tester.pumpAndSettle();

      // Rückmeldung IM Sheet, Sheet bleibt offen.
      expect(find.textContaining('Tag abgeschlossen um 09:45'), findsOneWidget);
      expect(find.byKey(const Key('journalFinalizedNotice')), findsOneWidget);
      expect(find.text('Abgeschlossen um 09:45'), findsOneWidget);
      // Button wechselt zu „Wieder öffnen“.
      expect(find.byKey(const Key('journalFinalizeButton')), findsNothing);
      expect(find.byKey(const Key('journalReopenButton')), findsOneWidget);

      final saved = repository.journalEntryById('j-heute')!;
      expect(saved.finalizedAt, isNotNull);
      expect(
        DateTime.parse(
          saved.finalizedAt!,
        ).isAtSameMomentAs(DateTime(2026, 11, 23, 9, 45)),
        isTrue,
      );
      expect(saved.timestamp, isoWithOffset(DateTime(2026, 11, 23, 7, 12)));

      await tester.tap(find.byKey(const Key('journalDoneButton')));
      await tester.pumpAndSettle();

      expect(find.textContaining('abgeschlossen um 09:45'), findsOneWidget);
      expect(find.byKey(const Key('dailyNoteDraftBadge')), findsNothing);
      // Genau einmal sichtbar: in der Karte, nicht in der chronologischen Liste.
      expect(
        find.byKey(const ValueKey<String>('journal-entry-j-heute')),
        findsNothing,
      );
      expect(find.text('Früh schon müde'), findsOneWidget);
    },
  );

  testWidgets('„Wieder öffnen“ macht die Tagesnotiz wieder zum Entwurf', (
    tester,
  ) async {
    final repository = await pumpApp(
      tester,
      journal: <JournalEntry>[
        JournalEntry(
          id: 'j-final',
          timestamp: isoWithOffset(DateTime(2026, 11, 23, 7, 12)),
          finalizedAt: isoWithOffset(DateTime(2026, 11, 23, 9, 45)),
          overallFeeling: 70,
          text: 'Abendnotiz',
        ),
      ],
    );
    await openJournalTab(tester);

    expect(find.textContaining('abgeschlossen um 09:45'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dailyNoteCard')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('journalReopenButton')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Wieder geöffnet'), findsOneWidget);
    expect(repository.journalEntryById('j-final')!.finalizedAt, isNull);
    expect(repository.journalEntryById('j-final')!.text, 'Abendnotiz');

    await tester.tap(find.byKey(const Key('journalDoneButton')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dailyNoteDraftBadge')), findsOneWidget);
    expect(find.textContaining('zuletzt geändert 09:45'), findsOneWidget);
    expect(find.textContaining('abgeschlossen um'), findsNothing);
  });

  testWidgets('Kopfzeile pluralisiert Einträge und Tage korrekt', (
    tester,
  ) async {
    await pumpApp(
      tester,
      journal: <JournalEntry>[
        const JournalEntry(
          id: 'jnl-a',
          timestamp: '2026-11-23T09:45:00+01:00',
          text: 'Heute',
        ),
        const JournalEntry(
          id: 'jnl-b',
          timestamp: '2026-11-22T18:10:00+01:00',
          text: 'Gestern',
        ),
      ],
    );
    await openJournalTab(tester);

    expect(find.text('2 Einträge an 2 Tagen'), findsOneWidget);
    expect(find.textContaining('Eintrag/Einträge'), findsNothing);
    expect(find.textContaining('Tag(en)'), findsNothing);
  });

  testWidgets('Kopfzeile im Singular: „1 Eintrag an 1 Tag“', (tester) async {
    await pumpApp(
      tester,
      journal: <JournalEntry>[
        const JournalEntry(
          id: 'jnl-a',
          timestamp: '2026-11-23T09:45:00+01:00',
          text: 'Nur heute',
        ),
      ],
    );
    await openJournalTab(tester);

    expect(find.text('1 Eintrag an 1 Tag'), findsOneWidget);
  });

  testWidgets('Abgeschlossene Tagesnotiz zeigt genau EIN Häkchen', (
    tester,
  ) async {
    await pumpApp(
      tester,
      journal: <JournalEntry>[
        JournalEntry(
          id: 'jnl-a',
          timestamp: isoWithOffset(DateTime(2026, 11, 23, 9, 45)),
          finalizedAt: isoWithOffset(DateTime(2026, 11, 23, 21, 30)),
          text: 'Tag geschafft.',
        ),
      ],
    );
    await openJournalTab(tester);

    final card = find.byKey(const Key('dailyNoteCard'));
    expect(card, findsOneWidget);
    // Häkchen ausschließlich in der Statuszeile, nicht zusätzlich im Titel.
    expect(
      find.descendant(of: card, matching: find.byIcon(Icons.check_circle)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.byIcon(Icons.task_alt)),
      findsNothing,
    );
    expect(find.textContaining('abgeschlossen um 21:30'), findsOneWidget);
  });

  testWidgets(
    'vergangener Entwurf wird beim App-Start automatisch abgeschlossen',
    (tester) async {
      final gestern = DateTime(2026, 11, 22, 20, 10);
      final vorgestern = DateTime(2026, 11, 21, 19, 0);

      // Persistierter Zustand: ein offener Entwurf von gestern und ein manuell
      // abgeschlossener Eintrag von vorgestern.
      SharedPreferences.setMockInitialValues(<String, Object>{
        StorageService.storageKey: jsonEncode(<String, dynamic>{
          'schema_version': '1.1',
          'timezone': 'Europe/Berlin',
          'plans': <dynamic>[],
          'journal': <dynamic>[
            <String, dynamic>{
              'id': 'j-gestern',
              'timestamp': isoWithOffset(gestern),
              'updated_at': isoWithOffset(DateTime(2026, 11, 22, 21, 0)),
              'finalized_at': null,
              'finalized_automatically': false,
              'overall_feeling': 60,
              'text': 'Gestern offen geblieben',
            },
            <String, dynamic>{
              'id': 'j-vorgestern',
              'timestamp': isoWithOffset(vorgestern),
              'updated_at': isoWithOffset(DateTime(2026, 11, 21, 21, 14)),
              'finalized_at': isoWithOffset(DateTime(2026, 11, 21, 21, 14)),
              'finalized_automatically': false,
              'overall_feeling': 75,
              'text': 'Vorgestern bewusst abgeschlossen',
            },
          ],
        }),
      });

      final repository = AppRepository(
        clock: () => today,
        saveDebounce: const Duration(milliseconds: 1),
      );
      // App-Start: load() schließt vergangene Entwürfe still ab.
      await repository.load();
      await repository.flush();

      await tester.pumpWidget(TriLogApp(repository: repository));
      await tester.pumpAndSettle();
      await openJournalTab(tester);

      final auto = repository.journalEntryById('j-gestern')!;
      expect(auto.isAutomaticallyFinalized, isTrue);
      expect(
        auto.finalizedLocal!.isAtSameMomentAs(DateTime(2026, 11, 22, 23, 59)),
        isTrue,
      );

      // Liste: Häkchen + Hinweis „automatisch abgeschlossen“.
      expect(
        find.byKey(const ValueKey<String>('journal-entry-j-gestern')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('journal-entry-final-j-gestern')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('journal-entry-auto-j-gestern')),
        findsOneWidget,
      );
      expect(find.text('automatisch abgeschlossen'), findsOneWidget);

      // Manuell abgeschlossener Eintrag bleibt ohne Automatik-Hinweis.
      expect(
        find.byKey(const ValueKey<String>('journal-entry-final-j-vorgestern')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('journal-entry-auto-j-vorgestern')),
        findsNothing,
      );

      // Sheet: dezenter Hinweis im Kopf + „Wieder öffnen“.
      await tester.tap(
        find.byKey(const ValueKey<String>('journal-entry-j-gestern')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('journalAutoFinalizedHint')), findsOneWidget);
      expect(find.text('automatisch abgeschlossen um 23:59'), findsOneWidget);
      expect(find.byKey(const Key('journalReopenButton')), findsOneWidget);

      await tester.tap(find.byKey(const Key('journalReopenButton')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Wieder geöffnet'), findsOneWidget);
      expect(find.byKey(const Key('journalAutoFinalizedHint')), findsNothing);

      final reopened = repository.journalEntryById('j-gestern')!;
      expect(reopened.isFinalized, isFalse);
      expect(reopened.finalizedAutomatically, isFalse);
      expect(reopened.text, 'Gestern offen geblieben');

      await tester.tap(find.byKey(const Key('journalDoneButton')));
      await tester.pumpAndSettle();

      // Zurück in der Liste ist der Eintrag wieder ein Entwurf (kein Häkchen,
      // kein Automatik-Hinweis).
      expect(
        find.byKey(const ValueKey<String>('journal-entry-final-j-gestern')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('journal-entry-auto-j-gestern')),
        findsNothing,
      );
      expect(find.text('automatisch abgeschlossen'), findsNothing);
    },
  );

  testWidgets(
    'Offene Tastatur blendet Slider/Abschließen aus; Speichern gibt den Fokus frei',
    (tester) async {
      await pumpApp(tester);
      await openJournalTab(tester);
      await tester.tap(find.byKey(const Key('dailyNoteCard')));
      await tester.pumpAndSettle();

      TextField noteField() =>
          tester.widget<TextField>(find.byKey(const Key('journalTextField')));

      // Ohne Tastatur ist das Sheet vollständig.
      expect(find.byKey(const Key('journalFeelingSlider')), findsOneWidget);
      expect(find.byKey(const Key('journalFinalizeButton')), findsOneWidget);
      expect(find.byKey(const Key('journalTextField')), findsOneWidget);

      // Bildschirmtastatur simulieren (300 px von unten).
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      // Tastatur offen → Nicht-Notwendiges ausgeblendet, Textfeld + Speichern
      // bleiben (inkl. Kopf und Aktionszeile).
      expect(find.byKey(const Key('journalFeelingSlider')), findsNothing);
      expect(find.byKey(const Key('journalFinalizeButton')), findsNothing);
      expect(find.byKey(const Key('journalReopenButton')), findsNothing);
      expect(find.textContaining('Den Tag über ergänzen'), findsNothing);
      expect(find.byKey(const Key('journalTextField')), findsOneWidget);
      expect(find.byKey(const Key('journalSaveButton')), findsOneWidget);
      expect(find.byKey(const Key('journalDoneButton')), findsOneWidget);
      expect(find.text('Tagesnotiz'), findsWidgets);

      // Text eingeben: Feld ist fokussiert, Tastatur bleibt offen.
      await tester.enterText(
        find.byKey(const Key('journalTextField')),
        'Notiz mit offener Tastatur',
      );
      await tester.pumpAndSettle();
      expect(noteField().focusNode!.hasFocus, isTrue);

      // Speichern bei offener Tastatur schließt sie (Fokus wird freigegeben).
      await tester.tap(find.byKey(const Key('journalSaveButton')));
      await tester.pumpAndSettle();
      expect(noteField().focusNode!.hasFocus, isFalse);

      // Tastatur wieder zu → das Sheet zeigt alles wieder an.
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('journalFeelingSlider')), findsOneWidget);
      expect(find.byKey(const Key('journalFinalizeButton')), findsOneWidget);
      expect(find.byKey(const Key('journalFeedback')), findsOneWidget);
    },
  );
}
