import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tri_log/main.dart';
import 'package:tri_log/models/models.dart';
import 'package:tri_log/state/app_repository.dart';

import 'fixtures.dart';

/// Interaktion auf dem Heute-Screen: Abhaken, Sheet, ungeplante Einheit.
void main() {
  final today = DateTime(2026, 11, 23, 9);

  Future<AppRepository> buildRepository({
    bool withPlan = true,
    String? instructions,
    Map<String, dynamic>? structure,
    List<Map<String, dynamic>>? extraSessions,
    String sport = 'swim',
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final repository = AppRepository(
      clock: () => today,
      saveDebounce: const Duration(milliseconds: 1),
    );
    await repository.load();
    if (withPlan) {
      repository.importPlans(
        repository.parseImport(
          documentJson(
            plans: <Map<String, dynamic>>[
              planJson(
                sessions: <Map<String, dynamic>>[
                  sessionJson(
                    sport: sport,
                    instructions: instructions,
                    structure: structure,
                  ),
                  ...?extraSessions,
                ],
              ),
            ],
          ),
        ),
      );
      await repository.flush();
    }
    return repository;
  }

  Future<AppRepository> pumpApp(
    WidgetTester tester, {
    bool withPlan = true,
    String? instructions,
    Map<String, dynamic>? structure,
    List<Map<String, dynamic>>? extraSessions,
    String sport = 'swim',
    bool tall = false,
  }) async {
    if (tall) {
      tester.view.physicalSize = const Size(1000, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }
    final repository = await buildRepository(
      withPlan: withPlan,
      instructions: instructions,
      structure: structure,
      extraSessions: extraSessions,
      sport: sport,
    );
    await tester.pumpWidget(TriLogApp(repository: repository));
    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('Schnell-Abhaken setzt Badge „Erledigt“ und bietet Rückgängig', (
    tester,
  ) async {
    final repository = await pumpApp(tester);

    expect(find.text('0 von 1 erledigt'), findsOneWidget);
    expect(find.text('Erledigt'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('check-s1')));
    await tester.pumpAndSettle();

    expect(find.text('Erledigt'), findsOneWidget);
    expect(find.text('1 von 1 erledigt'), findsOneWidget);
    expect(find.text('Abgehakt: Technik · 45 min'), findsOneWidget);
    expect(find.text('Rückgängig'), findsOneWidget);
    expect(repository.state.activities, hasLength(1));
    expect(repository.activityForSession('s1')?.status.name, 'completed');
    expect(repository.activityForSession('s1')?.elapsedDurationSeconds, 2700);

    // Der Button wird zum Bearbeiten-Button (kein Duplikat).
    expect(find.byKey(const ValueKey<String>('check-s1')), findsNothing);
    expect(find.byKey(const ValueKey<String>('edit-s1')), findsOneWidget);

    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();

    expect(repository.state.activities, isEmpty);
    expect(find.text('Erledigt'), findsNothing);
    expect(find.text('0 von 1 erledigt'), findsOneWidget);
  });

  testWidgets('Sheet zeigt die vorbelegte Ist-Dauer der Aktivität', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const ValueKey<String>('check-s1')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Technik'));
    await tester.pumpAndSettle();

    expect(find.text('Einheit erfassen'), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const Key('durationField')),
    );
    expect(field.controller?.text, '45');
    // Vorhandene Aktivität → Status „Erledigt“ ist vorausgewählt.
    final chips = tester
        .widgetList<ChoiceChip>(
          find.descendant(
            of: find.byKey(const Key('statusSegments')),
            matching: find.byType(ChoiceChip),
          ),
        )
        .toList();
    expect(chips, hasLength(ActivityStatus.values.length));
    // Geplante Einheiten behalten die Option „Änderung“.
    expect(find.text('Änderung'), findsOneWidget);
    final selected = chips.where((chip) => chip.selected).single;
    expect((selected.label as Text).data, 'Erledigt');
    // Löschen ist nur bei vorhandener Aktivität sichtbar.
    expect(find.byKey(const Key('deleteButton')), findsOneWidget);
  });

  testWidgets(
    'Sheet speichert „Teilweise“ und die Karte zeigt die Abweichung',
    (tester) async {
      final repository = await pumpApp(tester);

      await tester.tap(find.text('Technik'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Teilweise'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('durationField')), '30');
      await tester.tap(find.byKey(const Key('saveButton')));
      await tester.pumpAndSettle();

      // Rückmeldung erscheint IM Sheet (nicht als SnackBar dahinter).
      expect(find.byKey(const Key('sheetFeedback')), findsOneWidget);
      expect(find.textContaining('Gespeichert · Teilweise'), findsOneWidget);
      // Das Sheet bleibt offen.
      expect(find.text('Einheit erfassen'), findsOneWidget);

      await tester.tap(find.byKey(const Key('doneButton')));
      await tester.pumpAndSettle();

      expect(find.text('Teilweise'), findsOneWidget);
      expect(
        find.textContaining('Ist: 30 min (15 min kürzer)'),
        findsOneWidget,
      );
      expect(find.text('0 von 1 erledigt · 1 teilweise'), findsOneWidget);
      expect(repository.activityForSession('s1')?.elapsedDurationSeconds, 1800);
    },
  );

  testWidgets('„Änderung“ speichert die abweichende Sportart', (tester) async {
    final repository = await pumpApp(tester, tall: true);

    await tester.tap(find.text('Technik'));
    await tester.pumpAndSettle();

    // Geplante Einheit, aber noch keine Abweichung → kein Sport-Dropdown.
    expect(find.byKey(const Key('deviationSportDropdown')), findsNothing);

    await tester.tap(find.byKey(const Key('moreExpansion')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Änderung'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('deviationSportDropdown')), findsOneWidget);

    await tester.tap(find.byKey(const Key('deviationSportDropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rad').last);
    await tester.pumpAndSettle();

    // Radfelder sind aktiv: km/h eintragen.
    await tester.tap(find.text('Geschwindigkeit (km/h)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('speedField')), '22,4');
    await tester.enterText(find.byKey(const Key('durationField')), '45');
    await tester.tap(find.byKey(const Key('saveButton')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Gespeichert · Änderung · Rad'), findsOneWidget);
    var activity = repository.state.activities.single;
    expect(activity.status, ActivityStatus.deviated);
    expect(activity.sport, 'bike');
    expect(activity.elapsedDurationSeconds, 2700);
    expect(activity.averageSpeedKph, 22.4);

    // Zurück auf „Erledigt“: Plan-Sport gilt wieder, km/h wird geleert.
    await tester.tap(find.text('Erledigt'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('deviationSportDropdown')), findsNothing);
    expect(find.byKey(const Key('speedField')), findsNothing);
    final paceField = tester.widget<TextField>(
      find.byKey(const Key('paceField')),
    );
    expect(paceField.controller?.text, isEmpty);

    await tester.tap(find.byKey(const Key('saveButton')));
    await tester.pumpAndSettle();

    activity = repository.state.activities.single;
    expect(activity.status, ActivityStatus.completed);
    expect(activity.sport, 'swim');
    expect(activity.averageSpeedKph, isNull);
    expect(activity.averagePaceSeconds, isNull);
  });

  testWidgets('Ungeplante Einheit zeigt kein Abweichungs-Dropdown', (
    tester,
  ) async {
    await pumpApp(tester, withPlan: false);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    List<ChoiceChip> statusChips() => tester
        .widgetList<ChoiceChip>(
          find.descendant(
            of: find.byKey(const Key('statusSegments')),
            matching: find.byType(ChoiceChip),
          ),
        )
        .toList();

    // Ohne Plan gibt es keinen „Änderung“-Chip, nur die drei übrigen Status.
    expect(statusChips(), hasLength(ActivityStatus.values.length - 1));
    expect(find.text('Änderung'), findsNothing);

    await tester.tap(find.text('Teilweise'));
    await tester.pumpAndSettle();

    final selected = statusChips().where((chip) => chip.selected).single;
    expect((selected.label as Text).data, 'Teilweise');
    expect(find.byKey(const Key('deviationSportDropdown')), findsNothing);
    // Die normale Sport-Auswahl der ungeplanten Einheit bleibt bestehen.
    expect(find.byKey(const Key('sportDropdown')), findsOneWidget);
  });

  testWidgets('FAB erfasst eine ungeplante Einheit unter „Zusätzlich“', (
    tester,
  ) async {
    final repository = await pumpApp(tester);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    expect(find.text('Einheit erfassen'), findsOneWidget);
    expect(find.textContaining('Zusätzliche Einheit'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sportDropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rad').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('durationField')), '40');
    await tester.tap(find.byKey(const Key('saveButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('doneButton')));
    await tester.pumpAndSettle();

    expect(find.text('Zusätzlich'), findsOneWidget);
    expect(find.text('Rad'), findsOneWidget);
    expect(find.textContaining('40 min'), findsWidgets);
    expect(repository.state.activities, hasLength(1));
    final activity = repository.state.activities.single;
    expect(activity.planId, isNull);
    expect(activity.plannedSessionId, isNull);
    expect(activity.sport, 'bike');
    expect(activity.elapsedDurationSeconds, 2400);
    expect(activity.status.name, 'completed');
  });

  testWidgets('Kopf-Button „+ Einheit“ erfasst eine zusätzliche Einheit', (
    tester,
  ) async {
    final repository = await pumpApp(tester);

    expect(find.byKey(const Key('addUnplannedButton')), findsOneWidget);
    await tester.tap(find.byKey(const Key('addUnplannedButton')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Zusätzliche Einheit'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sportDropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Laufen').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('durationField')), '30');
    await tester.tap(find.byKey(const Key('saveButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('doneButton')));
    await tester.pumpAndSettle();

    final unplanned = repository.todayUnplannedActivities;
    expect(unplanned, hasLength(1));
    expect(unplanned.single.status, ActivityStatus.completed);
    expect(unplanned.single.sport, 'run');
    expect(unplanned.single.elapsedDurationSeconds, 1800);
    expect(find.text('Zusätzlich'), findsOneWidget);
    expect(find.text('Laufen'), findsWidgets);
  });

  testWidgets('Tageskopf läuft auf 360 dp Breite nicht über', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpApp(tester);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('addUnplannedButton')), findsOneWidget);
  });

  testWidgets('Ohne Plan bleibt der Kopf-Button sichtbar und funktioniert', (
    tester,
  ) async {
    final repository = await pumpApp(tester, withPlan: false);

    expect(find.text('Heute keine Einheit geplant.'), findsOneWidget);
    expect(find.byKey(const Key('addUnplannedButton')), findsOneWidget);
    await tester.tap(find.byKey(const Key('addUnplannedButton')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Zusätzliche Einheit'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('durationField')), '20');
    await tester.tap(find.byKey(const Key('saveButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('doneButton')));
    await tester.pumpAndSettle();

    expect(repository.todayUnplannedActivities, hasLength(1));
    expect(find.text('Zusätzlich'), findsOneWidget);
  });

  testWidgets(
    'Zusätzliche Einheit ergänzt eine geplante Einheit am selben Tag',
    (tester) async {
      final repository = await pumpApp(tester, tall: true);

      await tester.tap(find.byKey(const ValueKey<String>('check-s1')));
      await tester.pumpAndSettle();
      expect(repository.state.activities, hasLength(1));

      await tester.tap(find.byKey(const Key('addUnplannedButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sportDropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Laufen').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('durationField')), '30');
      await tester.tap(find.byKey(const Key('saveButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('doneButton')));
      await tester.pumpAndSettle();

      expect(repository.state.activities, hasLength(2));
      // Die geplante Aktivität bleibt unverändert, kein Duplikat.
      final planned = repository.activityForSession('s1')!;
      expect(planned.status, ActivityStatus.completed);
      expect(planned.elapsedDurationSeconds, 2700);
      expect(planned.sport, 'swim');
      final unplanned = repository.todayUnplannedActivities;
      expect(unplanned, hasLength(1));
      expect(unplanned.single.sport, 'run');
      expect(unplanned.single.elapsedDurationSeconds, 1800);
      expect(find.text('Zusätzlich'), findsOneWidget);
      expect(find.text('1 von 1 erledigt'), findsOneWidget);
    },
  );

  // ─── Volle Plan-Beschreibung (Karte + Sheet) ──────────────────────────────

  const longInstructions =
      'Einschwimmen: 400 m locker, danach 8× 50 m Technik mit ruhiger Atmung.\n'
      'Hauptteil: 6× 100 m im Zug um die 1:45, dazwischen 30 s Pause – Fokus '
      'auf lange Wasserlage und gleichmäßigen Rhythmus.\n'
      'Abschluss: 200 m ausschwimmen, 5 Minuten Schulter mobilisieren. '
      'Bei Müdigkeit den Umfang kürzen – Qualität vor Menge.';

  const structureJson = <String, dynamic>{
    'warmup_seconds': 600,
    'repetitions': 3,
    'work_seconds': 300,
    'recovery_seconds': 180,
    'cooldown_seconds': 1140,
  };

  testWidgets('Karte zeigt eine lange Beschreibung vollständig', (
    tester,
  ) async {
    expect(longInstructions.length, greaterThan(300));
    await pumpApp(tester, instructions: longInstructions);

    final finder = find.text(longInstructions);
    expect(finder, findsOneWidget);

    final text = tester.widget<Text>(finder);
    expect(text.maxLines, isNull);
    expect(text.overflow, isNot(TextOverflow.ellipsis));
    // Zeilenumbrüche bleiben erhalten.
    expect(text.data, contains('\n'));
  });

  testWidgets('Karte zeigt eine lange Ist-Notiz vollständig', (tester) async {
    const longNotes =
        'Beine schwer, aber Technik lief.\n'
        'Nach 30 Minuten kurz locker gemacht, danach noch 10 Minuten '
        'ausgeschwommen. Schulter rechts etwas zwicken – beobachten.';

    final repository = await buildRepository();
    final plan = repository.state.plans.single;
    final session = plan.sessions.single;
    repository.saveActivityForSession(
      plan: plan,
      session: session,
      status: ActivityStatus.completed,
      elapsedDurationSeconds: 2700,
      notes: longNotes,
    );
    await repository.flush();

    await tester.pumpWidget(TriLogApp(repository: repository));
    await tester.pumpAndSettle();

    final finder = find.text(longNotes);
    expect(finder, findsOneWidget);
    final text = tester.widget<Text>(finder);
    expect(text.maxLines, isNull);
    expect(text.overflow, isNot(TextOverflow.ellipsis));
  });

  testWidgets(
    'Sheet zeigt Plan-Block mit vollständiger Beschreibung, Dauer und Struktur',
    (tester) async {
      await pumpApp(
        tester,
        instructions: longInstructions,
        structure: structureJson,
      );

      await tester.tap(find.text('Technik'));
      await tester.pumpAndSettle();

      expect(find.text('Einheit erfassen'), findsOneWidget);
      final block = find.byKey(const Key('plannedSummary'));
      expect(block, findsOneWidget);

      final instructionsInSheet = find.descendant(
        of: block,
        matching: find.text(longInstructions),
      );
      expect(instructionsInSheet, findsOneWidget);
      expect(tester.widget<Text>(instructionsInSheet).maxLines, isNull);
      expect(
        tester.widget<Text>(instructionsInSheet).overflow,
        isNot(TextOverflow.ellipsis),
      );
      expect(
        find.descendant(of: block, matching: find.text('Plan: 45 min')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: block, matching: find.textContaining('3× 5 min')),
        findsOneWidget,
      );

      // Speichern bleibt erreichbar und der Plan-Block bleibt sichtbar.
      await tester.tap(find.byKey(const Key('saveButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sheetFeedback')), findsOneWidget);
      expect(find.byKey(const Key('plannedSummary')), findsOneWidget);
      expect(
        find.descendant(of: block, matching: find.text(longInstructions)),
        findsOneWidget,
      );
    },
  );

  testWidgets('Ungeplante Einheit zeigt keinen Plan-Block im Sheet', (
    tester,
  ) async {
    await pumpApp(tester, withPlan: false);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    expect(find.text('Einheit erfassen'), findsOneWidget);
    expect(find.byKey(const Key('plannedSummary')), findsNothing);
    expect(find.textContaining('Plan:'), findsNothing);
    expect(find.textContaining('Planung'), findsNothing);
  });

  // ─── Kommende Tage (Vorschau der nächsten 7 Kalendertage) ─────────────────

  const futureInstructions =
      'Lockerer Dauerlauf, Puls unter 145.\n'
      'Zum Schluss 4× 20 Sekunden Steigerung, dazwischen traben.';

  List<Map<String, dynamic>> futureSessions() => <Map<String, dynamic>>[
    sessionJson(
      id: 's3',
      date: '2026-11-26',
      sport: 'run',
      type: 'Dauerlauf',
      optional: true,
      plannedDurationSeconds: 2400,
      instructions: futureInstructions,
      structure: <String, dynamic>{
        'warmup_seconds': 600,
        'repetitions': 3,
        'work_seconds': 300,
        'cooldown_seconds': 600,
      },
    ),
  ];

  testWidgets('Kommende Tage zeigt nur Tage mit Sitzung', (tester) async {
    await pumpApp(tester, tall: true, extraSessions: futureSessions());

    expect(find.text('Kommende Tage'), findsOneWidget);
    // Sitzung in 3 Tagen ist da …
    expect(
      find.byKey(const ValueKey<String>('upcoming-day-2026-11-26')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('upcoming-session-s3')),
      findsOneWidget,
    );
    // … Tage ohne Sitzung (morgen, übermorgen) fehlen komplett.
    expect(
      find.byKey(const ValueKey<String>('upcoming-day-2026-11-24')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('upcoming-day-2026-11-25')),
      findsNothing,
    );
    // Kompakt: Dauer + optional-Kennzeichnung.
    expect(find.text('40 min'), findsOneWidget);
    expect(find.text('optional'), findsWidgets);
  });

  testWidgets('Ohne geplante Zukunft fehlt der Abschnitt komplett', (
    tester,
  ) async {
    await pumpApp(tester, tall: true);

    expect(find.text('Kommende Tage'), findsNothing);
  });

  testWidgets('Tap auf kommende Sitzung öffnet das Lese-Sheet', (tester) async {
    await pumpApp(tester, tall: true, extraSessions: futureSessions());

    await tester.tap(find.byKey(const ValueKey<String>('upcoming-session-s3')));
    await tester.pumpAndSettle();

    expect(find.text('Planung ansehen'), findsOneWidget);
    // Datum steht im Sheet-Kopf und (hinter dem Sheet) im Tageskopf der Liste.
    expect(find.text('Do, 26.11.2026'), findsWidgets);
    expect(find.text('Laufen · Wintergrundlage'), findsOneWidget);
    expect(find.text('Plan: 40 min'), findsWidgets);
    expect(find.text(futureInstructions), findsOneWidget);
    expect(find.textContaining('3× 5 min'), findsOneWidget);
    // Rein lesend: kein Speichern, keine Statusauswahl, keine Eingabefelder.
    expect(find.byKey(const Key('saveButton')), findsNothing);
    expect(find.byKey(const Key('statusSegments')), findsNothing);
    expect(find.byKey(const Key('durationField')), findsNothing);
    await tester.tap(find.byKey(const Key('planDetailCloseButton')));
    await tester.pumpAndSettle();
    expect(find.text('Planung ansehen'), findsNothing);
  });

  // ─── Durchschnittspace / -geschwindigkeit je Sportart ─────────────────────

  Future<void> openMore(WidgetTester tester) async {
    await tester.tap(find.text('Technik'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('moreExpansion')));
    await tester.pumpAndSettle();
  }

  testWidgets('Laufen: Pace-Feld speichert 6:15 und Karte zeigt Ø 6:15/km', (
    tester,
  ) async {
    final repository = await pumpApp(tester, sport: 'run', tall: true);
    await openMore(tester);

    expect(find.text('Ø Pace (min/km)'), findsOneWidget);
    expect(find.byKey(const Key('paceField')), findsOneWidget);
    expect(find.text('Ø Pace (min/100 m)'), findsNothing);

    await tester.enterText(find.byKey(const Key('paceField')), '6:15');
    await tester.tap(find.byKey(const Key('saveButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('doneButton')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Ø 6:15/km'), findsOneWidget);
    final activity = repository.activityForSession('s1')!;
    expect(activity.averagePaceSeconds, 375);
    expect(activity.paceReferenceMeters, 1000);
  });

  testWidgets(
    'Schwimmen: Pace-Feld speichert 2:15 und Karte zeigt Ø 2:15/100 m',
    (tester) async {
      final repository = await pumpApp(tester, tall: true);
      await openMore(tester);

      expect(find.text('Ø Pace (min/100 m)'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('paceField')), '2:15');
      await tester.tap(find.byKey(const Key('saveButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('doneButton')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Ø 2:15/100 m'), findsOneWidget);
      final activity = repository.activityForSession('s1')!;
      expect(activity.averagePaceSeconds, 135);
      expect(activity.paceReferenceMeters, 100);
    },
  );

  testWidgets('Rad: Umschalten Watt → km/h leert den Wattwert', (tester) async {
    final repository = await pumpApp(tester, sport: 'bike', tall: true);
    await openMore(tester);

    expect(find.byKey(const Key('bikeMetricSegments')), findsOneWidget);
    expect(find.byKey(const Key('powerField')), findsOneWidget);
    expect(find.byKey(const Key('speedField')), findsNothing);
    await tester.enterText(find.byKey(const Key('powerField')), '220');

    await tester.tap(find.text('Geschwindigkeit (km/h)'));
    await tester.pumpAndSettle();

    // Nur EIN Feld ist sichtbar, der Wattwert wurde geleert.
    expect(find.byKey(const Key('powerField')), findsNothing);
    expect(find.byKey(const Key('speedField')), findsOneWidget);
    expect(find.text('Watt und km/h schließen sich aus'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('speedField')), '22,4');
    await tester.tap(find.byKey(const Key('saveButton')));
    await tester.pumpAndSettle();

    var activity = repository.activityForSession('s1')!;
    expect(activity.averageSpeedKph, 22.4);
    expect(activity.averagePowerWatts, isNull);

    await tester.tap(find.byKey(const Key('doneButton')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ø 22,4 km/h'), findsOneWidget);

    // Zurück zu Watt: km/h wird geleert, das Wattfeld ist leer.
    await openMore(tester);
    expect(find.byKey(const Key('speedField')), findsOneWidget);
    final speedField = tester.widget<TextField>(
      find.byKey(const Key('speedField')),
    );
    expect(speedField.controller?.text, '22,4');
    await tester.tap(find.text('Leistung (W)'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('speedField')), findsNothing);
    final powerField = tester.widget<TextField>(
      find.byKey(const Key('powerField')),
    );
    expect(powerField.controller?.text, isEmpty);

    await tester.tap(find.byKey(const Key('saveButton')));
    await tester.pumpAndSettle();
    activity = repository.activityForSession('s1')!;
    expect(activity.averagePowerWatts, isNull);
    expect(activity.averageSpeedKph, isNull);
  });

  testWidgets('Kraft: kein Pace- und kein km/h-Feld, Watt bleibt erlaubt', (
    tester,
  ) async {
    await pumpApp(tester, sport: 'strength', tall: true);
    await openMore(tester);

    expect(find.textContaining('Ø Pace'), findsNothing);
    expect(find.byKey(const Key('paceField')), findsNothing);
    expect(find.byKey(const Key('speedField')), findsNothing);
    expect(find.byKey(const Key('bikeMetricSegments')), findsNothing);
    // Watt bleibt wie bisher für alle Sportarten erlaubt.
    expect(find.byKey(const Key('powerField')), findsOneWidget);
  });
}
