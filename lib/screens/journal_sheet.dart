import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../state/app_repository.dart';
import '../utils/formats.dart';

/// Öffnet das Bottom Sheet „Tagesnotiz“ (heute) bzw. „Tagebucheintrag“.
///
/// [entry] gesetzt → bestehenden Eintrag bearbeiten (Zeitstempel bleibt).
/// `null` → neuer Eintrag mit dem aktuellen Zeitpunkt.
Future<void> showJournalEntrySheet(
  BuildContext context, {
  JournalEntry? entry,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => JournalEntrySheet(entry: entry),
  );
}

/// Sheet für freie Tagebucheinträge: ein Gesamtbefinden-Slider 0–100
/// (bewusst optional, Start „nicht angegeben“) und ein mehrzeiliges Textfeld.
///
/// Keine Pflichtfelder, Rückmeldung IM Sheet, Sheet bleibt nach dem Speichern
/// offen. Ein Speichervorgang schreibt genau einen Eintrag. Für den heutigen
/// Tag lässt sich die Tagesnotiz zusätzlich abschließen (und wieder öffnen);
/// Text und Slider bleiben dabei immer editierbar.
class JournalEntrySheet extends StatefulWidget {
  const JournalEntrySheet({super.key, this.entry});

  final JournalEntry? entry;

  @override
  State<JournalEntrySheet> createState() => _JournalEntrySheetState();
}

class _JournalEntrySheetState extends State<JournalEntrySheet> {
  late final AppRepository _repository;
  final TextEditingController _text = TextEditingController();
  final FocusNode _textFocus = FocusNode();

  /// `null` = nicht angegeben (NICHT 0).
  int? _feeling;
  JournalEntry? _saved;
  String? _feedback;

  /// Kalendertag, den der Editor gerade beschreibt.
  late DateTime _date;

  DateTime get _today {
    final now = _repository.now;
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void initState() {
    super.initState();
    _repository = context.read<AppRepository>();
    _saved = widget.entry;
    _feeling = _saved?.overallFeeling;
    _text.text = _saved?.text ?? '';
    final reference = DateTime.tryParse(_saved?.timestamp ?? '')?.toLocal();
    _date = reference == null
        ? _today
        : DateTime(reference.year, reference.month, reference.day);
    _textFocus.addListener(_onTextFieldFocusChanged);
  }

  @override
  void dispose() {
    _textFocus.removeListener(_onTextFieldFocusChanged);
    _textFocus.dispose();
    _text.dispose();
    super.dispose();
  }

  /// Sorgt dafür, dass das Textfeld beim Fokussieren sichtbar wird (die
  /// eingeblendete Tastatur verkleinert den Sheet-Bereich).
  void _onTextFieldFocusChanged() {
    if (!_textFocus.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final fieldContext = _textFocus.context;
      if (fieldContext == null) return;
      Scrollable.ensureVisible(
        fieldContext,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
    });
  }

  // ─── Zustand ───────────────────────────────────────────────────────────────

  /// Eintrag gehört zu heute.
  bool get _isToday => _sameDay(_date, _today);

  /// Ungespeicherte Änderungen im Editor?
  bool get _hasUnsavedChanges =>
      _text.text.trim() != (_saved?.text ?? '') ||
      _feeling != _saved?.overallFeeling;

  /// „Tagesnotiz“ für heute, sonst „Tagebucheintrag“.
  String get _title => _isToday ? 'Tagesnotiz' : 'Tagebucheintrag';

  /// Baut den Eintrag aus dem aktuellen Editorstand.
  ///
  /// [finalizedAt] setzt den Abschluss neu; mit [keepFinalized] bleibt der
  /// bisherige Abschluss-Zeitpunkt unangetastet (normales Speichern eines
  /// abgeschlossenen Eintrags). Die Uhrzeit kommt vom bestehenden Eintrag,
  /// neue Einträge übernehmen die aktuelle Uhrzeit.
  JournalEntry _buildEntry({String? finalizedAt, bool keepFinalized = false}) {
    final now = _repository.now;
    final savedLocal = DateTime.tryParse(_saved?.timestamp ?? '')?.toLocal();
    final time = savedLocal ?? now;
    // Unveränderter Tag: den gespeicherten Zeitstempel exakt übernehmen.
    // Verschobener Tag: nur das Kalenderdatum ersetzen, Uhrzeit bleibt.
    final timestamp = savedLocal != null && _sameDay(_date, savedLocal)
        ? _saved!.timestamp
        : isoWithOffset(
            DateTime(
              _date.year,
              _date.month,
              _date.day,
              time.hour,
              time.minute,
              time.second,
            ),
          );
    final text = _text.text.trim();
    return JournalEntry(
      id: _saved?.id ?? _repository.nextJournalEntryId(),
      timestamp: timestamp,
      updatedAt: isoWithOffset(now),
      finalizedAt: keepFinalized ? _saved?.finalizedAt : finalizedAt,
      finalizedAutomatically: keepFinalized
          ? (_saved?.finalizedAutomatically ?? false)
          : false,
      overallFeeling: _feeling,
      text: text.isEmpty ? null : text,
    );
  }

  /// Datumsauswahl im Kopf; ein Tageswechsel lädt den vorhandenen Eintrag des
  /// Ziels oder startet dort einen neuen.
  Future<void> _pickDate() async {
    final today = _today;
    final earliest = DateTime(today.year - 2, today.month, today.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      // Ältere Einträge (Import) dürfen ihr Datum behalten.
      firstDate: _date.isBefore(earliest) ? _date : earliest,
      lastDate: today,
      helpText: 'Datum wählen',
      confirmText: 'Übernehmen',
      cancelText: 'Abbrechen',
    );
    if (!mounted || picked == null) return;
    final target = DateTime(picked.year, picked.month, picked.day);
    if (_sameDay(target, _date)) return;

    // Kein stiller Datenverlust beim Tageswechsel.
    if (_hasUnsavedChanges) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Tag wechseln?'),
          content: const Text(
            'Der aktuelle Eintrag hat ungespeicherte Änderungen. Trotzdem '
            'wechseln?',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Wechseln'),
            ),
          ],
        ),
      );
      if (!mounted || proceed != true) return;
    }
    _switchToDate(target);
  }

  /// Übernimmt den gewählten Kalendertag in den Editor.
  ///
  /// Es gibt pro Tag genau einen Eintrag: Ein vorhandener Eintrag am Zieltag
  /// wird geladen. Ein neuer Editor beginnt am Zieltag leer; ein bereits
  /// geladener Eintrag wandert mit Inhalt und Uhrzeit auf den neuen Tag.
  void _switchToDate(DateTime target) {
    final existing = _repository.latestJournalEntryForDate(target);
    setState(() {
      _date = target;
      if (existing != null && existing.id != _saved?.id) {
        _saved = existing;
        _feeling = existing.overallFeeling;
        _text.text = existing.text ?? '';
        _feedback = 'Eintrag vom ${formatDateGerman(target)} geladen';
      } else if (existing == null && _saved == null) {
        _feeling = null;
        _text.clear();
        _feedback = 'Neuer Eintrag für ${formatDateGerman(target)}';
      }
    });
  }

  // ─── Aktionen ──────────────────────────────────────────────────────────────

  void _save() {
    final stored = _repository.saveJournalEntry(
      _buildEntry(keepFinalized: true),
    );
    final feelingLabel = formatPercent(stored.overallFeeling);
    final dateSuffix = _isToday ? '' : ' · ${formatDateGerman(_date)}';
    // Tastatur schließen: danach ist das ganze Sheet inkl. Feedback sichtbar.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saved = stored;
      _feedback =
          (feelingLabel == '–'
              ? 'Gespeichert · Gesamtbefinden nicht angegeben'
              : 'Gespeichert · Gesamtbefinden $feelingLabel') +
          dateSuffix;
    });
  }

  /// „Tag abschließen“: speichert den aktuellen Stand und setzt `finalized_at`.
  void _finalize() {
    final stored = _repository.finalizeJournalEntry(_buildEntry());
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saved = stored;
      _feedback = 'Tag abgeschlossen um ${formatTime(stored.finalizedLocal!)}';
    });
  }

  /// „Wieder öffnen“: `finalized_at` zurück auf `null`, Eintrag bleibt.
  void _reopen() {
    final stored = _repository.reopenJournalEntry(_buildEntry());
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saved = stored;
      _feedback = 'Wieder geöffnet – der Eintrag bleibt als Entwurf erhalten.';
    });
  }

  Future<void> _delete() async {
    final saved = _saved;
    if (saved == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Tagebucheintrag löschen?'),
        content: const Text(
          'Der Eintrag mit Gesamtbefinden und Text wird unwiderruflich '
          'entfernt.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    _repository.deleteJournalEntry(saved.id);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saved = null;
      _feeling = null;
      _text.clear();
      _feedback = 'Gelöscht';
    });
  }

  // ─── Aufbau ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Bildschirmtastatur offen (v. a. Mobile Web): dann alles Nicht-Notwendige
    // ausblenden, damit das Textfeld den freien Platz bekommt.
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final referenceTime = DateTime.tryParse(_saved?.timestamp ?? '')?.toLocal();
    final subtitle =
        '${formatDateGerman(_date)} · '
        '${formatTime(referenceTime ?? _repository.now)}';
    final finalized = _saved?.finalizedLocal;
    final lastChanged = _saved?.lastChangedLocal;
    final autoFinalizedHint =
        (_saved?.isAutomaticallyFinalized ?? false) && finalized != null
        ? 'automatisch abgeschlossen um ${formatTime(finalized)}'
        : null;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.92,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(_title, style: theme.textTheme.titleLarge),
                        Tooltip(
                          message: 'Datum ändern',
                          child: InkWell(
                            key: const Key('journalDateField'),
                            borderRadius: BorderRadius.circular(4),
                            onTap: _pickDate,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Flexible(
                                    child: Text(
                                      subtitle,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.calendar_today_outlined,
                                    size: 14,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        // Dezent im Kopf: der Abschluss kam von der App, nicht
                        // vom Athleten – und lässt sich hier zurücknehmen.
                        if (autoFinalizedHint != null)
                          Text(
                            autoFinalizedHint,
                            key: const Key('journalAutoFinalizedHint'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Schließen',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (!keyboardOpen) ...<Widget>[
                      _FeelingField(
                        value: _feeling,
                        onChanged: (value) => setState(() => _feeling = value),
                      ),
                      const SizedBox(height: 8),
                    ],
                    TextField(
                      key: const Key('journalTextField'),
                      controller: _text,
                      focusNode: _textFocus,
                      minLines: 3,
                      maxLines: 8,
                      textInputAction: TextInputAction.newline,
                      decoration: const InputDecoration(
                        labelText: 'Notiz (optional)',
                        hintText:
                            'Gefühl, Schlaf, Beschwerden – frei formuliert.',
                        alignLabelWithHint: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (!keyboardOpen) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                        'Den Tag über ergänzen und speichern; abends als '
                        'Tagesnotiz abschließen. Einträge werden mit exportiert '
                        'und stehen dem Coach als Kontext zur Verfügung.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (finalized != null) ...<Widget>[
                        const SizedBox(height: 10),
                        Container(
                          key: const Key('journalFinalizedNotice'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                Icons.task_alt,
                                size: 18,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Abgeschlossen um ${formatTime(finalized)}'
                                  '${lastChanged != null && !_sameMinute(lastChanged, finalized) ? ' · zuletzt geändert ${formatTime(lastChanged)}' : ''}',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            // Abschließen ist für jeden Entwurf möglich (auch rückdatiert);
            // abgeschlossene Einträge lassen sich immer wieder öffnen.
            if (!keyboardOpen)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                child: finalized == null
                    ? OutlinedButton.icon(
                        key: const Key('journalFinalizeButton'),
                        onPressed: _finalize,
                        icon: const Icon(Icons.task_alt),
                        label: const Text('Tag abschließen'),
                      )
                    : OutlinedButton.icon(
                        key: const Key('journalReopenButton'),
                        onPressed: _reopen,
                        icon: const Icon(Icons.lock_open),
                        label: const Text('Wieder öffnen'),
                      ),
              ),
            if (!keyboardOpen && _feedback != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Container(
                  key: const Key('journalFeedback'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        Icons.check_circle_outline,
                        size: 18,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _feedback!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: <Widget>[
                  if (_saved != null)
                    TextButton.icon(
                      key: const Key('journalDeleteButton'),
                      onPressed: _delete,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Löschen'),
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                      ),
                    ),
                  const Spacer(),
                  TextButton(
                    key: const Key('journalDoneButton'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Fertig'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const Key('journalSaveButton'),
                    onPressed: _save,
                    icon: const Icon(Icons.check),
                    label: const Text('Speichern'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

bool _sameMinute(DateTime a, DateTime b) =>
    a.year == b.year &&
    a.month == b.month &&
    a.day == b.day &&
    a.hour == b.hour &&
    a.minute == b.minute;

/// Gesamtbefinden-Slider 0–100. Start bewusst ohne Wert („nicht angegeben“);
/// erstes Verschieben setzt einen Wert, „Zurücksetzen“ entfernt ihn wieder.
class _FeelingField extends StatelessWidget {
  const _FeelingField({required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text('Gesamtbefinden', style: theme.textTheme.labelLarge),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value == null ? 'nicht angegeben' : formatPercent(value),
                key: const Key('journalFeelingValue'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: value == null
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.primary,
                  fontWeight: value == null ? null : FontWeight.w600,
                ),
              ),
            ),
            if (value != null)
              TextButton(
                key: const Key('journalResetFeeling'),
                onPressed: () => onChanged(null),
                child: const Text('Zurücksetzen'),
              ),
          ],
        ),
        Slider(
          key: const Key('journalFeelingSlider'),
          min: 0,
          max: 100,
          divisions: 20,
          value: (value ?? 50).toDouble(),
          label: value == null ? '' : formatPercent(value),
          onChanged: (next) => onChanged(next.round()),
        ),
        Text(
          '0 % = sehr schlecht … 100 % = sehr gut',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
