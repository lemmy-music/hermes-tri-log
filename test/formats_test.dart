import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tri_log/models/models.dart';
import 'package:tri_log/utils/formats.dart';
import 'package:tri_log/utils/ids.dart';

void main() {
  group('Datum', () {
    test('formatiert deutsch mit Wochentag', () {
      expect(formatDateGerman(DateTime(2026, 11, 16)), 'Mo, 16.11.2026');
      expect(formatDateNumeric(DateTime(2026, 1, 5)), '05.01.2026');
      expect(formatDateIso(DateTime(2026, 1, 5)), '2026-01-05');
    });

    test('parst nur echte YYYY-MM-DD-Daten', () {
      expect(parseIsoDate('2026-11-16'), DateTime(2026, 11, 16));
      expect(parseIsoDate('2026-02-31'), isNull);
      expect(parseIsoDate('16.11.2026'), isNull);
      expect(parseIsoDate('2026-11-16T10:00:00Z'), isNull);
      expect(parseIsoDate(null), isNull);
    });

    test('berechnet ISO-Kalenderwoche und Wochenstart', () {
      expect(startOfWeek(DateTime(2026, 11, 19)), DateTime(2026, 11, 16));
      expect(isoWeekNumber(DateTime(2026, 11, 16)), 47);
      expect(isoWeekNumber(DateTime(2026, 11, 23)), 48);
      // Jahreswechsel: 2027-01-01 gehört zur KW 53 von 2026.
      expect(isoWeekNumber(DateTime(2027, 1, 1)), 53);
    });
  });

  group('Dauer und Distanz', () {
    test('Minuten ganzzahlig, sonst eine Dezimale', () {
      expect(formatMinutes(2700), '45');
      expect(formatMinutes(0), '0');
      expect(formatMinutes(5850), '97,5');
      expect(formatMinutes(90), '1,5');
      expect(formatMinutes(null), '–');
      expect(formatMinutesWithUnit(2820), '47 min');
      expect(formatMinutesWithUnit(null), '–');
    });

    test('Kilometer mit deutschem Komma', () {
      expect(formatDistanceKm(1800), '1,8 km');
      expect(formatDistanceKm(10000), '10 km');
      expect(formatDistanceKm(0), '0 km');
      expect(formatDistanceKm(null), '–');
    });

    test('Prozentwerte', () {
      expect(formatPercent(70), '70 %');
      expect(formatPercent(null), '–');
    });
  });

  group('Eingaben, Abweichung und Sport-Namen', () {
    test('Minuten-Parsing mit deutschem Komma und Punkt', () {
      expect(parseMinutesToSeconds('35,5'), 2130);
      expect(parseMinutesToSeconds('35.5'), 2130);
      expect(parseMinutesToSeconds(' 35 '), 2100);
      expect(parseMinutesToSeconds('0,5'), 30);
      expect(parseMinutesToSeconds(''), isNull);
      expect(parseMinutesToSeconds('   '), isNull);
      expect(parseMinutesToSeconds(null), isNull);
      expect(parseMinutesToSeconds('abc'), isNull);
      expect(parseMinutesToSeconds('-5'), isNull);
    });

    test('Minuten-Text für Eingabefelder', () {
      expect(minutesInputText(2700), '45');
      expect(minutesInputText(2130), '35,5');
      expect(minutesInputText(0), '0');
      expect(minutesInputText(null), '');
    });

    test('Kilometer-Parsing und -Text', () {
      expect(parseKilometersToMeters('1,8'), 1800);
      expect(parseKilometersToMeters('1.85'), closeTo(1850, 0.0001));
      expect(parseKilometersToMeters(''), isNull);
      expect(parseKilometersToMeters('x'), isNull);
      expect(kilometersInputText(1800), '1,8');
      expect(kilometersInputText(1850), '1,85');
      expect(kilometersInputText(10000), '10');
      expect(kilometersInputText(0), '0');
      expect(kilometersInputText(null), '');
    });

    test('durationDeltaLabel inkl. null-Grenzfällen', () {
      expect(durationDeltaLabel(2700, 1800), '15 min kürzer');
      expect(durationDeltaLabel(2700, 3000), '5 min länger');
      expect(durationDeltaLabel(2700, 2700), 'wie geplant');
      expect(durationDeltaLabel(2700, 2730), '0,5 min länger');
      expect(durationDeltaLabel(2700, 0), '45 min kürzer');
      expect(durationDeltaLabel(null, 3000), isNull);
      expect(durationDeltaLabel(2700, null), isNull);
      expect(durationDeltaLabel(null, null), isNull);
    });

    test('Sport-Anzeigenamen kommen aus einer Quelle', () {
      expect(Sport.values.map((sport) => sport.labelDe).toList(), <String>[
        'Schwimmen',
        'Rad',
        'Laufen',
        'Kraft',
        'Sonstiges',
      ]);
      expect(sportLabelFromWireName('bike'), 'Rad');
      expect(sportLabelFromWireName('strength'), 'Kraft');
      expect(sportLabelFromWireName('rowing'), 'rowing');
      expect(sportLabelFromWireName(null), '');
    });
  });

  group('ISO-Zeitstempel', () {
    test('enthält einen expliziten Offset und bleibt parsebar', () {
      final formatted = isoWithOffset(DateTime(2026, 11, 16, 20, 5, 6));
      expect(
        RegExp(
          r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}[+-]\d{2}:\d{2}$',
        ).hasMatch(formatted),
        isTrue,
      );
      expect(
        DateTime.parse(formatted).toUtc(),
        DateTime(2026, 11, 16, 20, 5, 6).toUtc(),
      );
    });
  });

  group('Pace und Geschwindigkeit', () {
    test('formatPace: 1000 m als /km, 100 m als /100 m', () {
      expect(formatPace(375, 1000), '6:15/km');
      expect(formatPace(135, 100), '2:15/100 m');
      expect(formatPace(3600, 1000), '60:00/km');
      expect(formatPace(59, 100), '0:59/100 m');
      expect(formatPace(-5, 1000), '0:00/km');
      expect(formatPaceLong(375, 1000), '6:15 min/km');
      expect(formatPaceLong(135, 100), '2:15/100 m');
    });

    test('formatSpeedKph nutzt das deutsche Dezimalkomma', () {
      expect(formatSpeedKph(22.4), '22,4 km/h');
      expect(formatSpeedKph(22), '22,0 km/h');
      expect(formatSpeedKph(0), '0,0 km/h');
    });

    test('parsePaceInput: MM:SS und Dezimalminuten', () {
      expect(parsePaceInput('2:15'), 135);
      expect(parsePaceInput('6:15'), 375);
      expect(parsePaceInput('2:5'), 125);
      expect(parsePaceInput('6,25'), 375);
      expect(parsePaceInput('6.25'), 375);
      expect(parsePaceInput('60:00'), 3600);
      expect(parsePaceInput('0,5'), 30);
    });

    test('parsePaceInput: leer, unparsbar und außerhalb der Grenzen', () {
      expect(parsePaceInput(''), isNull);
      expect(parsePaceInput('   '), isNull);
      expect(parsePaceInput(null), isNull);
      expect(parsePaceInput('abc'), isNull);
      expect(parsePaceInput('6:99'), isNull);
      expect(parsePaceInput('6:15:00'), isNull);
      expect(parsePaceInput('-5'), isNull);
      expect(parsePaceInput('0:10'), isNull);
      expect(parsePaceInput('61:00'), isNull);
    });

    test('Eingabetexte für Pace und km/h', () {
      expect(paceInputText(375), '6:15');
      expect(paceInputText(135), '2:15');
      expect(paceInputText(59), '0:59');
      expect(paceInputText(null), '');
      expect(speedInputText(22.4), '22,4');
      expect(speedInputText(null), '');
    });

    test('activityMetricLabel: Pace vor Speed vor Watt, sonst null', () {
      expect(
        activityMetricLabel(paceSeconds: 375, paceReferenceMeters: 1000),
        'Ø 6:15/km',
      );
      expect(
        activityMetricLabel(paceSeconds: 135, paceReferenceMeters: 100),
        'Ø 2:15/100 m',
      );
      expect(activityMetricLabel(speedKph: 22.4), 'Ø 22,4 km/h');
      expect(activityMetricLabel(powerWatts: 155), 'Ø 155 W');
      expect(activityMetricLabel(), isNull);
      expect(
        activityMetricLabelLong(paceSeconds: 375, paceReferenceMeters: 1000),
        'Ø 6:15 min/km',
      );
      expect(
        activityMetricLabelLong(paceSeconds: 135, paceReferenceMeters: 100),
        'Ø 2:15/100 m',
      );
      expect(activityMetricLabelLong(speedKph: 22.4), 'Ø 22,4 km/h');
      expect(activityMetricLabelLong(powerWatts: 155), 'Ø 155 W');
    });
  });

  group('Pluralformen', () {
    test('pluralEintraege: 0/1/2/5', () {
      expect(pluralEintraege(0), '0 Einträge');
      expect(pluralEintraege(1), '1 Eintrag');
      expect(pluralEintraege(2), '2 Einträge');
      expect(pluralEintraege(5), '5 Einträge');
    });

    test('pluralTage: 0/1/2/5', () {
      expect(pluralTage(0), '0 Tage');
      expect(pluralTage(1), '1 Tag');
      expect(pluralTage(2), '2 Tage');
      expect(pluralTage(5), '5 Tage');
    });

    test('pluralTageDativ (für „an …“): 0/1/2/5', () {
      expect(pluralTageDativ(0), '0 Tagen');
      expect(pluralTageDativ(1), '1 Tag');
      expect(pluralTageDativ(2), '2 Tagen');
      expect(pluralTageDativ(5), '5 Tagen');
    });

    test('weitere Nomen: Pläne, Plan-Revisionen, Sitzungen, Aktivitäten', () {
      expect(pluralPlaene(1), '1 Plan');
      expect(pluralPlaene(2), '2 Pläne');
      expect(pluralPlanRevisionen(0), '0 Plan-Revisionen');
      expect(pluralPlanRevisionen(1), '1 Plan-Revision');
      expect(pluralPlanRevisionen(5), '5 Plan-Revisionen');
      expect(pluralSitzungen(1), '1 Sitzung');
      expect(pluralSitzungen(2), '2 Sitzungen');
      expect(pluralAktivitaeten(1), '1 Aktivität');
      expect(pluralAktivitaeten(2), '2 Aktivitäten');
    });
  });

  group('Ids', () {
    test('Format <prefix>-<millis>-<4 Zeichen>', () {
      final generator = IdGenerator(
        clock: () => DateTime.fromMillisecondsSinceEpoch(1763323200000),
        random: _FixedRandom(),
      );
      final id = generator.nextActivity();
      expect(id, matches(RegExp(r'^act-1763323200000-[a-z0-9]{4}$')));
      expect(generator.nextJournalEntry(), startsWith('jnl-1763323200000-'));
    });
  });
}

class _FixedRandom implements Random {
  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => 0;
}
