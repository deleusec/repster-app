import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:repster/core/logging/app_logger.dart';
import 'package:repster/features/dashboard/application/dashboard_controller.dart';
import 'package:repster/features/history/application/history_controller.dart';
import 'package:repster/features/session/application/live_session_state.dart';
import 'package:repster/features/session/data/sessions_repository.dart';
import 'package:repster/features/session/domain/exercise_history.dart';
import 'package:repster/features/session/domain/last_perf.dart';
import 'package:repster/features/session/domain/template_merge.dart';
import 'package:repster/features/session/domain/workout_exercise.dart';
import 'package:repster/features/session/domain/workout_session.dart';
import 'package:repster/features/session/domain/workout_set.dart';
import 'package:repster/features/stats/application/stats_controller.dart';
import 'package:repster/features/templates/application/templates_controller.dart';
import 'package:repster/features/templates/data/templates_repository.dart';
import 'package:repster/i18n/translations.g.dart';
import 'package:uuid/uuid.dart';

/// Controller for a live session. All mutations stay in memory; a debounced
/// snapshot is persisted to Supabase to allow resuming.
class LiveSessionController extends AutoDisposeNotifier<LiveSessionState> {
  static const _uuid = Uuid();
  static const _syncDebounce = Duration(seconds: 3);
  Timer? _syncTimer;

  SessionsRepository get _repo => ref.read(sessionsRepositoryProvider);

  @override
  LiveSessionState build() {
    ref.onDispose(() => _syncTimer?.cancel());
    return LiveSessionState.empty;
  }

  // ── Entry: start or resume ────────────────────────────────────────────────

  /// Screen entry point: resumes the in-progress session if [resume] and a
  /// snapshot exists, otherwise starts a fresh session from the template.
  Future<void> enter(String templateId, {required bool resume}) async {
    if (state.status == LiveSessionStatus.running ||
        state.status == LiveSessionStatus.loading) {
      return;
    }
    state = state.copyWith(status: LiveSessionStatus.loading, error: null);
    if (resume) {
      final ok = await _tryResume();
      if (ok) return;
    }
    await _startFromTemplate(templateId);
  }

  Future<bool> _tryResume() async {
    try {
      final snap = await _repo.fetchInProgressSnapshot();
      if (snap == null) return false;
      final s = snap.snapshot;
      final sessionJson = s['session'];
      if (sessionJson is! Map) return false;
      final session = WorkoutSession.fromJson(
        Map<String, Object?>.from(sessionJson),
      );
      state = state.copyWith(
        status: LiveSessionStatus.running,
        session: session,
        currentExerciseIndex: (s['currentExerciseIndex'] as num?)?.toInt() ?? 0,
        lastPerfs: _lastPerfsFromJson(s['lastPerfs']),
        lastPerfsMeta: _lastPerfsMetaFromJson(s['lastPerfsMeta']),
        isResting: false,
        restStartedAt: null,
        restTotalSeconds: 0,
        restReturnTo: null,
        bankedSeconds: (s['bankedSeconds'] as num?)?.toInt() ?? 0,
        segmentStartedAt:
            _timestamp(s['segmentStartedAt']) ?? session.startedAt,
        // A snapshot written before this field existed still has the sync time
        // on the row, which is the last action give or take the debounce.
        lastActivityAt:
            _timestamp(s['lastActivityAt']) ??
            snap.liveUpdatedAt ??
            session.startedAt,
        removedTemplateSlots: _removedSlotsFromJson(s['removedTemplateSlots']),
      );
      return true;
    } on Object catch (e, st) {
      log.w('resume snapshot failed', error: e, stackTrace: st);
      return false;
    }
  }

  Future<void> _startFromTemplate(String templateId) async {
    try {
      final template = await ref
          .read(templatesRepositoryProvider)
          .fetchById(templateId);
      final exercises = initialExercisesFromTemplate(template);
      final sessionId = await _repo.startSession(template);
      final results = await _repo.bulkLastPerfs([
        for (final ex in exercises) LastPerfLookup.of(ex),
      ], templateId: template.id);
      final lastPerfs = {
        for (final entry in results.entries) entry.key: entry.value.perfs,
      };
      final lastPerfsMeta = {
        for (final entry in results.entries) entry.key: entry.value.meta,
      };

      final filled = [
        for (final ex in exercises) _withReferenceWeight(ex, lastPerfs),
      ];

      final startedAt = DateTime.now();
      final session = WorkoutSession(
        id: sessionId,
        templateId: template.id,
        templateName: template.name,
        startedAt: startedAt,
        duration: 0,
        exercises: filled,
        notes: '',
      );

      state = state.copyWith(
        status: LiveSessionStatus.running,
        session: session,
        currentExerciseIndex: 0,
        lastPerfs: lastPerfs,
        lastPerfsMeta: lastPerfsMeta,
        isResting: false,
        restStartedAt: null,
        restTotalSeconds: 0,
        restReturnTo: null,
        bankedSeconds: 0,
        segmentStartedAt: startedAt,
        lastActivityAt: startedAt,
        removedTemplateSlots: const {},
      );
    } on Object catch (e, st) {
      log.e('startFromTemplate failed', error: e, stackTrace: st);
      state = state.copyWith(
        status: LiveSessionStatus.idle,
        error: t.session.error.startFailed,
      );
    }
  }

  /// Starts every uncompleted set at the exercise's [referenceWeight] — one
  /// load for the whole exercise. Reps are left alone: they come from the
  /// template's target, not from what was managed last time.
  ///
  /// With [clearWhenUnknown], an exercise with no usable reference goes back
  /// to 0 instead of keeping whatever was in the sets. Only the mid-session
  /// paths want that: the sets then belong to the *previous* exercise, and
  /// 60 kg left over from a bench press is a worse start than nothing.
  WorkoutExercise _withReferenceWeight(
    WorkoutExercise ex,
    Map<String, List<LastPerf>> perfsMap, {
    bool clearWhenUnknown = false,
  }) {
    if (ex.sets.isEmpty) return ex;
    final reference = referenceWeight(perfsMap[exerciseLastPerfKey(ex)]);
    if (reference == null && !clearWhenUnknown) return ex;
    final weight = reference ?? 0;
    if (ex.sets.every((s) => s.completed || s.weight == weight)) return ex;
    return ex.copyWith(
      sets: [
        for (final s in ex.sets) s.completed ? s : s.copyWith(weight: weight),
      ],
    );
  }

  /// Re-applies the reference weight to an exercise whose identity changed
  /// mid-session (swap, variant, added exercise), once its perfs have been
  /// fetched. Without this the new exercise kept the previous one's load, or
  /// started at 0 while its history sat right above in the "last time" line.
  void applyReferenceWeight(int exIdx) {
    final session = state.session;
    if (session == null) return;
    if (exIdx < 0 || exIdx >= session.exercises.length) return;
    final ex = session.exercises[exIdx];
    final updated = _withReferenceWeight(
      ex,
      state.lastPerfs,
      clearWhenUnknown: true,
    );
    if (identical(updated, ex)) return;
    _replaceExerciseState(exIdx, updated);
  }

  // ── Navigation ─────────────────────────────────────────────────────────────

  void goToExercise(int index) {
    final session = state.session;
    if (session == null) return;
    if (index < 0 || index >= session.exercises.length) return;
    state = state.copyWith(currentExerciseIndex: index);
    _scheduleSync();
  }

  // ── Set mutations ──────────────────────────────────────────────────────────

  void updateSet(
    int exIdx,
    int setIdx, {
    int? actualReps,
    double? weight,
    int? actualSeconds,
  }) {
    _mutateSet(
      exIdx,
      setIdx,
      (s) => s.copyWith(
        actualReps: actualReps ?? s.actualReps,
        weight: weight ?? s.weight,
        actualSeconds: actualSeconds ?? s.actualSeconds,
      ),
    );
  }

  /// Completes a set. Handles superset chaining (instant jump to the next
  /// exercise in the block, otherwise rest + return to the block's first
  /// exercise).
  void completeSet(int exIdx, int setIdx) {
    final session = state.session;
    if (session == null) return;
    if (exIdx < 0 || exIdx >= session.exercises.length) return;
    final ex = session.exercises[exIdx];
    if (setIdx < 0 || setIdx >= ex.sets.length) return;

    final restTime = ex.restTime;
    final newExercises = _replaceSet(
      session.exercises,
      exIdx,
      setIdx,
      (s) => s.copyWith(completed: true),
    );
    final newSession = session.copyWith(exercises: newExercises);

    if (ex.supersetGroupId != null) {
      // List order is the block order — it is what the user sees. Reading the
      // rank off `supersetPosition` instead would trust a number that can be
      // stale (a snapshot written before the block was renormalized), and a
      // stale rank turns a mid-block exercise into the last one: rest instead
      // of chaining.
      final blockIndices = [
        for (var i = 0; i < newExercises.length; i++)
          if (newExercises[i].supersetGroupId == ex.supersetGroupId) i,
      ];
      final posInBlock = blockIndices.indexOf(exIdx);

      if (posInBlock >= 0 && posInBlock < blockIndices.length - 1) {
        // Mid-block: instant jump to the next exercise, no rest.
        state = state.copyWith(
          session: newSession,
          currentExerciseIndex: blockIndices[posInBlock + 1],
          isResting: false,
          restStartedAt: null,
          restTotalSeconds: 0,
          restReturnTo: null,
        );
        _scheduleSync();
        return;
      }
      // Last in block: rest + return to the block's first exercise.
      state = state.copyWith(
        session: newSession,
        isResting: restTime > 0,
        restStartedAt: restTime > 0 ? DateTime.now() : null,
        restTotalSeconds: restTime,
        restReturnTo: blockIndices.first,
      );
      _scheduleSync();
      return;
    }

    state = state.copyWith(
      session: newSession,
      isResting: restTime > 0,
      restStartedAt: restTime > 0 ? DateTime.now() : null,
      restTotalSeconds: restTime,
      restReturnTo: null,
    );
    _scheduleSync();
  }

  void uncompleteSet(int exIdx, int setIdx) {
    _mutateSet(exIdx, setIdx, (s) => s.copyWith(completed: false));
  }

  void addSet(int exIdx) {
    final session = state.session;
    if (session == null) return;
    if (exIdx < 0 || exIdx >= session.exercises.length) return;
    final ex = session.exercises[exIdx];
    final last = ex.sets.isNotEmpty ? ex.sets.last : null;
    final newSet = WorkoutSet(
      id: _uuid.v4(),
      setNumber: ex.sets.length + 1,
      targetReps: last?.targetReps ?? 10,
      actualReps: last?.actualReps ?? last?.targetReps ?? 10,
      weight: last?.weight ?? 0,
      completed: false,
      targetSeconds: ex.isTimeBased
          ? (last?.targetSeconds ?? kDefaultHoldSeconds)
          : null,
      actualSeconds: ex.isTimeBased ? 0 : null,
    );
    _replaceExerciseState(exIdx, ex.copyWith(sets: [...ex.sets, newSet]));
  }

  void removeSet(int exIdx, int setIdx) {
    final session = state.session;
    if (session == null) return;
    if (exIdx < 0 || exIdx >= session.exercises.length) return;
    final ex = session.exercises[exIdx];
    if (setIdx < 0 || setIdx >= ex.sets.length) return;
    if (ex.sets.length <= 1) return;
    final newSets = [...ex.sets]..removeAt(setIdx);
    for (var i = 0; i < newSets.length; i++) {
      newSets[i] = newSets[i].copyWith(setNumber: i + 1);
    }
    _replaceExerciseState(exIdx, ex.copyWith(sets: newSets));
  }

  /// Applies a weight to all uncompleted sets of the exercise.
  void setExerciseWeight(int exIdx, double weight) {
    final session = state.session;
    if (session == null) return;
    if (exIdx < 0 || exIdx >= session.exercises.length) return;
    final ex = session.exercises[exIdx];
    _replaceExerciseState(
      exIdx,
      ex.copyWith(
        sets: [
          for (final s in ex.sets) s.completed ? s : s.copyWith(weight: weight),
        ],
      ),
    );
  }

  /// Applies a target duration to all uncompleted sets (time-based).
  void setExerciseTargetSeconds(int exIdx, int seconds) {
    final session = state.session;
    if (session == null) return;
    if (exIdx < 0 || exIdx >= session.exercises.length) return;
    final safe = seconds < 1 ? 1 : seconds;
    final ex = session.exercises[exIdx];
    _replaceExerciseState(
      exIdx,
      ex.copyWith(
        sets: [
          for (final s in ex.sets)
            s.completed ? s : s.copyWith(targetSeconds: safe),
        ],
      ),
    );
  }

  // ── Reorder / add / remove exercises ───────────────────────────────────────

  void reorderExercise(int fromIdx, int toIdx) {
    final session = state.session;
    if (session == null) return;
    final list = [...session.exercises];
    if (fromIdx < 0 || fromIdx >= list.length) return;
    if (toIdx < 0 || toIdx >= list.length) return;
    final moved = list.removeAt(fromIdx);
    list.insert(toIdx, moved);
    var current = state.currentExerciseIndex;
    if (current == fromIdx) {
      current = toIdx;
    } else if (fromIdx < toIdx && current > fromIdx && current <= toIdx) {
      current--;
    } else if (fromIdx > toIdx && current >= toIdx && current < fromIdx) {
      current++;
    }
    state = state.copyWith(
      session: session.copyWith(exercises: _normalizeSupersets(list)),
      currentExerciseIndex: current,
    );
    _scheduleSync();
  }

  /// Inserts an exercise and returns the index it landed on, so the caller can
  /// keep working on it (fetching its perfs, pre-filling its weight).
  int addExercise(WorkoutExercise exercise, {int? insertAfter}) {
    final session = state.session;
    if (session == null) return -1;
    final list = [...session.exercises];
    final insertAt = (insertAfter == null || insertAfter < 0)
        ? list.length
        : (insertAfter + 1).clamp(0, list.length);
    list.insert(insertAt, exercise);
    var current = state.currentExerciseIndex;
    if (insertAt <= current) current += 1;
    state = state.copyWith(
      session: session.copyWith(exercises: list),
      currentExerciseIndex: current,
    );
    _scheduleSync();
    return insertAt;
  }

  /// Removes an exercise from the session. With [fromTemplate], its slot is
  /// also dropped from the template when the session is saved — only
  /// meaningful for an exercise that came from the template.
  void removeExercise(int exIdx, {bool fromTemplate = false}) {
    final session = state.session;
    if (session == null) return;
    final list = session.exercises;
    if (list.length <= 1) return;
    if (exIdx < 0 || exIdx >= list.length) return;
    final removed = list[exIdx];
    final next = [
      for (var i = 0; i < list.length; i++)
        if (i != exIdx) list[i],
    ];
    var current = state.currentExerciseIndex;
    if (exIdx < current) {
      current -= 1;
    } else if (exIdx == current) {
      current = current.clamp(0, next.length - 1);
    }
    final slotId = removed.slotId;
    final dropSlot =
        fromTemplate && slotId != null && removed.templateOrigin != null;
    state = state.copyWith(
      session: session.copyWith(exercises: _normalizeSupersets(next)),
      currentExerciseIndex: current,
      removedTemplateSlots: dropSlot
          ? {
              ...state.removedTemplateSlots,
              slotId: removed.originalName ?? removed.name,
            }
          : state.removedTemplateSlots,
    );
    _scheduleSync();
  }

  /// Marks (or unmarks) an exercise to be written back to the template when
  /// the session is saved.
  void setKeepInTemplate(int exIdx, {required bool value}) {
    final session = state.session;
    if (session == null) return;
    if (exIdx < 0 || exIdx >= session.exercises.length) return;
    final ex = session.exercises[exIdx];
    if (ex.keepInTemplate == value) return;
    _replaceExerciseState(exIdx, ex.copyWith(keepInTemplate: value));
  }

  /// Rewrites every superset block's metadata from the list itself: rank by
  /// list order, size by member count.
  ///
  /// Removing or moving an exercise used to leave the block describing a shape
  /// it no longer had — a rank pointing past the end, a size counting a member
  /// that had gone. That stale size is also what `saveSession` persists as
  /// `superset_with_next`, so history ended up showing a chaining that never
  /// happened.
  ///
  /// A block left with a single member stops being a superset: it is an
  /// ordinary exercise again, and rests like one.
  List<WorkoutExercise> _normalizeSupersets(List<WorkoutExercise> exercises) {
    final size = <String, int>{};
    for (final ex in exercises) {
      final group = ex.supersetGroupId;
      if (group != null) size[group] = (size[group] ?? 0) + 1;
    }
    if (size.isEmpty) return exercises;

    final rank = <String, int>{};
    return [
      for (final ex in exercises)
        if (ex.supersetGroupId case final group?)
          if (size[group]! < 2)
            ex.copyWith(
              supersetGroupId: null,
              supersetPosition: null,
              supersetSize: null,
            )
          else
            ex.copyWith(
              supersetPosition: rank[group] = (rank[group] ?? -1) + 1,
              supersetSize: size[group],
            )
        else
          ex,
    ];
  }

  /// Edits an exercise's metadata for this session only (swap).
  ///
  /// If [setsCount], [target] and [isTimeBased] are provided, the exercise
  /// format is adopted from a past exercise: the sets are rebuilt (count,
  /// target, kind). Ignored if a set is already completed.
  void updateExerciseMeta(
    int exIdx, {
    required String name,
    required int restTime,
    required String notes,
    required String tempo,
    int? setsCount,
    int? target,
    bool? isTimeBased,
    String? exerciseId,
    bool? keepInTemplate,
  }) {
    final session = state.session;
    if (session == null) return;
    if (exIdx < 0 || exIdx >= session.exercises.length) return;
    final ex = session.exercises[exIdx];
    final nameChanged = name != ex.name;

    final adoptFormat =
        setsCount != null &&
        target != null &&
        isTimeBased != null &&
        !ex.sets.any((s) => s.completed);

    List<WorkoutSet>? newSets;
    var timeBased = ex.isTimeBased;
    if (adoptFormat) {
      timeBased = isTimeBased;
      final count = setsCount.clamp(1, 20);
      final tgt = target < 1 ? 1 : target;
      newSets = [
        for (var i = 0; i < count; i++)
          WorkoutSet(
            id: _uuid.v4(),
            setNumber: i + 1,
            targetReps: timeBased ? 0 : tgt,
            actualReps: timeBased ? 0 : tgt,
            weight: 0,
            completed: false,
            targetSeconds: timeBased ? tgt : null,
            actualSeconds: timeBased ? 0 : null,
          ),
      ];
    }

    _replaceExerciseState(
      exIdx,
      ex.copyWith(
        name: name,
        exerciseId: exerciseId,
        restTime: restTime,
        notes: notes,
        tempo: tempo,
        isTimeBased: timeBased,
        sets: newSets ?? ex.sets,
        sessionModified: true,
        keepInTemplate: keepInTemplate ?? ex.keepInTemplate,
        originalName: nameChanged && ex.originalName == null
            ? ex.name
            : ex.originalName,
      ),
    );
  }

  /// Switches the exercise to another variant of its slot. Rebuilds the sets.
  /// Returns `false` (no-op) if a set is already completed.
  bool switchVariant(int exIdx, int variantIndex) {
    final session = state.session;
    if (session == null) return false;
    if (exIdx < 0 || exIdx >= session.exercises.length) return false;
    final ex = session.exercises[exIdx];
    final variants = ex.variants;
    if (variants == null ||
        variantIndex < 0 ||
        variantIndex >= variants.length) {
      return false;
    }
    if (ex.sets.any((s) => s.completed)) return false;
    if (ex.activeVariantIndex == variantIndex) return false;

    final v = variants[variantIndex];
    final isTimeBased = v.isTimeBased;
    final target = isTimeBased
        ? (v.durationSeconds ?? kDefaultHoldSeconds)
        : v.reps;
    final newSets = [
      for (var i = 0; i < v.sets; i++)
        WorkoutSet(
          id: _uuid.v4(),
          setNumber: i + 1,
          targetReps: isTimeBased ? 0 : target,
          actualReps: isTimeBased ? 0 : target,
          weight: 0,
          completed: false,
          targetSeconds: isTimeBased ? target : null,
          actualSeconds: isTimeBased ? 0 : null,
        ),
    ];
    final nameChanged = v.name != ex.name;
    _replaceExerciseState(
      exIdx,
      ex.copyWith(
        name: v.name,
        exerciseId: v.exerciseId,
        notes: v.notes,
        tempo: v.tempo,
        restTime: v.restTime,
        isTimeBased: isTimeBased,
        sets: newSets,
        activeVariantIndex: variantIndex,
        sessionModified: true,
        originalName: nameChanged && ex.originalName == null
            ? ex.name
            : ex.originalName,
      ),
    );
    return true;
  }

  /// Merges a `lastPerfs` entry (after swap / add). An empty `perfs` clears it.
  void setLastPerfsFor(String key, List<LastPerf> perfs, {LastPerfMeta? meta}) {
    final nextPerfs = {...state.lastPerfs};
    final nextMeta = {...state.lastPerfsMeta};
    if (perfs.isEmpty) {
      nextPerfs.remove(key);
      nextMeta.remove(key);
    } else {
      nextPerfs[key] = perfs;
      if (meta != null) {
        nextMeta[key] = meta;
      } else {
        nextMeta.remove(key);
      }
    }
    state = state.copyWith(lastPerfs: nextPerfs, lastPerfsMeta: nextMeta);
    _scheduleSync();
  }

  // ── Rest ───────────────────────────────────────────────────────────────────

  /// Leaves rest, landing on the exercise the block wants next.
  ///
  /// Syncs like any other mutation: it moves `currentExerciseIndex`, and a
  /// snapshot that never hears about it reopens the session on the exercise
  /// the user had already left. Cutting a rest short is also a deliberate
  /// action, so it counts as training time.
  void skipRest() {
    final target = state.restReturnTo;
    state = state.copyWith(
      isResting: false,
      restStartedAt: null,
      restTotalSeconds: 0,
      restReturnTo: null,
      currentExerciseIndex: target ?? state.currentExerciseIndex,
    );
    _scheduleSync();
  }

  /// Rest time is up: lands on the exercise the block wants next, but stays in
  /// rest so the overlay keeps counting the overrun until the user moves on.
  void endRestCountdown() {
    final target = state.restReturnTo;
    if (!state.isResting || target == null) return;
    state = state.copyWith(currentExerciseIndex: target, restReturnTo: null);
    _scheduleSync();
  }

  void extendRest(int seconds) {
    if (!state.isResting) return;
    final next = (state.restTotalSeconds + seconds).clamp(0, 24 * 3600);
    state = state.copyWith(restTotalSeconds: next);
    _scheduleSync();
  }

  // ── Finalization ───────────────────────────────────────────────────────────

  /// Saves the session. With [updateTemplate], the changes the user flagged
  /// during the session are then written to the template; a failure there is
  /// reported through `error` but does not undo the save — the session is
  /// what matters, the template can be edited by hand.
  Future<bool> endAndSave(String notes, {bool updateTemplate = false}) async {
    final session = state.session;
    if (session == null) return false;
    if (session.completedSets == 0) return false;
    // Read before the status change, so the clock cannot drift on a re-save.
    final duration = state.activeSecondsAt(DateTime.now());
    state = state.copyWith(status: LiveSessionStatus.saving, error: null);
    try {
      final finalSession = session.copyWith(
        duration: duration,
        notes: notes.trim(),
      );
      await _repo.saveSession(finalSession);
      _syncTimer?.cancel();
      // The finished session feeds history, the dashboard (recent sessions +
      // weekly stats + cleared "in progress" card) and the stats.
      _invalidateSessionDependents();
      final templateError = updateTemplate && state.templateChanges.isNotEmpty
          ? await _applyTemplateChanges(finalSession)
          : null;
      state = state.copyWith(
        status: LiveSessionStatus.finished,
        session: finalSession,
        error: templateError,
      );
      return true;
    } on Object catch (e, st) {
      log.e('saveSession failed', error: e, stackTrace: st);
      state = state.copyWith(
        status: LiveSessionStatus.running,
        error: t.session.error.saveFailed,
      );
      return false;
    }
  }

  /// Rewrites the template's slots with the session's kept changes. Returns
  /// the error message to surface, `null` on success.
  Future<String?> _applyTemplateChanges(WorkoutSession session) async {
    try {
      final templates = ref.read(templatesRepositoryProvider);
      final template = await templates.fetchById(session.templateId);
      final slots = mergeSessionIntoSlots(
        template.slots,
        session.exercises,
        removedSlotIds: state.removedTemplateSlots.keys.toSet(),
      );
      await templates.update(
        id: template.id,
        name: template.name,
        description: template.description,
        slots: slots,
        emoji: template.emoji,
      );
      // The dashboard carousel holds its own copy of the templates.
      ref
        ..invalidate(templatesControllerProvider)
        ..invalidate(dashboardControllerProvider);
      return null;
    } on Object catch (e, st) {
      log.e('applyTemplateChanges failed', error: e, stackTrace: st);
      return t.session.error.templateUpdateFailed;
    }
  }

  Future<void> discard() async {
    final session = state.session;
    _syncTimer?.cancel();
    if (session != null) {
      try {
        await _repo.discardInProgress(session.id);
        // The dashboard's "in progress" card must disappear.
        ref.invalidate(dashboardControllerProvider);
      } on Object catch (e, st) {
        log.w('discardInProgress failed', error: e, stackTrace: st);
      }
    }
    state = LiveSessionState.empty;
  }

  /// Invalidates providers derived from persisted sessions after a session has
  /// been saved.
  void _invalidateSessionDependents() {
    ref
      ..invalidate(historyControllerProvider)
      ..invalidate(dashboardControllerProvider)
      ..invalidate(statsSessionsProvider);
  }

  // ── UI reads (delegate to the repo) ────────────────────────────────────────

  /// Last perf of an exercise (refreshed on swap / variant change / add).
  /// Routed through the controller so the screen does not depend on `data/`.
  Future<ExerciseLastPerfResult?> lastPerfsForExercise({
    required String name,
    required bool isTimeBased,
    String? exerciseId,
    int? target,
  }) {
    return _repo.lastPerfsForExercise(
      name: name,
      isTimeBased: isTimeBased,
      exerciseId: exerciseId,
      target: target,
      templateId: state.session?.templateId,
    );
  }

  /// Full per-exercise history (past sessions, most recent first) for the
  /// history sheet.
  Future<List<ExerciseHistoryEntry>> exerciseHistory({
    required String name,
    String? exerciseId,
  }) => _repo.fetchExerciseHistory(name: name, exerciseId: exerciseId);

  // ── Internal helpers ───────────────────────────────────────────────────────

  void _mutateSet(
    int exIdx,
    int setIdx,
    WorkoutSet Function(WorkoutSet) transform,
  ) {
    final session = state.session;
    if (session == null) return;
    if (exIdx < 0 || exIdx >= session.exercises.length) return;
    final ex = session.exercises[exIdx];
    if (setIdx < 0 || setIdx >= ex.sets.length) return;
    state = state.copyWith(
      session: session.copyWith(
        exercises: _replaceSet(session.exercises, exIdx, setIdx, transform),
      ),
    );
    _scheduleSync();
  }

  List<WorkoutExercise> _replaceSet(
    List<WorkoutExercise> exercises,
    int exIdx,
    int setIdx,
    WorkoutSet Function(WorkoutSet) transform,
  ) {
    final ex = exercises[exIdx];
    final newSets = [...ex.sets];
    newSets[setIdx] = transform(newSets[setIdx]);
    final copy = [...exercises];
    copy[exIdx] = ex.copyWith(sets: newSets);
    return copy;
  }

  void _replaceExerciseState(int exIdx, WorkoutExercise replacement) {
    final session = state.session;
    if (session == null) return;
    final copy = [...session.exercises];
    copy[exIdx] = replacement;
    state = state.copyWith(session: session.copyWith(exercises: copy));
    _scheduleSync();
  }

  // ── Snapshot / sync ────────────────────────────────────────────────────────

  void _scheduleSync() {
    _syncTimer?.cancel();
    final session = state.session;
    if (session == null) return;
    _markActivity();
    _syncTimer = Timer(_syncDebounce, _flushSync);
  }

  /// Stamps this mutation as the session's last action. Every mutation already
  /// routes through [_scheduleSync], so that is the one place activity has to
  /// be recorded — anything worth persisting is worth counting as training.
  ///
  /// An action after an idle gap banks the segment that just ended and opens a
  /// new one, so a session picked up hours later resumes its clock instead of
  /// swallowing the gap.
  void _markActivity() {
    final now = DateTime.now();
    final last = state.lastActivityAt;
    if (state.segmentStartedAt != null &&
        last != null &&
        now.difference(last) > kIdleGap) {
      state = state.copyWith(
        bankedSeconds: state.activeSecondsAt(last),
        segmentStartedAt: now,
        lastActivityAt: now,
      );
      return;
    }
    state = state.copyWith(
      lastActivityAt: now,
      segmentStartedAt: state.segmentStartedAt ?? now,
    );
  }

  Future<void> _flushSync() async {
    final session = state.session;
    if (session == null || state.status != LiveSessionStatus.running) return;
    try {
      await _repo.syncSnapshot(session.id, _snapshotJson());
    } on Object catch (e, st) {
      log.w('syncSnapshot failed', error: e, stackTrace: st);
    }
  }

  Map<String, Object?> _snapshotJson() {
    final session = state.session!;
    return {
      'session': session.toJson(),
      'startTimestamp': session.startedAt.millisecondsSinceEpoch,
      'bankedSeconds': state.bankedSeconds,
      'segmentStartedAt': state.segmentStartedAt?.millisecondsSinceEpoch,
      'lastActivityAt': state.lastActivityAt?.millisecondsSinceEpoch,
      'currentExerciseIndex': state.currentExerciseIndex,
      'removedTemplateSlots': state.removedTemplateSlots,
      'lastPerfs': {
        for (final entry in state.lastPerfs.entries)
          entry.key: [for (final p in entry.value) p.toJson()],
      },
      'lastPerfsMeta': {
        for (final entry in state.lastPerfsMeta.entries)
          entry.key: entry.value.toJson(),
      },
    };
  }

  /// Epoch millis as written by [_snapshotJson], `null` if absent or malformed.
  DateTime? _timestamp(Object? raw) {
    if (raw is! num) return null;
    return DateTime.fromMillisecondsSinceEpoch(raw.toInt());
  }

  Map<String, String> _removedSlotsFromJson(Object? raw) {
    if (raw is! Map) return const {};
    return {
      for (final entry in raw.entries)
        if (entry.value is String) entry.key as String: entry.value as String,
    };
  }

  Map<String, List<LastPerf>> _lastPerfsFromJson(Object? raw) {
    if (raw is! Map) return const {};
    final result = <String, List<LastPerf>>{};
    raw.forEach((key, value) {
      if (value is List) {
        result[key as String] = [
          for (final item in value)
            if (item is Map) LastPerf.fromJson(Map<String, Object?>.from(item)),
        ];
      }
    });
    return result;
  }

  Map<String, LastPerfMeta> _lastPerfsMetaFromJson(Object? raw) {
    if (raw is! Map) return const {};
    final result = <String, LastPerfMeta>{};
    raw.forEach((key, value) {
      if (value is Map) {
        result[key as String] = LastPerfMeta.fromJson(
          Map<String, Object?>.from(value),
        );
      }
    });
    return result;
  }
}

final liveSessionControllerProvider =
    AutoDisposeNotifierProvider<LiveSessionController, LiveSessionState>(
      LiveSessionController.new,
    );
