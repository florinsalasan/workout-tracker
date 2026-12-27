import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import '../models/periodization_models.dart';
import '../providers/user_preferences_provider.dart';
import 'db_helpers.dart';
import 'file_export_helper.dart';

enum BackupImportMode {
  replace,
  merge,
}

class BackupPreview {
  final int formatVersion;
  final DateTime? exportedAt;
  final int workoutCount;
  final int templateCount;
  final int customExerciseCount;
  final int bodyWeightLogCount;
  final bool hasPreferences;

  const BackupPreview({
    required this.formatVersion,
    required this.exportedAt,
    required this.workoutCount,
    required this.templateCount,
    required this.customExerciseCount,
    required this.bodyWeightLogCount,
    required this.hasPreferences,
  });
}

class BackupImportResult {
  final int workoutsImported;
  final int workoutsSkipped;
  final int templatesImported;
  final int templatesSkipped;
  final int exercisesAdded;
  final int bodyWeightEntriesImported;
  final bool preferencesRestored;

  const BackupImportResult({
    required this.workoutsImported,
    required this.workoutsSkipped,
    required this.templatesImported,
    required this.templatesSkipped,
    required this.exercisesAdded,
    required this.bodyWeightEntriesImported,
    required this.preferencesRestored,
  });
}

/// Full backup export & restore service for migrating data between Android,
/// iOS, and the Web PWA (or keeping offline backups in Files / iCloud Drive).
class BackupService {
  static const String formatIdentifier = 'workout_tracker_backup';
  static const int currentVersion = 1;

  final DatabaseHelper _dbHelper;
  final UserPreferences? _preferences;

  BackupService({
    DatabaseHelper? dbHelper,
    UserPreferences? preferences,
  })  : _dbHelper = dbHelper ?? DatabaseHelper.instance,
        _preferences = preferences;

  UserPreferences get _effectivePreferences =>
      _preferences ?? UserPreferences();

  /// Generates a default timestamped filename for the JSON backup.
  static String defaultBackupFileName({DateTime? now}) {
    final dt = now ?? DateTime.now();
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return 'workout_tracker_backup_$y-$m-$d.json';
  }

  /// Exports the entire SQLite database + user preferences into a JSON string.
  Future<String> exportToJsonString({bool includePreferences = true}) async {
    final db = await _dbHelper.database;

    // 1. Tags & exercises (with tag relations)
    final tagRows = await db.query('exercise_tags', orderBy: 'id ASC');
    final tagIdToName = <int, String>{};
    final tagNames = <String>[];
    for (final row in tagRows) {
      final id = row['id'] as int;
      final name = row['name'] as String;
      tagIdToName[id] = name;
      if (!tagNames.contains(name)) {
        tagNames.add(name);
      }
    }

    final relRows = await db.query('exercise_tag_relations');
    final tagsByExerciseId = <int, List<String>>{};
    for (final row in relRows) {
      final exId = row['exercise_id'] as int;
      final tagId = row['tag_id'] as int;
      final tagName = tagIdToName[tagId];
      if (tagName != null) {
        tagsByExerciseId.putIfAbsent(exId, () => []).add(tagName);
      }
    }

    final exerciseRows = await db.query('exercises', orderBy: 'id ASC');
    final exercisesJson = exerciseRows.map((row) {
      final id = row['id'] as int;
      return {
        'name': row['name'] as String,
        'isCustom': (row['is_custom'] as int? ?? 0) == 1,
        'tags': tagsByExerciseId[id] ?? <String>[],
      };
    }).toList();

    // 2. Completed workouts (raw gram weights, reps, rpe)
    final workouts = await _dbHelper.getAllCompletedWorkouts();
    final workoutsJson = workouts.map((w) {
      return {
        'date': w.date.toIso8601String(),
        'durationInSeconds': w.durationInSeconds,
        'name': w.name,
        'exercises': w.exercises.map((ex) {
          return {
            'name': ex.name,
            'sets': ex.sets.map((s) {
              return {
                'reps': s.reps,
                'weight': s.weight,
                'rpe': s.rpe,
              };
            }).toList(),
          };
        }).toList(),
      };
    }).toList();

    // 3. Decoupled workout templates
    final templates = await _dbHelper.getAllTemplates();
    final templatesJson = templates.map((t) {
      return {
        'name': t.name,
        'exercises': t.exercises.map((ex) {
          return {
            'name': ex.name,
            'orderIndex': ex.orderIndex,
            'sets': ex.sets.map((s) {
              return {
                'reps': s.reps,
                'weight': s.weight,
                'rpe': s.rpe,
                'setIndex': s.setIndex,
              };
            }).toList(),
          };
        }).toList(),
      };
    }).toList();

    // 4. Body weight log
    final weightRows = await _dbHelper.getBodyWeightHistory();
    final bodyWeightJson = weightRows.map((row) {
      return {
        'date': row['date'] as String,
        'weightG': (row['weight_g'] as num).round(),
      };
    }).toList();

    // 4b. Mesocycles & check-ins (optional v1 extension)
    final mesocycles = await _dbHelper.getAllMesocycles();
    final mesocyclesJson = mesocycles.map((m) {
      return {
        'id': m.id,
        'name': m.name,
        'startDate': m.startDate.toIso8601String(),
        'endDate': m.endDate?.toIso8601String(),
        'accumulationWeeks': m.accumulationWeeks,
        'includeDeload': m.includeDeload,
        'currentWeek': m.currentWeek,
        'nutritionPhase': m.nutritionPhase.dbValue,
        'status': m.status.dbValue,
        'deloadTriggeredEarly': m.deloadTriggeredEarly,
        'slots': m.slots.map((s) {
          return {
            'id': s.id,
            'slotOrder': s.slotOrder,
            'dayOfWeek': s.dayOfWeek,
            'label': s.label,
            'templateName': s.templateName,
          };
        }).toList(),
      };
    }).toList();

    final workoutIdToSig = <int, String>{};
    for (final w in workouts) {
      if (w.id != null) {
        workoutIdToSig[w.id!] =
            '${w.date.toIso8601String()}|${w.durationInSeconds}|${w.exercises.length}';
      }
    }
    final checkInRows = await db.query('workout_checkins', orderBy: 'id ASC');
    final checkInsJson = checkInRows.map((r) {
      final ci = WorkoutCheckIn.fromMap(r);
      return {
        'workoutSig': ci.workoutId != null ? workoutIdToSig[ci.workoutId!] : null,
        'mesocycleId': ci.mesocycleId,
        'mesocycleSlotId': ci.mesocycleSlotId,
        'weekNumber': ci.weekNumber,
        'isDeload': ci.isDeload,
        'preReadiness': ci.preReadiness,
        'preMuscleSoreness': ci.preMuscleSoreness,
        'postSessionRpe': ci.postSessionRpe,
        'postFatigue': ci.postFatigue,
        'postMuscleFeedback': ci.postMuscleFeedback
            .map((k, v) => MapEntry(k, v.toJson())),
        'createdAt': ci.createdAt.toIso8601String(),
      };
    }).toList();

    // 5. Preferences
    Map<String, dynamic>? prefsJson;
    if (includePreferences) {
      final prefs = _effectivePreferences;
      prefsJson = {
        'weightUnit': prefs.weightUnit,
        'heightUnit': prefs.heightUnit,
        'intensityMode': prefs.intensityMode,
        'historyViewMode': prefs.historyViewMode,
        'heightCm': prefs.rawHeightCm,
        'weightGrams': prefs.rawWeightGrams,
        'appleHealthShortcutEnabled': prefs.appleHealthShortcutEnabled,
        'appleHealthShortcutName': prefs.appleHealthShortcutName,
      };
    }

    final payload = <String, dynamic>{
      'format': formatIdentifier,
      'version': currentVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      if (prefsJson != null) 'preferences': prefsJson,
      'tags': tagNames,
      'exercises': exercisesJson,
      'workouts': workoutsJson,
      'templates': templatesJson,
      'bodyWeightLog': bodyWeightJson,
      if (mesocyclesJson.isNotEmpty) 'mesocycles': mesocyclesJson,
      if (checkInsJson.isNotEmpty) 'workoutCheckIns': checkInsJson,
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Exports the backup JSON and saves/downloads it via the platform helper.
  /// Returns the saved file path/name, or `null` if the user cancelled.
  Future<String?> exportAndSaveBackup() async {
    final jsonContent = await exportToJsonString();
    final fileName = defaultBackupFileName();
    return saveTextFile(
      fileName: fileName,
      content: jsonContent,
      dialogTitle: 'Export Workout Tracker Backup',
      allowedExtensions: const ['json'],
    );
  }

  /// Validates and parses a backup JSON string into a human-readable preview.
  BackupPreview parseAndPreview(String jsonContent) {
    final decoded = _decodeAndValidate(jsonContent);

    final workouts = (decoded['workouts'] as List? ?? const []);
    final templates = (decoded['templates'] as List? ?? const []);
    final exercises = (decoded['exercises'] as List? ?? const []);
    final bodyWeightLog = (decoded['bodyWeightLog'] as List? ?? const []);

    int customExerciseCount = 0;
    for (final item in exercises) {
      if (item is Map && item['isCustom'] == true) {
        customExerciseCount++;
      }
    }

    final exportedAtRaw = decoded['exportedAt'] as String?;
    return BackupPreview(
      formatVersion: (decoded['version'] as num?)?.toInt() ?? 1,
      exportedAt:
          exportedAtRaw != null ? DateTime.tryParse(exportedAtRaw) : null,
      workoutCount: workouts.length,
      templateCount: templates.length,
      customExerciseCount: customExerciseCount,
      bodyWeightLogCount: bodyWeightLog.length,
      hasPreferences: decoded['preferences'] is Map<String, dynamic>,
    );
  }

  /// Restores or merges a JSON backup into SQLite and optionally preferences.
  Future<BackupImportResult> importFromJsonString(
    String jsonContent, {
    required BackupImportMode mode,
    bool? restorePreferences,
  }) async {
    final decoded = _decodeAndValidate(jsonContent);
    final db = await _dbHelper.database;

    final tagsList = (decoded['tags'] as List? ?? const [])
        .whereType<String>()
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    final exercisesList = (decoded['exercises'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final workoutsList = (decoded['workouts'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final templatesList = (decoded['templates'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final bodyWeightList = (decoded['bodyWeightLog'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final mesocyclesList = (decoded['mesocycles'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final checkInsList = (decoded['workoutCheckIns'] as List? ?? const [])
        .whereType<Map>()
        .toList();

    int workoutsImported = 0;
    int workoutsSkipped = 0;
    int templatesImported = 0;
    int templatesSkipped = 0;
    int exercisesAdded = 0;
    int bodyWeightEntriesImported = 0;

    final affectedExerciseNames = <String>{};

    await db.transaction((txn) async {
      if (mode == BackupImportMode.replace) {
        await txn.delete('workout_checkins');
        await txn.delete('mesocycle_slots');
        await txn.delete('mesocycles');
        await txn.delete('completed_sets');
        await txn.delete('completed_exercises');
        await txn.delete('workout_templates');
        await txn.delete('completed_workouts');
        await txn.delete('template_sets');
        await txn.delete('template_exercises');
        await txn.delete('templates');
        await txn.delete('personal_bests');
        await txn.delete('body_weight_log');
        await txn.delete('exercises', where: 'is_custom = 1');
      }

      // Build lookup maps for existing tags & exercises
      final existingTags = await txn.query('exercise_tags');
      final tagNameToId = <String, int>{};
      for (final row in existingTags) {
        tagNameToId[(row['name'] as String).toLowerCase()] = row['id'] as int;
      }

      Future<int> ensureTag(String name) async {
        final key = name.trim().toLowerCase();
        if (tagNameToId.containsKey(key)) return tagNameToId[key]!;
        final id = await txn.insert('exercise_tags', {'name': name.trim()});
        tagNameToId[key] = id;
        return id;
      }

      for (final tag in tagsList) {
        await ensureTag(tag);
      }

      final existingExercises = await txn.query('exercises');
      final exerciseNameToId = <String, int>{};
      for (final row in existingExercises) {
        exerciseNameToId[(row['name'] as String).toLowerCase()] =
            row['id'] as int;
      }

      Future<int> ensureExercise(String name, {bool isCustom = true}) async {
        final trimmed = name.trim();
        final key = trimmed.toLowerCase();
        if (exerciseNameToId.containsKey(key)) return exerciseNameToId[key]!;
        final id = await txn.insert('exercises', {
          'name': trimmed,
          'is_custom': isCustom ? 1 : 0,
        });
        exerciseNameToId[key] = id;
        exercisesAdded++;
        return id;
      }

      // 1. Restore exercises and tag relations
      for (final ex in exercisesList) {
        final name = (ex['name'] as String? ?? '').trim();
        if (name.isEmpty) continue;
        final isCustom = ex['isCustom'] == true;
        final exId = await ensureExercise(name, isCustom: isCustom);

        final exTags = (ex['tags'] as List? ?? const []).whereType<String>();
        for (final tagName in exTags) {
          if (tagName.trim().isEmpty) continue;
          final tagId = await ensureTag(tagName);
          await txn.insert(
            'exercise_tag_relations',
            {'exercise_id': exId, 'tag_id': tagId},
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }

      // 2. Existing workout signatures for merge deduplication
      final existingWorkoutKeys = <String>{};
      if (mode == BackupImportMode.merge) {
        final existingWorkouts = await txn.rawQuery('''
          SELECT cw.date, cw.duration_in_seconds, COUNT(ce.id) AS ex_count
          FROM completed_workouts cw
          LEFT JOIN completed_exercises ce ON ce.workout_id = cw.id
          GROUP BY cw.id
        ''');
        for (final row in existingWorkouts) {
          final key =
              '${row['date']}|${row['duration_in_seconds']}|${row['ex_count']}';
          existingWorkoutKeys.add(key);
        }
      }

      final importedWorkoutSigToId = <String, int>{};

      for (final w in workoutsList) {
        final dateStr = w['date'] as String?;
        if (dateStr == null || DateTime.tryParse(dateStr) == null) continue;
        final duration = (w['durationInSeconds'] as num?)?.toInt() ?? 0;
        final workoutName = w['name'] as String?;
        final exItems = (w['exercises'] as List? ?? const [])
            .whereType<Map>()
            .toList();

        final sig = '$dateStr|$duration|${exItems.length}';
        if (mode == BackupImportMode.merge &&
            existingWorkoutKeys.contains(sig)) {
          workoutsSkipped++;
          continue;
        }
        existingWorkoutKeys.add(sig);

        final workoutId = await txn.insert('completed_workouts', {
          'date': dateStr,
          'duration_in_seconds': duration,
          'name': workoutName,
        });
        importedWorkoutSigToId[sig] = workoutId;

        for (final ex in exItems) {
          final exName = (ex['name'] as String? ?? '').trim();
          if (exName.isEmpty) continue;
          await ensureExercise(exName, isCustom: true);
          affectedExerciseNames.add(exName);

          final completedExId = await txn.insert('completed_exercises', {
            'workout_id': workoutId,
            'name': exName,
          });

          final sets = (ex['sets'] as List? ?? const []).whereType<Map>();
          for (final s in sets) {
            await txn.insert('completed_sets', {
              'exercise_id': completedExId,
              'reps': (s['reps'] as num?)?.toInt() ?? 0,
              'weight': (s['weight'] as num?)?.toDouble() ?? 0.0,
              'rpe': (s['rpe'] as num?)?.toInt(),
            });
          }
        }
        workoutsImported++;
      }

      // 3. Templates
      final existingTemplateNames = <String>{};
      if (mode == BackupImportMode.merge) {
        final rows = await txn.query('templates', columns: ['name']);
        for (final r in rows) {
          existingTemplateNames.add((r['name'] as String).trim().toLowerCase());
        }
      }

      for (final t in templatesList) {
        final tName = (t['name'] as String? ?? '').trim();
        if (tName.isEmpty) continue;
        final key = tName.toLowerCase();
        if (mode == BackupImportMode.merge &&
            existingTemplateNames.contains(key)) {
          templatesSkipped++;
          continue;
        }
        existingTemplateNames.add(key);

        final tId = await txn.insert('templates', {'name': tName});
        final tExercises = (t['exercises'] as List? ?? const [])
            .whereType<Map>()
            .toList();
        for (int i = 0; i < tExercises.length; i++) {
          final ex = tExercises[i];
          final exName = (ex['name'] as String? ?? '').trim();
          if (exName.isEmpty) continue;
          await ensureExercise(exName, isCustom: true);

          final teId = await txn.insert('template_exercises', {
            'template_id': tId,
            'name': exName,
            'order_index': (ex['orderIndex'] as num?)?.toInt() ?? i,
          });

          final tSets =
              (ex['sets'] as List? ?? const []).whereType<Map>().toList();
          for (int j = 0; j < tSets.length; j++) {
            final s = tSets[j];
            await txn.insert('template_sets', {
              'template_exercise_id': teId,
              'reps': (s['reps'] as num?)?.toInt() ?? 0,
              'weight': (s['weight'] as num?)?.toDouble() ?? 0.0,
              'rpe': (s['rpe'] as num?)?.toInt(),
              'set_index': (s['setIndex'] as num?)?.toInt() ?? j,
            });
          }
        }
        templatesImported++;
      }

      // 4. Body weight log
      final existingWeightKeys = <String>{};
      if (mode == BackupImportMode.merge) {
        final rows = await txn.query('body_weight_log');
        for (final r in rows) {
          existingWeightKeys.add('${r['date']}|${r['weight_g']}');
        }
      }

      for (final entry in bodyWeightList) {
        final dateStr = entry['date'] as String?;
        final weightG = (entry['weightG'] as num?)?.round();
        if (dateStr == null || weightG == null || weightG <= 0) continue;
        final key = '$dateStr|$weightG';
        if (mode == BackupImportMode.merge &&
            existingWeightKeys.contains(key)) {
          continue;
        }
        existingWeightKeys.add(key);
        await txn.insert('body_weight_log', {
          'date': dateStr,
          'weight_g': weightG,
        });
        bodyWeightEntriesImported++;
      }

      // 4b. Mesocycles & workout check-ins
      if (mesocyclesList.isNotEmpty || checkInsList.isNotEmpty) {
        final templateRows = await txn.query('templates');
        final templateNameToId = <String, int>{};
        for (final r in templateRows) {
          templateNameToId[(r['name'] as String).trim().toLowerCase()] =
              r['id'] as int;
        }

        final oldMesoIdToNew = <int, int>{};
        final oldSlotIdToNew = <int, int>{};

        for (final m in mesocyclesList) {
          final mName = (m['name'] as String? ?? 'Mesocycle').trim();
          final startDate =
              m['startDate'] as String? ?? DateTime.now().toIso8601String();
          final newMesoId = await txn.insert('mesocycles', {
            'name': mName,
            'start_date': startDate,
            'end_date': m['endDate'] as String?,
            'accumulation_weeks': (m['accumulationWeeks'] as num?)?.toInt() ?? 4,
            'include_deload': (m['includeDeload'] == false) ? 0 : 1,
            'current_week': (m['currentWeek'] as num?)?.toInt() ?? 1,
            'nutrition_phase':
                NutritionPhase.fromDb(m['nutritionPhase'] as String?).dbValue,
            'status': MesocycleStatus.fromDb(m['status'] as String?).dbValue,
            'deload_triggered_early': (m['deloadTriggeredEarly'] == true) ? 1 : 0,
          });
          final oldMesoId = (m['id'] as num?)?.toInt();
          if (oldMesoId != null) {
            oldMesoIdToNew[oldMesoId] = newMesoId;
          }

          final slots = (m['slots'] as List? ?? const []).whereType<Map>();
          for (final s in slots) {
            final tName = (s['templateName'] as String? ?? '').trim().toLowerCase();
            final templateId = templateNameToId[tName];
            if (templateId == null) continue;
            final newSlotId = await txn.insert('mesocycle_slots', {
              'mesocycle_id': newMesoId,
              'slot_order': (s['slotOrder'] as num?)?.toInt() ?? 0,
              'day_of_week': (s['dayOfWeek'] as num?)?.toInt(),
              'label': (s['label'] as String? ?? '').trim(),
              'template_id': templateId,
            });
            final oldSlotId = (s['id'] as num?)?.toInt();
            if (oldSlotId != null) {
              oldSlotIdToNew[oldSlotId] = newSlotId;
            }
          }
        }

        for (final c in checkInsList) {
          final workoutSig = c['workoutSig'] as String?;
          final workoutId =
              workoutSig != null ? importedWorkoutSigToId[workoutSig] : null;
          final oldMesoId = (c['mesocycleId'] as num?)?.toInt();
          final oldSlotId = (c['mesocycleSlotId'] as num?)?.toInt();

          await txn.insert('workout_checkins', {
            'workout_id': workoutId,
            'mesocycle_id': oldMesoId != null ? oldMesoIdToNew[oldMesoId] : null,
            'mesocycle_slot_id':
                oldSlotId != null ? oldSlotIdToNew[oldSlotId] : null,
            'week_number': (c['weekNumber'] as num?)?.toInt(),
            'is_deload': (c['isDeload'] == true) ? 1 : 0,
            'pre_readiness': (c['preReadiness'] as num?)?.toInt(),
            'pre_muscle_soreness_json':
                jsonEncode(c['preMuscleSoreness'] ?? const {}),
            'post_session_rpe': (c['postSessionRpe'] as num?)?.toInt(),
            'post_fatigue': (c['postFatigue'] as num?)?.toInt(),
            'post_muscle_feedback_json':
                jsonEncode(c['postMuscleFeedback'] ?? const {}),
            'created_at':
                c['createdAt'] as String? ?? DateTime.now().toIso8601String(),
          });
        }
      }
    });

    // 5. Rebuild personal bests for all affected exercises cleanly
    for (final exerciseName in affectedExerciseNames) {
      await _dbHelper.rebuildPersonalBestsForExercise(exerciseName);
    }

    // 6. Restore user preferences if requested (defaults to true on replace)
    bool preferencesRestored = false;
    final shouldRestorePrefs =
        restorePreferences ?? (mode == BackupImportMode.replace);
    final prefsMap = decoded['preferences'];
    if (shouldRestorePrefs && prefsMap is Map<String, dynamic>) {
      await _effectivePreferences.restoreFromBackup(prefsMap);
      preferencesRestored = true;
    }

    return BackupImportResult(
      workoutsImported: workoutsImported,
      workoutsSkipped: workoutsSkipped,
      templatesImported: templatesImported,
      templatesSkipped: templatesSkipped,
      exercisesAdded: exercisesAdded,
      bodyWeightEntriesImported: bodyWeightEntriesImported,
      preferencesRestored: preferencesRestored,
    );
  }

  Map<String, dynamic> _decodeAndValidate(String jsonContent) {
    final dynamic raw;
    try {
      raw = jsonDecode(jsonContent);
    } catch (e) {
      throw FormatException('Invalid JSON file: $e');
    }

    if (raw is! Map<String, dynamic>) {
      throw const FormatException('Backup file must contain a JSON object.');
    }

    if (raw['format'] != formatIdentifier) {
      throw const FormatException(
        'Unrecognized backup file. Please select a Workout Tracker JSON backup.',
      );
    }

    final version = (raw['version'] as num?)?.toInt();
    if (version == null || version < 1 || version > currentVersion) {
      throw FormatException(
        'Unsupported backup version ($version). Please update the app.',
      );
    }

    return raw;
  }
}
