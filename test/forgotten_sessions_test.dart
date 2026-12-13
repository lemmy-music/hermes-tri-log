import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tri_log/main.dart';
import 'package:tri_log/models/models.dart';
import 'package:tri_log/state/app_repository.dart';

import 'fixtures.dart';

/// Vergessene Einheiten: rotes Ausrufezeichen im Tageskopf und Badge an der
/// Verlauf-Registerkarte.
void main() {
  final today = DateTime(2026, 11, 23, 9, 15);
  const forgottenIso = '2026-11-20';

  Future<AppRepository> pumpApp(WidgetTester tester) async {
    // Genug Platz, damit auch der vergangene Tag ohne Scrollen gebaut wird.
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
        documentJson(
          plans: <Map<String, dynamic>>[
            planJson(
              sessions: <Map<String, dynamic>>[
                sessionJson(id: 's1', date: forgottenIso),
                sessionJson(id: 's2', date: '2026-11-23', sport: 'run'),
              ],
            ),
          ],
        ),
      ),
    );
    await repository.flush();

    await tester.pumpWidget(TriLogApp(repository: repository));
    await tester.pumpAndSettle();
    return repository;
  }

  Future<void> openHistoryTab(WidgetTester tester) async {
    await tester.tap(find.text('Verlauf'));
    await tester.pumpAndSettle();
  }

  /// Alle Badges der Navigation (nur eines ist je Destination gebaut).
  Iterable<Badge> navBadges(WidgetTester tester) =>
      tester.widgetList<Badge>(find.byType(Badge));

  testWidgets('vergangene Einheit ohne Eintrag: Marker + Nav-Badge', (
    tester,
  ) async {
    await pumpApp(tester);

    // Badge an der Verlauf-Registerkarte ist schon im Heute-Tab sichtbar.
    expect(navBadges(tester), isNotEmpty);
    expect(navBadges(tester).every((badge) => badge.isLabelVisible), isTrue);

    await openHistoryTab(tester);

    final marker = find.byKey(
      const ValueKey<String>('history-forgot-$forgottenIso'),
    );
    expect(marker, findsOneWidget);
    final tooltip = tester.widget<Tooltip>(
      find.ancestor(of: marker, matching: find.byType(Tooltip)),
    );
    expect(tooltip.message, 'Einheit ohne Eintrag');

    // Der heutige Tag ist noch nicht „vergessen“.
    expect(
      find.byKey(const ValueKey<String>('history-forgot-2026-11-23')),
      findsNothing,
    );
    expect(navBadges(tester).every((badge) => badge.isLabelVisible), isTrue);
  });

  testWidgets('„Ausgelassen“ eintragen entfernt Marker und Badge', (
    tester,
  ) async {
    final repository = await pumpApp(tester);
    await openHistoryTab(tester);

    expect(
      find.byKey(const ValueKey<String>('history-forgot-$forgottenIso')),
      findsOneWidget,
    );

    final plan = repository.state.latestPlans.first;
    final session = plan.sessions.firstWhere((s) => s.id == 's1');
    repository.saveActivityForSession(
      plan: plan,
      session: session,
      status: ActivityStatus.skipped,
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('history-forgot-$forgottenIso')),
      findsNothing,
    );
    expect(navBadges(tester).every((badge) => !badge.isLabelVisible), isTrue);
  });
}
