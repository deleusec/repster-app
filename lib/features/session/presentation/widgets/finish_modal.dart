import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:repster/core/theme/app_colors.dart';
import 'package:repster/core/units/weight_unit_scope.dart';
import 'package:repster/features/session/domain/template_merge.dart';
import 'package:repster/i18n/translations.g.dart';
import 'package:repster/shared/util/format.dart';
import 'package:repster/shared/widgets/app_drawer_sheet.dart';
import 'package:repster/shared/widgets/app_loading.dart';

/// An incomplete exercise listed in the finish modal.
class IncompleteExercise {
  const IncompleteExercise({
    required this.name,
    required this.completed,
    required this.total,
  });

  final String name;
  final int completed;
  final int total;
}

/// Session finish modal: summary (sets + tonnage), warning for uncompleted
/// sets, the template changes flagged during the session (with a switch to
/// drop them), notes and confirmation. [onConfirm] performs the save; the
/// modal shows a spinner then closes if it succeeds.
Future<void> showFinishSheet(
  BuildContext context, {
  required double tonnage,
  required int completedSets,
  required int totalSets,
  required List<IncompleteExercise> incomplete,
  required String templateName,
  required List<TemplateChange> templateChanges,
  required Future<bool> Function(String notes, {required bool updateTemplate})
  onConfirm,
}) {
  return showGlassSheet<void>(
    context,
    builder: (_) => _FinishSheet(
      tonnage: tonnage,
      completedSets: completedSets,
      totalSets: totalSets,
      incomplete: incomplete,
      templateName: templateName,
      templateChanges: templateChanges,
      onConfirm: onConfirm,
    ),
  );
}

class _FinishSheet extends StatefulWidget {
  const _FinishSheet({
    required this.tonnage,
    required this.completedSets,
    required this.totalSets,
    required this.incomplete,
    required this.templateName,
    required this.templateChanges,
    required this.onConfirm,
  });

  final double tonnage;
  final int completedSets;
  final int totalSets;
  final List<IncompleteExercise> incomplete;
  final String templateName;
  final List<TemplateChange> templateChanges;
  final Future<bool> Function(String notes, {required bool updateTemplate})
  onConfirm;

  @override
  State<_FinishSheet> createState() => _FinishSheetState();
}

class _FinishSheetState extends State<_FinishSheet> {
  final _notes = TextEditingController();
  bool _saving = false;

  /// On by default: every listed change was flagged on purpose during the
  /// session. The switch is the last chance to back out.
  bool _updateTemplate = true;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    setState(() => _saving = true);
    final ok = await widget.onConfirm(
      _notes.text,
      updateTemplate: _updateTemplate && widget.templateChanges.isNotEmpty,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onSurface = scheme.onSurface;
    final totalMissing = widget.incomplete.fold<int>(
      0,
      (sum, e) => sum + (e.total - e.completed),
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 8, bottom: 4),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: onSurface.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.session.finish.title,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: t.session.finish.summaryReps(
                            completed: widget.completedSets,
                            total: widget.totalSets,
                          ),
                        ),
                        TextSpan(
                          text: formatTonnage(
                            widget.tonnage,
                            context.weightUnit,
                          ),
                          style: TextStyle(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextSpan(text: t.session.finish.summaryTonnageSuffix),
                      ],
                    ),
                    style: TextStyle(
                      fontSize: 13,
                      color: onSurface.withValues(alpha: 0.55),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.incomplete.isNotEmpty) ...[
                    _IncompleteWarning(
                      totalMissing: totalMissing,
                      items: widget.incomplete,
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (widget.templateChanges.isNotEmpty) ...[
                    _TemplateChangesPanel(
                      templateName: widget.templateName,
                      changes: widget.templateChanges,
                      enabled: _updateTemplate,
                      onChanged: _saving
                          ? null
                          : (v) => setState(() => _updateTemplate = v),
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextField(
                    controller: _notes,
                    minLines: 3,
                    maxLines: 4,
                    decoration: InputDecoration(
                      hintText: t.session.finish.notesHint,
                      filled: true,
                      fillColor: onSurface.withValues(alpha: 0.05),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.xl),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _GhostButton(
                          label: t.session.continueLabel,
                          onTap: _saving
                              ? null
                              : () => Navigator.of(context).pop(),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: _saving ? null : _confirm,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.xl),
                            ),
                          ),
                          child: _saving
                              ? const AppSpinner(size: 18, color: Colors.white)
                              : Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(LucideIcons.flag, size: 16),
                                    const SizedBox(width: 8),
                                    Text(
                                      t.session.finish.confirm,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    ],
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

class _IncompleteWarning extends StatelessWidget {
  const _IncompleteWarning({required this.totalMissing, required this.items});

  final int totalMissing;
  final List<IncompleteExercise> items;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    const amber = AppColors.accentAmber;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: amber.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: amber.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.triangleAlert, size: 14, color: amber),
              const SizedBox(width: 8),
              Text(
                t.session.finish.unvalidatedSets(n: totalMissing),
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.5,
                  color: amber,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 176),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (final ex in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              ex.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: onSurface.withValues(alpha: 0.75),
                              ),
                            ),
                          ),
                          Text(
                            '${ex.completed}/${ex.total}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: amber.withValues(alpha: 0.9),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            t.session.finish.incompleteHint,
            style: TextStyle(
              fontSize: 11,
              height: 1.3,
              color: onSurface.withValues(alpha: 0.45),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Template update" panel: the flagged changes, and a switch to keep the
/// template untouched after all.
class _TemplateChangesPanel extends StatelessWidget {
  const _TemplateChangesPanel({
    required this.templateName,
    required this.changes,
    required this.enabled,
    required this.onChanged,
  });

  final String templateName;
  final List<TemplateChange> changes;
  final bool enabled;
  final ValueChanged<bool>? onChanged;

  String _label(TemplateChange c) => switch (c.kind) {
    TemplateChangeKind.added => t.session.finish.changeAdded(name: c.name),
    TemplateChangeKind.modified => t.session.finish.changeModified(
      name: c.name,
    ),
    TemplateChangeKind.removed => t.session.finish.changeRemoved(name: c.name),
  };

  IconData _icon(TemplateChange c) => switch (c.kind) {
    TemplateChangeKind.added => LucideIcons.plus,
    TemplateChangeKind.modified => LucideIcons.pencil,
    TemplateChangeKind.removed => LucideIcons.minus,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onSurface = scheme.onSurface;
    final accent = enabled ? scheme.glow : onSurface.withValues(alpha: 0.4);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: enabled ? 0.08 : 0.04),
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: accent.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.bookmarkCheck, size: 14, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t.session.finish.templateLabel,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.5,
                    color: accent,
                  ),
                ),
              ),
              Switch.adaptive(
                value: enabled,
                onChanged: onChanged,
                activeTrackColor: scheme.glow,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            t.session.finish.templateToggle(name: templateName),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: onSurface.withValues(alpha: enabled ? 0.9 : 0.5),
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 132),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (final c in changes)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Icon(
                            _icon(c),
                            size: 12,
                            color: onSurface.withValues(
                              alpha: enabled ? 0.6 : 0.35,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _label(c),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: onSurface.withValues(
                                  alpha: enabled ? 0.75 : 0.45,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            t.session.finish.templateHint,
            style: TextStyle(
              fontSize: 11,
              height: 1.3,
              color: onSurface.withValues(alpha: 0.45),
            ),
          ),
        ],
      ),
    );
  }
}

class _GhostButton extends StatelessWidget {
  const _GhostButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Material(
      color: onSurface.withValues(alpha: 0.05),
      borderRadius: BorderRadius.circular(AppRadius.xl),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: onSurface.withValues(alpha: 0.8),
            ),
          ),
        ),
      ),
    );
  }
}
