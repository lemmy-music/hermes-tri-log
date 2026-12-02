import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tri_log/main.dart';
import 'package:tri_log/state/app_repository.dart';
import 'package:tri_log/utils/formats.dart';

import 'fixtures.dart';

/// Datums-Picker im Sheet „Zusätzliche Einheit“.
void main() {
  final today = DateTime(2026, 11, 23, 9);

  Future<AppRepository> pumpApp(
    WidgetTester tester, {
    bool withPlan = true,
    List<Map<String, dynamic>>? activities,
  }) async {
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final repository = AppRepository(
      clock: () => today,
      saveDebounce: const Duration(milliseconds: 1),
    );
    await repository.load();
    repository.importPlans(
      repository.parseImport(
        documentJson(includePlans: withPlan, activities: activities),
      ),
    );
    await repository.flush();

    await tester.pumpWidget(TriLogApp(repository: repository));
    await tester.pumpAndSettle();
    return repository;
  }

  Future<void> pickDay(WidgetTester tester, String day) async {
    await tester.tap(find.byKey(const Key('dateField')));
    await tester.pumpAndSettle();
    expect(find.text('Datum wählen'), findsOneWidget);
    await tester.tap(find.text(day));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
  }

  testWidgets('Zusätzliche Einheit für einen vergangenen Tag erfassen', (
    tester,
  ) async {
    final repository = await pumpApp(tester);

    await tester.tap(find.byKey(const Key('addUnplannedButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dateField')), findsOneWidget);

    // Der Kalender startet am heutigen Tag; „10.“ liegt im selben Monat davor.
    await pickDay(tester, '10');

    await tester.enterText(find.byKey(const Key('durationField')), '30');
    await tester.tap(find.byKey(const Key('saveButton')));
    await tester.pumpAndSettle();

    final expectedDay = DateTime(2026, 11, 10);
    expect(repository.todayUnplannedActivities, isEmpty);
    final saved = repository.unplannedActivitiesForDate(expectedDay);
    expect(saved, hasLength(1));
    final started = DateTime.parse(saved.single.startedAt).toLocal();
    expect(DateTime(started.year, started.month, started.day), expectedDay);
    // Neue Einheit übernimmt die aktuelle Uhrzeit (Test-„jetzt“ ist 09:00).
    expect(started.hour, 9);
    expect(started.minute, 0);
    expect(saved.single.elapsedDurationSeconds, 1800);
  });

  testWidgets('Geplante Einheit zeigt kein Datumsfeld', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('Technik'));
    await tester.pumpAndSettle();

    expect(find.text('Einheit erfassen'), findsOneWidget);
    expect(find.byKey(const Key('dateField')), findsNothing);
  });

  testWidgets('Bestehende Zusatz-Einheit auf einen anderen Tag verschieben', (
    tester,
  ) async {
    final repository = await pumpApp(
      tester,
      withPlan: false,
      activities: <Map<String, dynamic>>[
        activityJson(
          id: 'frei-1',
          planId: null,
          planRevision: null,
          plannedSessionId: null,
          sport: 'run',
          startedAt: '2026-11-23T18:05:00+01:00',
          elapsed: 1800,
        ),
      ],
    );
    final before = DateTime.parse(
      repository.state.activities.single.startedAt,
    ).toLocal();

    await tester.tap(find.text('Laufen'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dateField')), findsOneWidget);

    await pickDay(tester, '10');
    await tester.tap(find.byKey(const Key('saveButton')));
    await tester.pumpAndSettle();

    final moved = DateTime.parse(
      repository.state.activities.single.startedAt,
    ).toLocal();
    expect(
      DateTime(moved.year, moved.month, moved.day),
      DateTime(2026, 11, 10),
    );
    // Nur das Datum ändert sich, die Uhrzeit bleibt erhalten.
    expect(moved.hour, before.hour);
    expect(moved.minute, before.minute);
    expect(moved.second, before.second);

    expect(repository.todayUnplannedActivities, isEmpty);
    expect(
      repository.unplannedActivitiesForDate(DateTime(2026, 11, 10)),
      hasLength(1),
    );
  });

  testWidgets('sehr alte Zusatz-Einheit lässt sich öffnen', (tester) async {
    final repository = await pumpApp(
      tester,
      withPlan: false,
      activities: <Map<String, dynamic>>[
        activityJson(
          id: 'alt-1',
          planId: null,
          planRevision: null,
          plannedSessionId: null,
          sport: 'run',
          startedAt: '2020-05-04T18:00:00+02:00',
          elapsed: 1800,
        ),
      ],
    );
    final oldDay = DateTime.parse(
      repository.state.activities.single.startedAt,
    ).toLocal();
    final oldHeader = '${formatDateGerman(oldDay)} · Zusätzliche Einheit';

    // Im Verlauf („Alles“) liegt die Einheit weit vor dem erlaubten
    // Picker-Fenster (heute − 2 Jahre), muss aber editierbar bleiben.
    await tester.tap(find.text('Verlauf'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alles'));
    await tester.pumpAndSettle();

    expect(find.text('Laufen'), findsOneWidget);
    await tester.tap(find.text('Laufen'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dateField')), findsOneWidget);
    expect(find.text(oldHeader), findsOneWidget);

    await tester.tap(find.byKey(const Key('dateField')));
    await tester.pumpAndSettle();

    // Das Öffnen darf keine Assertion (initialDate < firstDate) auslösen.
    expect(tester.takeException(), isNull);
    expect(find.text('Datum wählen'), findsOneWidget);

    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();

    expect(find.text('Datum wählen'), findsNothing);
    // Abbrechen lässt das Datum unverändert.
    expect(find.text(oldHeader), findsOneWidget);
  });
}
