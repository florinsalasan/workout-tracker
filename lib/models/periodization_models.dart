import 'dart:convert';

enum NutritionPhase {
  deficit,
  maintenance,
  surplus;

  String get dbValue => name;

  String get label {
    switch (this) {
      case NutritionPhase.deficit:
        return 'Calorie Deficit (Cut)';
      case NutritionPhase.maintenance:
        return 'Maintenance';
      case NutritionPhase.surplus:
        return 'Calorie Surplus (Bulk)';
    }
  }

  String get shortLabel {
    switch (this) {
      case NutritionPhase.deficit:
        return 'Cut';
      case NutritionPhase.maintenance:
        return 'Maint.';
      case NutritionPhase.surplus:
        return 'Bulk';
    }
  }

  static NutritionPhase fromDb(String? value) {
    switch (value) {
      case 'maintenance':
        return NutritionPhase.maintenance;
      case 'surplus':
        return NutritionPhase.surplus;
      case 'deficit':
      default:
        return NutritionPhase.deficit;
    }
  }
}

enum MesocycleStatus {
  active,
  completed,
  archived;

  String get dbValue => name;

  static MesocycleStatus fromDb(String? value) {
    switch (value) {
      case 'completed':
        return MesocycleStatus.completed;
      case 'archived':
        return MesocycleStatus.archived;
      case 'active':
      default:
        return MesocycleStatus.active;
    }
  }
}

class Mesocycle {
  final int? id;
  final String name;
  final DateTime startDate;
  final DateTime? endDate;
  final int accumulationWeeks;
  final bool includeDeload;
  final int currentWeek;
  final NutritionPhase nutritionPhase;
  final MesocycleStatus status;
  final bool deloadTriggeredEarly;
  final List<MesocycleSlot> slots;

  const Mesocycle({
    this.id,
    required this.name,
    required this.startDate,
    this.endDate,
    this.accumulationWeeks = 4,
    this.includeDeload = true,
    this.currentWeek = 1,
    this.nutritionPhase = NutritionPhase.deficit,
    this.status = MesocycleStatus.active,
    this.deloadTriggeredEarly = false,
    this.slots = const [],
  });

  int get totalWeeks => accumulationWeeks + (includeDeload ? 1 : 0);

  bool get isDeloadWeek =>
      deloadTriggeredEarly ||
      (includeDeload && currentWeek > accumulationWeeks);

  String get weekLabel {
    if (isDeloadWeek) {
      return deloadTriggeredEarly
          ? 'Early Deload (Wk $currentWeek)'
          : 'Deload Week';
    }
    return 'Week $currentWeek of $accumulationWeeks';
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'name': name,
      'start_date': startDate.toIso8601String(),
      'end_date': endDate?.toIso8601String(),
      'accumulation_weeks': accumulationWeeks,
      'include_deload': includeDeload ? 1 : 0,
      'current_week': currentWeek,
      'nutrition_phase': nutritionPhase.dbValue,
      'status': status.dbValue,
      'deload_triggered_early': deloadTriggeredEarly ? 1 : 0,
    };
  }

  factory Mesocycle.fromMap(
    Map<String, dynamic> map, [
    List<MesocycleSlot> slots = const [],
  ]) {
    return Mesocycle(
      id: map['id'] as int?,
      name: map['name'] as String? ?? 'Mesocycle',
      startDate: DateTime.tryParse(map['start_date'] as String? ?? '') ??
          DateTime.now(),
      endDate: map['end_date'] != null
          ? DateTime.tryParse(map['end_date'] as String)
          : null,
      accumulationWeeks: (map['accumulation_weeks'] as num?)?.toInt() ?? 4,
      includeDeload: (map['include_deload'] as num? ?? 1) == 1,
      currentWeek: (map['current_week'] as num?)?.toInt() ?? 1,
      nutritionPhase: NutritionPhase.fromDb(map['nutrition_phase'] as String?),
      status: MesocycleStatus.fromDb(map['status'] as String?),
      deloadTriggeredEarly: (map['deload_triggered_early'] as num? ?? 0) == 1,
      slots: List<MesocycleSlot>.from(slots),
    );
  }

  Mesocycle copyWith({
    int? id,
    String? name,
    DateTime? startDate,
    DateTime? endDate,
    bool clearEndDate = false,
    int? accumulationWeeks,
    bool? includeDeload,
    int? currentWeek,
    NutritionPhase? nutritionPhase,
    MesocycleStatus? status,
    bool? deloadTriggeredEarly,
    List<MesocycleSlot>? slots,
  }) {
    return Mesocycle(
      id: id ?? this.id,
      name: name ?? this.name,
      startDate: startDate ?? this.startDate,
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      accumulationWeeks: accumulationWeeks ?? this.accumulationWeeks,
      includeDeload: includeDeload ?? this.includeDeload,
      currentWeek: currentWeek ?? this.currentWeek,
      nutritionPhase: nutritionPhase ?? this.nutritionPhase,
      status: status ?? this.status,
      deloadTriggeredEarly: deloadTriggeredEarly ?? this.deloadTriggeredEarly,
      slots: slots ?? this.slots.map((s) => s.copyWith()).toList(),
    );
  }
}

class MesocycleSlot {
  final int? id;
  final int? mesocycleId;
  final int slotOrder;

  /// Optional 1 (Monday) .. 7 (Sunday) visual schedule hint.
  final int? dayOfWeek;
  final String label;
  final int templateId;
  final String? templateName;

  const MesocycleSlot({
    this.id,
    this.mesocycleId,
    required this.slotOrder,
    this.dayOfWeek,
    required this.label,
    required this.templateId,
    this.templateName,
  });

  static const List<String> weekdayShortNames = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  String? get weekdayLabel {
    if (dayOfWeek == null || dayOfWeek! < 1 || dayOfWeek! > 7) return null;
    return weekdayShortNames[dayOfWeek! - 1];
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      if (mesocycleId != null) 'mesocycle_id': mesocycleId,
      'slot_order': slotOrder,
      'day_of_week': dayOfWeek,
      'label': label,
      'template_id': templateId,
    };
  }

  factory MesocycleSlot.fromMap(Map<String, dynamic> map) {
    return MesocycleSlot(
      id: map['id'] as int?,
      mesocycleId: map['mesocycle_id'] as int?,
      slotOrder: (map['slot_order'] as num?)?.toInt() ?? 0,
      dayOfWeek: (map['day_of_week'] as num?)?.toInt(),
      label: map['label'] as String? ?? '',
      templateId: (map['template_id'] as num?)?.toInt() ?? 0,
      templateName: map['template_name'] as String?,
    );
  }

  MesocycleSlot copyWith({
    int? id,
    int? mesocycleId,
    int? slotOrder,
    int? dayOfWeek,
    bool clearDayOfWeek = false,
    String? label,
    int? templateId,
    String? templateName,
  }) {
    return MesocycleSlot(
      id: id ?? this.id,
      mesocycleId: mesocycleId ?? this.mesocycleId,
      slotOrder: slotOrder ?? this.slotOrder,
      dayOfWeek: clearDayOfWeek ? null : (dayOfWeek ?? this.dayOfWeek),
      label: label ?? this.label,
      templateId: templateId ?? this.templateId,
      templateName: templateName ?? this.templateName,
    );
  }
}

/// Post-workout per-muscle workload & joint stress rating.
class MuscleFeedback {
  /// 1 = Easy, 2 = Just right, 3 = Pushed limits, 4 = Too much.
  final int workload;
  final bool jointPain;

  const MuscleFeedback({
    this.workload = 2,
    this.jointPain = false,
  });

  static String workloadLabel(int workload) {
    switch (workload) {
      case 1:
        return 'Easy';
      case 2:
        return 'Just right';
      case 3:
        return 'Pushed limits';
      case 4:
        return 'Too much';
      default:
        return 'Just right';
    }
  }

  Map<String, dynamic> toJson() => {
        'workload': workload,
        'jointPain': jointPain,
      };

  factory MuscleFeedback.fromJson(Map<String, dynamic> json) {
    return MuscleFeedback(
      workload: (json['workload'] as num?)?.toInt().clamp(1, 4) ?? 2,
      jointPain: json['jointPain'] == true,
    );
  }

  MuscleFeedback copyWith({int? workload, bool? jointPain}) {
    return MuscleFeedback(
      workload: workload ?? this.workload,
      jointPain: jointPain ?? this.jointPain,
    );
  }
}

/// Captures both pre-workout readiness/soreness and post-workout RPE/fatigue.
class WorkoutCheckIn {
  final int? id;
  final int? workoutId;
  final int? mesocycleId;
  final int? mesocycleSlotId;
  final int? weekNumber;
  final bool isDeload;

  /// Pre-workout readiness: 1 = Exhausted, 2 = Tired, 3 = Normal, 4 = Fresh.
  final int? preReadiness;

  /// Pre-workout per-muscle soreness (1..4):
  /// 1 = Never sore / healed early
  /// 2 = Healed just in time
  /// 3 = Still a bit sore
  /// 4 = Very sore
  final Map<String, int> preMuscleSoreness;

  /// Post-workout overall session RPE (1..10).
  final int? postSessionRpe;

  /// Post-workout systemic fatigue: 1 = Fresh, 2 = Normal, 3 = Very Tired, 4 = Wrecked.
  final int? postFatigue;

  /// Post-workout per-muscle workload & joint feedback.
  final Map<String, MuscleFeedback> postMuscleFeedback;

  final DateTime createdAt;

  WorkoutCheckIn({
    this.id,
    this.workoutId,
    this.mesocycleId,
    this.mesocycleSlotId,
    this.weekNumber,
    this.isDeload = false,
    this.preReadiness,
    Map<String, int>? preMuscleSoreness,
    this.postSessionRpe,
    this.postFatigue,
    Map<String, MuscleFeedback>? postMuscleFeedback,
    DateTime? createdAt,
  })  : preMuscleSoreness = Map<String, int>.from(preMuscleSoreness ?? const {}),
        postMuscleFeedback =
            Map<String, MuscleFeedback>.from(postMuscleFeedback ?? const {}),
        createdAt = createdAt ?? DateTime.now();

  static String readinessLabel(int level) {
    switch (level) {
      case 1:
        return 'Exhausted';
      case 2:
        return 'Tired';
      case 3:
        return 'Normal';
      case 4:
        return 'Fresh';
      default:
        return 'Normal';
    }
  }

  static String sorenessLabel(int level) {
    switch (level) {
      case 1:
        return 'Healed early';
      case 2:
        return 'Healed on time';
      case 3:
        return 'Still a bit sore';
      case 4:
        return 'Very sore';
      default:
        return 'Healed on time';
    }
  }

  static String fatigueLabel(int level) {
    switch (level) {
      case 1:
        return 'Fresh';
      case 2:
        return 'Normal';
      case 3:
        return 'Very Tired';
      case 4:
        return 'Wrecked';
      default:
        return 'Normal';
    }
  }

  bool get hasPreData => preReadiness != null || preMuscleSoreness.isNotEmpty;

  bool get hasPostData =>
      postSessionRpe != null ||
      postFatigue != null ||
      postMuscleFeedback.isNotEmpty;

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'workout_id': workoutId,
      'mesocycle_id': mesocycleId,
      'mesocycle_slot_id': mesocycleSlotId,
      'week_number': weekNumber,
      'is_deload': isDeload ? 1 : 0,
      'pre_readiness': preReadiness,
      'pre_muscle_soreness_json': jsonEncode(preMuscleSoreness),
      'post_session_rpe': postSessionRpe,
      'post_fatigue': postFatigue,
      'post_muscle_feedback_json': jsonEncode(
        postMuscleFeedback.map((k, v) => MapEntry(k, v.toJson())),
      ),
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory WorkoutCheckIn.fromMap(Map<String, dynamic> map) {
    final sorenessMap = <String, int>{};
    final rawSoreness = map['pre_muscle_soreness_json'] as String?;
    if (rawSoreness != null && rawSoreness.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSoreness);
        if (decoded is Map) {
          decoded.forEach((key, value) {
            if (key is String && value is num) {
              sorenessMap[key] = value.toInt().clamp(1, 4);
            }
          });
        }
      } catch (_) {}
    }

    final feedbackMap = <String, MuscleFeedback>{};
    final rawFeedback = map['post_muscle_feedback_json'] as String?;
    if (rawFeedback != null && rawFeedback.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawFeedback);
        if (decoded is Map) {
          decoded.forEach((key, value) {
            if (key is String && value is Map) {
              feedbackMap[key] = MuscleFeedback.fromJson(
                Map<String, dynamic>.from(value),
              );
            }
          });
        }
      } catch (_) {}
    }

    return WorkoutCheckIn(
      id: map['id'] as int?,
      workoutId: (map['workout_id'] as num?)?.toInt(),
      mesocycleId: (map['mesocycle_id'] as num?)?.toInt(),
      mesocycleSlotId: (map['mesocycle_slot_id'] as num?)?.toInt(),
      weekNumber: (map['week_number'] as num?)?.toInt(),
      isDeload: (map['is_deload'] as num? ?? 0) == 1,
      preReadiness: (map['pre_readiness'] as num?)?.toInt(),
      preMuscleSoreness: sorenessMap,
      postSessionRpe: (map['post_session_rpe'] as num?)?.toInt(),
      postFatigue: (map['post_fatigue'] as num?)?.toInt(),
      postMuscleFeedback: feedbackMap,
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  WorkoutCheckIn copyWith({
    int? id,
    int? workoutId,
    int? mesocycleId,
    int? mesocycleSlotId,
    int? weekNumber,
    bool? isDeload,
    int? preReadiness,
    Map<String, int>? preMuscleSoreness,
    int? postSessionRpe,
    int? postFatigue,
    Map<String, MuscleFeedback>? postMuscleFeedback,
    DateTime? createdAt,
  }) {
    return WorkoutCheckIn(
      id: id ?? this.id,
      workoutId: workoutId ?? this.workoutId,
      mesocycleId: mesocycleId ?? this.mesocycleId,
      mesocycleSlotId: mesocycleSlotId ?? this.mesocycleSlotId,
      weekNumber: weekNumber ?? this.weekNumber,
      isDeload: isDeload ?? this.isDeload,
      preReadiness: preReadiness ?? this.preReadiness,
      preMuscleSoreness: preMuscleSoreness ?? this.preMuscleSoreness,
      postSessionRpe: postSessionRpe ?? this.postSessionRpe,
      postFatigue: postFatigue ?? this.postFatigue,
      postMuscleFeedback: postMuscleFeedback ?? this.postMuscleFeedback,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

/// Output target for a single set computed by the periodization engine.
class AutofilledSetTarget {
  final double weightGrams;
  final int reps;
  final int targetRpe;
  final double previousWeightGrams;
  final int previousReps;

  const AutofilledSetTarget({
    required this.weightGrams,
    required this.reps,
    required this.targetRpe,
    required this.previousWeightGrams,
    required this.previousReps,
  });
}

/// Output target plan for one exercise in an autofilled workout.
class AutofilledExercisePlan {
  final String exerciseName;
  final String primaryMuscle;
  final List<AutofilledSetTarget> sets;
  final int setDelta;
  final int targetRpe;
  final String rationale;
  final bool isDeload;

  const AutofilledExercisePlan({
    required this.exerciseName,
    required this.primaryMuscle,
    required this.sets,
    required this.setDelta,
    required this.targetRpe,
    required this.rationale,
    required this.isDeload,
  });
}

/// Result of assessing whether systemic recovery warrants an early deload.
class EarlyDeloadAssessment {
  final bool recommended;
  final List<String> reasons;

  const EarlyDeloadAssessment({
    required this.recommended,
    required this.reasons,
  });
}
