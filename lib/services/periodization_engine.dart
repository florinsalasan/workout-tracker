import 'dart:math' as math;

import '../models/periodization_models.dart';
import '../models/workout_model.dart';
import '../models/workout_template_model.dart';
import 'mass_unit_conversions.dart';

/// Pure-Dart RP Hypertrophy–style autoregulated periodization engine.
///
/// Computes target sets, weight (in raw grams), reps, target RPE/RIR, and
/// human-readable rationales for a scheduled workout based on:
/// - Mesocycle week & deload status
/// - Nutrition phase (Deficit / Maintenance / Surplus)
/// - Pre-workout readiness & per-muscle soreness
/// - Previous session performance (weights, reps, set RPEs) & post-workout feedback
class PeriodizationEngine {
  static const Set<String> specificMuscleTags = {
    'Chest',
    'Back',
    'Shoulders',
    'Quads',
    'Hamstrings',
    'Glutes',
    'Calves',
    'Biceps',
    'Triceps',
    'Forearms',
    'Traps',
    'Abs',
  };

  static const Set<String> fallbackMuscleTags = {
    'Legs',
    'Arms',
    'Core',
    'Full Body',
  };

  /// Extracts a clean primary muscle group from an exercise's tag list.
  static String primaryMuscleFromTags(List<String> tags) {
    for (final tag in tags) {
      for (final specific in specificMuscleTags) {
        if (tag.toLowerCase() == specific.toLowerCase()) {
          return specific;
        }
      }
    }
    for (final tag in tags) {
      for (final fallback in fallbackMuscleTags) {
        if (tag.toLowerCase() == fallback.toLowerCase()) {
          return fallback;
        }
      }
    }
    return 'General';
  }

  /// Returns an ordered, deduplicated list of primary muscle groups trained by
  /// [exerciseNames], used to populate per-muscle pre/post check-in forms.
  static List<String> distinctMusclesForExercises(
    List<String> exerciseNames,
    Map<String, List<String>> tagsByExercise,
  ) {
    final muscles = <String>[];
    for (final name in exerciseNames) {
      final muscle = primaryMuscleFromTags(tagsByExercise[name] ?? const []);
      if (!muscles.contains(muscle)) {
        muscles.add(muscle);
      }
    }
    if (muscles.length > 1) {
      muscles.remove('General');
    }
    return muscles;
  }

  static bool isIsolation(List<String> tags) =>
      tags.any((t) => t.toLowerCase() == 'isolation');

  static bool isBodyweight(List<String> tags) =>
      tags.any((t) => t.toLowerCase() == 'bodyweight');

  /// Returns an equipment-aware minimum progression weight increment in grams.
  static double weightIncrementGrams(List<String> tags, String weightUnit) {
    final isoOrCable = isIsolation(tags) ||
        tags.any((t) => t.toLowerCase() == 'cable');
    if (weightUnit == 'kg') {
      final kgStep = isoOrCable ? 1.25 : 2.5;
      return WeightConverter.convertToGrams(kgStep, 'kg').toDouble();
    } else {
      final lbStep = isoOrCable ? 2.5 : 5.0;
      return WeightConverter.convertToGrams(lbStep, 'lbs').toDouble();
    }
  }

  /// Rounds a raw gram weight cleanly to the nearest realistic gym plate/step
  /// (2.5 lbs when using lbs, 1.25 kg when using kg).
  static double roundWeightToGymStep(double weightGrams, String weightUnit) {
    if (weightGrams <= 0) return 0.0;
    final display =
        WeightConverter.convertFromGrams(weightGrams.round(), weightUnit);
    final step = weightUnit == 'kg' ? 1.25 : 2.5;
    final roundedDisplay = (display / step).round() * step;
    final clamped = math.max(step, roundedDisplay);
    return WeightConverter.convertToGrams(clamped, weightUnit).toDouble();
  }

  /// Returns the target RPE (6..10) for a given mesocycle week.
  ///
  /// - Deload week: RPE 6 (4 RIR)
  /// - Accumulation weeks: smooth ramp from RPE 7 (3 RIR) in Week 1 to
  ///   RPE 10 (0 RIR) in the final accumulation week.
  static int targetRpeForWeek({
    required int currentWeek,
    required int accumulationWeeks,
    required bool isDeload,
  }) {
    if (isDeload) return 6;
    if (accumulationWeeks <= 1) return 9;
    final clampedWeek = currentWeek.clamp(1, accumulationWeeks);
    final progress = (clampedWeek - 1) / (accumulationWeeks - 1);
    return (7 + (progress * 3).round()).clamp(7, 10);
  }

  /// Formats target RPE in either RIR or RPE based on user preference
  /// (defaults to RIR when intensity mode is 'none' since RP uses RIR).
  static String formatTargetIntensity(int targetRpe, String intensityMode) {
    if (intensityMode == 'rpe') {
      return 'RPE $targetRpe';
    }
    final rir = (10 - targetRpe).clamp(0, 5);
    return '$rir RIR';
  }

  /// Builds the autofilled workout plan for all exercises in [template].
  static List<AutofilledExercisePlan> buildWorkoutPlan({
    required Mesocycle mesocycle,
    required WorkoutTemplate template,
    WorkoutCheckIn? preCheckIn,
    WorkoutCheckIn? previousCheckIn,
    Map<String, List<CompletedSet>> lastSetsByExercise = const {},
    Map<String, int> baselineSetsByExercise = const {},
    Map<String, List<String>> tagsByExercise = const {},
    String weightUnit = 'lbs',
    String intensityMode = 'rir',
  }) {
    final isDeload = mesocycle.isDeloadWeek;
    final targetRpe = targetRpeForWeek(
      currentWeek: mesocycle.currentWeek,
      accumulationWeeks: mesocycle.accumulationWeeks,
      isDeload: isDeload,
    );
    final prevTargetRpe = mesocycle.currentWeek > 1
        ? targetRpeForWeek(
            currentWeek: mesocycle.currentWeek - 1,
            accumulationWeeks: mesocycle.accumulationWeeks,
            isDeload: false,
          )
        : targetRpe;

    // 1. Classify each exercise's primary muscle group
    final exerciseMuscles = <int, String>{};
    final exerciseIndicesByMuscle = <String, List<int>>{};
    for (int i = 0; i < template.exercises.length; i++) {
      final ex = template.exercises[i];
      final muscle = primaryMuscleFromTags(tagsByExercise[ex.name] ?? const []);
      exerciseMuscles[i] = muscle;
      exerciseIndicesByMuscle.putIfAbsent(muscle, () => []).add(i);
    }

    // 2. Decide per-exercise set deltas (at most one exercise per muscle group
    // gets +1 or -1 so multi-exercise muscle days don't double-adjust).
    final setDeltaByIndex = <int, int>{};
    final setDeltaReasonByIndex = <int, String>{};

    if (!isDeload) {
      for (final entry in exerciseIndicesByMuscle.entries) {
        final muscle = entry.key;
        final indices = entry.value;

        final hasPriorInMuscle = indices.any(
          (idx) => (lastSetsByExercise[template.exercises[idx].name] ?? const [])
              .isNotEmpty,
        );

        final decision = _computeMuscleSetDelta(
          muscle: muscle,
          mesocycle: mesocycle,
          hasPriorData: hasPriorInMuscle && mesocycle.currentWeek > 1,
          preCheckIn: preCheckIn,
          previousCheckIn: previousCheckIn,
        );

        if (decision.delta != 0 && indices.isNotEmpty) {
          final chosenIndex = _pickExerciseForSetDelta(
            indices: indices,
            delta: decision.delta,
            template: template,
            lastSetsByExercise: lastSetsByExercise,
            baselineSetsByExercise: baselineSetsByExercise,
            tagsByExercise: tagsByExercise,
            nutritionPhase: mesocycle.nutritionPhase,
          );
          if (chosenIndex != null) {
            setDeltaByIndex[chosenIndex] = decision.delta;
            setDeltaReasonByIndex[chosenIndex] = decision.reason;
          }
        }
      }
    }

    // 3. Build each exercise's target sets
    final plans = <AutofilledExercisePlan>[];
    for (int i = 0; i < template.exercises.length; i++) {
      final ex = template.exercises[i];
      final tags = tagsByExercise[ex.name] ?? const <String>[];
      final muscle = exerciseMuscles[i] ?? 'General';
      final priorSets = lastSetsByExercise[ex.name] ?? const <CompletedSet>[];

      final baseSets = priorSets.isNotEmpty
          ? priorSets
          : ex.sets
              .map((s) => CompletedSet(
                    exerciseId: null,
                    reps: s.reps,
                    weight: s.weight,
                    rpe: s.rpe,
                  ))
              .toList();

      final effectiveBaseSets = baseSets.isNotEmpty
          ? baseSets
          : [CompletedSet(exerciseId: null, reps: 10, weight: 0.0)];

      if (isDeload) {
        plans.add(
          _buildDeloadExercisePlan(
            exerciseName: ex.name,
            primaryMuscle: muscle,
            baseSets: effectiveBaseSets,
            tags: tags,
            weightUnit: weightUnit,
            intensityMode: intensityMode,
          ),
        );
        continue;
      }

      final setDelta = setDeltaByIndex[i] ?? 0;
      final setReason = setDeltaReasonByIndex[i];

      plans.add(
        _buildAccumulationExercisePlan(
          exerciseName: ex.name,
          primaryMuscle: muscle,
          baseSets: effectiveBaseSets,
          hasPriorPerformance: priorSets.isNotEmpty && mesocycle.currentWeek > 1,
          setDelta: setDelta,
          setDeltaReason: setReason,
          targetRpe: targetRpe,
          prevTargetRpe: prevTargetRpe,
          mesocycle: mesocycle,
          preCheckIn: preCheckIn,
          previousCheckIn: previousCheckIn,
          tags: tags,
          weightUnit: weightUnit,
          intensityMode: intensityMode,
        ),
      );
    }

    return plans;
  }

  /// Evaluates recent mesocycle check-ins to recommend an early deload if
  /// recovery is breaking down (especially important in a calorie deficit).
  static EarlyDeloadAssessment assessEarlyDeload({
    required Mesocycle mesocycle,
    required List<WorkoutCheckIn> mesocycleCheckIns,
  }) {
    if (mesocycle.isDeloadWeek || mesocycle.currentWeek <= 1) {
      return const EarlyDeloadAssessment(recommended: false, reasons: []);
    }

    final nonDeload =
        mesocycleCheckIns.where((c) => !c.isDeload).toList();
    if (nonDeload.isEmpty) {
      return const EarlyDeloadAssessment(recommended: false, reasons: []);
    }

    final reasons = <String>[];

    // 1. Two consecutive sessions with high post-workout fatigue (Very Tired / Wrecked)
    if (nonDeload.length >= 2) {
      final lastTwo = nonDeload.sublist(nonDeload.length - 2);
      if (lastTwo.every((c) => (c.postFatigue ?? 0) >= 3)) {
        reasons.add('High post-workout fatigue for 2 sessions in a row');
      }

      // 2. Deficit-specific: 2 consecutive high-RPE sessions with low readiness
      if (mesocycle.nutritionPhase == NutritionPhase.deficit &&
          lastTwo.every((c) =>
              (c.postSessionRpe ?? 0) >= 9 && (c.preReadiness ?? 3) <= 2)) {
        reasons.add('High session RPE with low readiness during your cut');
      }

      // 3. Repeated joint discomfort on the same muscle group
      final prevJointMuscles = lastTwo[0]
          .postMuscleFeedback
          .entries
          .where((e) => e.value.jointPain)
          .map((e) => e.key)
          .toSet();
      final currJointMuscles = lastTwo[1]
          .postMuscleFeedback
          .entries
          .where((e) => e.value.jointPain)
          .map((e) => e.key)
          .toSet();
      final repeatedJoint = prevJointMuscles.intersection(currJointMuscles);
      if (repeatedJoint.isNotEmpty) {
        reasons.add(
          'Repeated joint discomfort (${repeatedJoint.join(', ')})',
        );
      }
    }

    // 4. Latest session had widespread severe soreness (2+ muscles very sore)
    final latest = nonDeload.last;
    final verySoreMuscles = latest.preMuscleSoreness.entries
        .where((e) => e.value >= 4)
        .map((e) => e.key)
        .toList();
    if (verySoreMuscles.length >= 2) {
      reasons.add(
        'Multiple muscles still very sore (${verySoreMuscles.join(', ')})',
      );
    }

    return EarlyDeloadAssessment(
      recommended: reasons.isNotEmpty,
      reasons: reasons,
    );
  }

  // ---------------------------------------------------------------------------
  // Internal Helpers
  // ---------------------------------------------------------------------------

  static ({int delta, String reason}) _computeMuscleSetDelta({
    required String muscle,
    required Mesocycle mesocycle,
    required bool hasPriorData,
    WorkoutCheckIn? preCheckIn,
    WorkoutCheckIn? previousCheckIn,
  }) {
    final soreness = preCheckIn?.preMuscleSoreness[muscle] ?? 2;
    final readiness = preCheckIn?.preReadiness ?? 3;
    final prevFeedback = previousCheckIn?.postMuscleFeedback[muscle];
    final prevFatigue = previousCheckIn?.postFatigue ?? 2;
    final prevRpe = previousCheckIn?.postSessionRpe;
    final isDeficit = mesocycle.nutritionPhase == NutritionPhase.deficit;

    // Immediate pullbacks apply even in Week 1 if severely sore or exhausted
    if (prevFeedback?.jointPain == true) {
      return (delta: -1, reason: 'joint discomfort');
    }
    if (soreness >= 4) {
      return (delta: -1, reason: 'very sore');
    }
    if (readiness <= 1) {
      return (delta: -1, reason: 'low readiness');
    }

    if (!hasPriorData) {
      return (delta: 0, reason: '');
    }

    if (isDeficit && soreness == 3 && (readiness <= 2 || prevFatigue >= 3)) {
      return (delta: -1, reason: 'sore & fatigued in cut');
    }
    if ((prevFeedback?.workload ?? 2) >= 4 && soreness >= 3) {
      return (delta: -1, reason: 'high workload & sore');
    }

    // Volume additions when healed early / never sore
    if (soreness == 1 && readiness >= 3) {
      if (isDeficit) {
        final workloadOk = (prevFeedback?.workload ?? 2) <= 2;
        final fatigueOk = prevFatigue <= 2;
        final rpeOk = prevRpe == null || prevRpe <= 8;
        if (workloadOk && fatigueOk && rpeOk) {
          return (delta: 1, reason: 'healed early');
        }
      } else {
        final workloadOk = (prevFeedback?.workload ?? 2) <= 3;
        final fatigueOk = prevFatigue <= 3;
        if (workloadOk && fatigueOk) {
          return (delta: 1, reason: 'healed early');
        }
      }
    }

    return (delta: 0, reason: '');
  }

  static int? _pickExerciseForSetDelta({
    required List<int> indices,
    required int delta,
    required WorkoutTemplate template,
    required Map<String, List<CompletedSet>> lastSetsByExercise,
    required Map<String, int> baselineSetsByExercise,
    required Map<String, List<String>> tagsByExercise,
    required NutritionPhase nutritionPhase,
  }) {
    int currentSetCount(int idx) {
      final ex = template.exercises[idx];
      final prior = lastSetsByExercise[ex.name];
      if (prior != null && prior.isNotEmpty) return prior.length;
      return math.max(1, ex.sets.length);
    }

    int baselineSetCount(int idx) {
      final ex = template.exercises[idx];
      return baselineSetsByExercise[ex.name] ?? math.max(1, ex.sets.length);
    }

    if (delta > 0) {
      // Filter to exercises below their volume cap
      final maxAboveBaseline =
          nutritionPhase == NutritionPhase.deficit ? 2 : 3;
      final hardCap = nutritionPhase == NutritionPhase.deficit ? 5 : 6;

      final eligible = indices.where((idx) {
        final curr = currentSetCount(idx);
        final cap = math.min(hardCap, baselineSetCount(idx) + maxAboveBaseline);
        return curr < cap;
      }).toList();

      if (eligible.isEmpty) return null;

      // In a deficit, prefer adding a set to an isolation exercise to minimize
      // systemic fatigue; otherwise pick the exercise with the fewest sets.
      eligible.sort((a, b) {
        if (nutritionPhase == NutritionPhase.deficit) {
          final isoA = isIsolation(tagsByExercise[template.exercises[a].name] ?? const []);
          final isoB = isIsolation(tagsByExercise[template.exercises[b].name] ?? const []);
          if (isoA != isoB) return isoA ? -1 : 1;
        }
        return currentSetCount(a).compareTo(currentSetCount(b));
      });
      return eligible.first;
    } else {
      // Trimming sets: pick the exercise with the most sets (> 1)
      final eligible = indices.where((idx) => currentSetCount(idx) > 1).toList();
      if (eligible.isEmpty) return null;
      eligible.sort((a, b) => currentSetCount(b).compareTo(currentSetCount(a)));
      return eligible.first;
    }
  }

  static AutofilledExercisePlan _buildDeloadExercisePlan({
    required String exerciseName,
    required String primaryMuscle,
    required List<CompletedSet> baseSets,
    required List<String> tags,
    required String weightUnit,
    required String intensityMode,
  }) {
    final targetCount =
        baseSets.length <= 1 ? 1 : (baseSets.length / 2).round().clamp(1, 3);
    final bw = isBodyweight(tags);
    final sets = <AutofilledSetTarget>[];

    for (int i = 0; i < targetCount; i++) {
      final src = baseSets[math.min(i, baseSets.length - 1)];
      final deloadWeight = src.weight > 0
          ? roundWeightToGymStep(src.weight * 0.85, weightUnit)
          : 0.0;
      final deloadReps = (src.weight <= 0 || bw)
          ? math.max(1, (src.reps * 0.6).round())
          : src.reps;
      sets.add(
        AutofilledSetTarget(
          weightGrams: deloadWeight,
          reps: deloadReps,
          targetRpe: 6,
          previousWeightGrams: src.weight,
          previousReps: src.reps,
        ),
      );
    }

    final intensityText = formatTargetIntensity(6, intensityMode);
    final loadNote =
        (baseSets.first.weight <= 0 || bw) ? 'reduced reps' : '85% load';

    return AutofilledExercisePlan(
      exerciseName: exerciseName,
      primaryMuscle: primaryMuscle,
      sets: sets,
      setDelta: targetCount - baseSets.length,
      targetRpe: 6,
      rationale: 'Deload • $targetCount sets, $loadNote ($intensityText)',
      isDeload: true,
    );
  }

  static AutofilledExercisePlan _buildAccumulationExercisePlan({
    required String exerciseName,
    required String primaryMuscle,
    required List<CompletedSet> baseSets,
    required bool hasPriorPerformance,
    required int setDelta,
    String? setDeltaReason,
    required int targetRpe,
    required int prevTargetRpe,
    required Mesocycle mesocycle,
    WorkoutCheckIn? preCheckIn,
    WorkoutCheckIn? previousCheckIn,
    required List<String> tags,
    required String weightUnit,
    required String intensityMode,
  }) {
    final soreness = preCheckIn?.preMuscleSoreness[primaryMuscle] ?? 2;
    final readiness = preCheckIn?.preReadiness ?? 3;
    final prevFeedback = previousCheckIn?.postMuscleFeedback[primaryMuscle];
    final isDeficit = mesocycle.nutritionPhase == NutritionPhase.deficit;
    final iso = isIsolation(tags);
    final bw = isBodyweight(tags);

    // Compute average logged RPE across last session's sets (if recorded)
    final loggedRpes =
        baseSets.map((s) => s.rpe).whereType<int>().toList();
    final double? avgActualRpe = loggedRpes.isNotEmpty
        ? loggedRpes.reduce((a, b) => a + b) / loggedRpes.length
        : previousCheckIn?.postSessionRpe?.toDouble();

    final avgReps = baseSets.isEmpty
        ? 10.0
        : baseSets.map((s) => s.reps).reduce((a, b) => a + b) / baseSets.length;
    final hasLoad = baseSets.any((s) => s.weight > 0) && !bw;
    final incrementGrams = weightIncrementGrams(tags, weightUnit);

    // Decide load & rep progression mode
    double weightDelta = 0.0;
    double weightScale = 1.0;
    int repDelta = 0;
    String loadNote = '';

    if (!hasPriorPerformance) {
      loadNote = 'baseline';
    } else if (readiness <= 1 && soreness >= 3) {
      if (hasLoad) {
        weightScale = 0.95;
        loadNote = '-5% load (fatigue)';
      } else {
        repDelta = -1;
        loadNote = '-1 rep (fatigue)';
      }
    } else if (soreness >= 4 ||
        readiness <= 1 ||
        prevFeedback?.jointPain == true ||
        (avgActualRpe != null && avgActualRpe >= prevTargetRpe + 1.0)) {
      loadNote = 'hold load & reps';
    } else if (avgActualRpe != null && avgActualRpe <= prevTargetRpe - 1.0) {
      // Beat target easily
      if (isDeficit) {
        if (!iso && hasLoad && avgReps >= 10) {
          weightDelta = incrementGrams;
          repDelta = -1;
          loadNote = '+load (double progression)';
        } else {
          repDelta = 2;
          loadNote = '+2 reps';
        }
      } else {
        if (hasLoad && (!iso || avgReps >= 12)) {
          weightDelta = incrementGrams;
          loadNote = '+load';
        } else {
          repDelta = 2;
          loadNote = '+2 reps';
        }
      }
    } else {
      // Hit target right on (or no RPE data) — standard RP weekly overload
      if (isDeficit) {
        if (!iso && hasLoad && avgReps <= 6 && readiness >= 3) {
          weightDelta = incrementGrams;
          loadNote = '+load';
        } else {
          repDelta = 1;
          loadNote = '+1 rep';
        }
      } else {
        if (!iso && hasLoad && avgReps >= 8) {
          weightDelta = incrementGrams;
          loadNote = '+load';
        } else {
          repDelta = 1;
          loadNote = '+1 rep';
        }
      }
    }

    final targetSetCount = math.max(1, baseSets.length + setDelta);
    final sets = <AutofilledSetTarget>[];

    for (int i = 0; i < targetSetCount; i++) {
      final src = baseSets[math.min(i, baseSets.length - 1)];
      double nextWeight = src.weight;
      if (src.weight > 0) {
        if (weightScale != 1.0) {
          nextWeight = roundWeightToGymStep(src.weight * weightScale, weightUnit);
        } else if (weightDelta != 0.0) {
          nextWeight = roundWeightToGymStep(src.weight + weightDelta, weightUnit);
        }
      }
      final nextReps = math.max(1, src.reps + repDelta);
      sets.add(
        AutofilledSetTarget(
          weightGrams: nextWeight,
          reps: nextReps,
          targetRpe: targetRpe,
          previousWeightGrams: src.weight,
          previousReps: src.reps,
        ),
      );
    }

    final parts = <String>[
      'Target ${formatTargetIntensity(targetRpe, intensityMode)}',
    ];
    if (setDelta > 0) {
      parts.add(
        '+$setDelta set${setDeltaReason != null && setDeltaReason.isNotEmpty ? ' ($setDeltaReason)' : ''}',
      );
    } else if (setDelta < 0) {
      parts.add(
        '$setDelta set${setDeltaReason != null && setDeltaReason.isNotEmpty ? ' ($setDeltaReason)' : ''}',
      );
    }
    if (loadNote.isNotEmpty) {
      parts.add(loadNote);
    }

    return AutofilledExercisePlan(
      exerciseName: exerciseName,
      primaryMuscle: primaryMuscle,
      sets: sets,
      setDelta: setDelta,
      targetRpe: targetRpe,
      rationale: parts.join(' • '),
      isDeload: false,
    );
  }
}
