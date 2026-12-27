import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/periodization_models.dart';
import '../providers/mesocycle_provider.dart';
import '../providers/user_preferences_provider.dart';
import '../services/db_helpers.dart';
import '../services/periodization_engine.dart';
import 'mesocycle_setup_screen.dart';

class MesocycleOverviewScreen extends StatefulWidget {
  const MesocycleOverviewScreen({super.key});

  @override
  State<MesocycleOverviewScreen> createState() =>
      _MesocycleOverviewScreenState();
}

class _MesocycleOverviewScreenState extends State<MesocycleOverviewScreen> {
  Map<int, Map<String, int>> _weeklyMuscleSets = {};
  bool _loadingVolume = true;

  @override
  void initState() {
    super.initState();
    _loadVolumeData();
  }

  Future<void> _loadVolumeData() async {
    final meso = context.read<MesocycleProvider>().activeMesocycle;
    if (meso?.id == null) {
      if (mounted) setState(() => _loadingVolume = false);
      return;
    }
    final db = DatabaseHelper.instance;
    final exerciseSetsByWeek = await db.getMesocycleWeeklyExerciseSets(meso!.id!);
    final allExerciseNames = exerciseSetsByWeek.values
        .expand((m) => m.keys)
        .toSet()
        .toList();
    final tagsByExercise = await db.getTagsForExerciseNames(allExerciseNames);

    final muscleSetsByWeek = <int, Map<String, int>>{};
    for (final entry in exerciseSetsByWeek.entries) {
      final week = entry.key;
      final muscleMap = <String, int>{};
      for (final exEntry in entry.value.entries) {
        final muscle = PeriodizationEngine.primaryMuscleFromTags(
          tagsByExercise[exEntry.key] ?? const [],
        );
        muscleMap[muscle] = (muscleMap[muscle] ?? 0) + exEntry.value;
      }
      muscleSetsByWeek[week] = muscleMap;
    }

    if (mounted) {
      setState(() {
        _weeklyMuscleSets = muscleSetsByWeek;
        _loadingVolume = false;
      });
    }
  }

  Future<void> _showFinishAndRolloverDialog(
      BuildContext context, Mesocycle meso) async {
    final nameController = TextEditingController(
      text: _suggestNextName(meso.name),
    );
    var phase = meso.nutritionPhase;
    var weeks = meso.accumulationWeeks;
    var includeDeload = meso.includeDeload;
    var startNext = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Finish Mesocycle'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Start next mesocycle immediately'),
                  subtitle: const Text(
                    'Clones your weekly Upper/Lower/Full schedule starting at Week 1.',
                  ),
                  value: startNext,
                  onChanged: (v) => setDialogState(() => startNext = v),
                ),
                if (startNext) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: 'Next Mesocycle Name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<NutritionPhase>(
                    initialValue: phase,
                    decoration: const InputDecoration(
                      labelText: 'Nutrition Phase',
                      border: OutlineInputBorder(),
                    ),
                    items: NutritionPhase.values
                        .map((p) => DropdownMenuItem(
                              value: p,
                              child: Text(p.label),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDialogState(() => phase = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(child: Text('Accumulation weeks')),
                      DropdownButton<int>(
                        value: weeks,
                        items: [3, 4, 5, 6]
                            .map((w) => DropdownMenuItem(
                                  value: w,
                                  child: Text('$w wks'),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setDialogState(() => weeks = v);
                        },
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Include Deload Week'),
                    value: includeDeload,
                    onChanged: (v) =>
                        setDialogState(() => includeDeload = v),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(startNext ? 'Finish & Start Next' : 'Finish Only'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && context.mounted) {
      await context.read<MesocycleProvider>().finishActiveMesocycle(
            startNextMesocycle: startNext,
            nextName: nameController.text,
            nextNutritionPhase: phase,
            nextAccumulationWeeks: weeks,
            nextIncludeDeload: includeDeload,
          );
      if (context.mounted) {
        if (!startNext) {
          Navigator.of(context).pop();
        } else {
          await _loadVolumeData();
        }
      }
    }
    nameController.dispose();
  }

  static String _suggestNextName(String currentName) {
    final match = RegExp(r'^(.*?)(\d+)\s*$').firstMatch(currentName.trim());
    if (match != null) {
      final prefix = match.group(1)!;
      final numVal = int.tryParse(match.group(2)!) ?? 1;
      return '$prefix${numVal + 1}';
    }
    return '${currentName.trim()} 2';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final intensityMode = UserPreferences().intensityMode;

    return Consumer<MesocycleProvider>(
      builder: (context, provider, _) {
        final meso = provider.activeMesocycle;
        if (meso == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Mesocycle')),
            body: Center(
              child: FilledButton.icon(
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (_) => const MesocycleSetupScreen()),
                  );
                  await _loadVolumeData();
                },
                icon: const Icon(Icons.add),
                label: const Text('Create Mesocycle'),
              ),
            ),
          );
        }

        final deloadAssessment = provider.earlyDeloadAssessment;
        final recentCheckIns = provider.activeCheckIns.reversed.take(8).toList();

        return Scaffold(
          appBar: AppBar(
            title: Text(meso.name),
            actions: [
              IconButton(
                tooltip: 'Edit mesocycle',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          MesocycleSetupScreen(existingMesocycle: meso),
                    ),
                  );
                  await _loadVolumeData();
                },
              ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // 1. Progress & RIR Ramp Card
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    side: BorderSide(color: theme.dividerColor),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              meso.weekLabel,
                              style: theme.textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(meso.nutritionPhase.label),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // Week-by-week ramp pills
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: List.generate(meso.totalWeeks, (idx) {
                            final wk = idx + 1;
                            final isDeload =
                                meso.includeDeload && wk > meso.accumulationWeeks;
                            final isCurrent = wk == meso.currentWeek;
                            final rpe = PeriodizationEngine.targetRpeForWeek(
                              currentWeek: wk,
                              accumulationWeeks: meso.accumulationWeeks,
                              isDeload: isDeload ||
                                  (isCurrent && meso.deloadTriggeredEarly),
                            );
                            final label = isDeload
                                ? 'Deload'
                                : 'W$wk (${PeriodizationEngine.formatTargetIntensity(rpe, intensityMode)})';
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: isCurrent
                                    ? theme.colorScheme.secondaryContainer
                                    : theme.colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(8),
                                border: isCurrent
                                    ? Border.all(
                                        color: theme.colorScheme.secondary)
                                    : null,
                              ),
                              child: Text(
                                label,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isCurrent
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: isCurrent
                                      ? theme.colorScheme.onSecondaryContainer
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            );
                          }),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (!meso.isDeloadWeek &&
                                meso.currentWeek < meso.totalWeeks)
                              OutlinedButton.icon(
                                onPressed: () =>
                                    provider.advanceWeekManually(),
                                icon: const Icon(Icons.skip_next, size: 18),
                                label: const Text('Advance Week'),
                              ),
                            if (!meso.isDeloadWeek)
                              OutlinedButton.icon(
                                onPressed: () => provider.triggerEarlyDeload(),
                                icon: const Icon(Icons.spa_outlined, size: 18),
                                label: const Text('Start Early Deload'),
                              )
                            else if (meso.deloadTriggeredEarly)
                              OutlinedButton.icon(
                                onPressed: () => provider.cancelEarlyDeload(),
                                icon: const Icon(Icons.undo, size: 18),
                                label: const Text('Cancel Early Deload'),
                              ),
                            FilledButton.icon(
                              onPressed: () =>
                                  _showFinishAndRolloverDialog(context, meso),
                              icon: const Icon(Icons.flag_outlined, size: 18),
                              label: const Text('Finish / Next Meso'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                // 2. Early Deload Recommendation (if triggered)
                if (deloadAssessment.recommended) ...[
                  const SizedBox(height: 12),
                  Card(
                    elevation: 0,
                    color: theme.colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.warning_amber_rounded,
                                  color: theme.colorScheme.onErrorContainer),
                              const SizedBox(width: 8),
                              Text(
                                'Early Deload Suggested',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.onErrorContainer,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ...deloadAssessment.reasons.map(
                            (r) => Text(
                              '• $r',
                              style: TextStyle(
                                color: theme.colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],

                // 3. Weekly Sets by Muscle Group
                const SizedBox(height: 20),
                Text(
                  'Weekly Working Sets by Muscle Group',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                if (_loadingVolume)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else if (_weeklyMuscleSets.isEmpty)
                  Text(
                    'Complete your first mesocycle session to see weekly volume progression here.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  )
                else
                  _buildVolumeTable(context),

                // 4. Recent Check-Ins
                const SizedBox(height: 24),
                Text(
                  'Recent Recovery & Fatigue Check-Ins',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                if (recentCheckIns.isEmpty)
                  Text(
                    'No check-ins logged yet for this mesocycle.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  )
                else
                  ...recentCheckIns.map((ci) {
                    final slotLabel = meso.slots
                            .where((s) => s.id == ci.mesocycleSlotId)
                            .firstOrNull
                            ?.label ??
                        'Session';
                    final subtitleParts = <String>[
                      if (ci.preReadiness != null)
                        'Readiness: ${WorkoutCheckIn.readinessLabel(ci.preReadiness!)}',
                      if (ci.postSessionRpe != null)
                        'RPE: ${ci.postSessionRpe}/10',
                      if (ci.postFatigue != null)
                        'Fatigue: ${WorkoutCheckIn.fatigueLabel(ci.postFatigue!)}',
                    ];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        side: BorderSide(color: theme.dividerColor),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: ListTile(
                        dense: true,
                        title: Text(
                          'W${ci.weekNumber ?? '-'} • $slotLabel${ci.isDeload ? ' (Deload)' : ''}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          subtitleParts.isNotEmpty
                              ? subtitleParts.join(' • ')
                              : 'Logged without ratings',
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildVolumeTable(BuildContext context) {
    final theme = Theme.of(context);
    final weeks = _weeklyMuscleSets.keys.toList()..sort();
    final muscles = _weeklyMuscleSets.values
        .expand((m) => m.keys)
        .toSet()
        .toList()
      ..sort();

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 20,
          columns: [
            const DataColumn(label: Text('Muscle')),
            ...weeks.map((w) => DataColumn(label: Text('W$w'), numeric: true)),
          ],
          rows: muscles.map((muscle) {
            return DataRow(
              cells: [
                DataCell(Text(
                  muscle,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                )),
                ...weeks.map((w) {
                  final sets = _weeklyMuscleSets[w]?[muscle] ?? 0;
                  return DataCell(Text(sets > 0 ? '$sets' : '-'));
                }),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }
}
