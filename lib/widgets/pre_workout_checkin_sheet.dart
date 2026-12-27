import 'package:flutter/material.dart';
import '../models/periodization_models.dart';
import '../services/periodization_engine.dart';

/// Fast pre-workout check-in sheet capturing overall readiness and per-muscle
/// soreness before autofilling targets for a scheduled workout.
///
/// Returns:
/// - `WorkoutCheckIn` when the user taps "Autofill & Start"
/// - `null` if the user dismisses/cancels without starting
/// - A check-in with `preReadiness: 3` (neutral defaults) if the user taps "Skip"
Future<({bool started, WorkoutCheckIn? checkIn})> showPreWorkoutCheckInSheet({
  required BuildContext context,
  required Mesocycle mesocycle,
  required MesocycleSlot slot,
  required List<String> muscles,
  required String intensityMode,
}) async {
  final result =
      await showModalBottomSheet<({bool started, WorkoutCheckIn? checkIn})>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => _PreWorkoutCheckInSheet(
      mesocycle: mesocycle,
      slot: slot,
      muscles: muscles,
      intensityMode: intensityMode,
    ),
  );
  return result ?? (started: false, checkIn: null);
}

class _PreWorkoutCheckInSheet extends StatefulWidget {
  final Mesocycle mesocycle;
  final MesocycleSlot slot;
  final List<String> muscles;
  final String intensityMode;

  const _PreWorkoutCheckInSheet({
    required this.mesocycle,
    required this.slot,
    required this.muscles,
    required this.intensityMode,
  });

  @override
  State<_PreWorkoutCheckInSheet> createState() =>
      _PreWorkoutCheckInSheetState();
}

class _PreWorkoutCheckInSheetState extends State<_PreWorkoutCheckInSheet> {
  int _readiness = 3; // Default: Normal
  late Map<String, int> _soreness;

  @override
  void initState() {
    super.initState();
    _soreness = {
      for (final m in widget.muscles) m: 2, // Default: Healed on time
    };
  }

  void _submit({required bool skipped}) {
    final checkIn = skipped
        ? WorkoutCheckIn(
            mesocycleId: widget.mesocycle.id,
            mesocycleSlotId: widget.slot.id,
            weekNumber: widget.mesocycle.currentWeek,
            isDeload: widget.mesocycle.isDeloadWeek,
          )
        : WorkoutCheckIn(
            mesocycleId: widget.mesocycle.id,
            mesocycleSlotId: widget.slot.id,
            weekNumber: widget.mesocycle.currentWeek,
            isDeload: widget.mesocycle.isDeloadWeek,
            preReadiness: _readiness,
            preMuscleSoreness: _soreness,
          );
    Navigator.of(context).pop((started: true, checkIn: checkIn));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final targetRpe = PeriodizationEngine.targetRpeForWeek(
      currentWeek: widget.mesocycle.currentWeek,
      accumulationWeeks: widget.mesocycle.accumulationWeeks,
      isDeload: widget.mesocycle.isDeloadWeek,
    );
    final targetText = PeriodizationEngine.formatTargetIntensity(
      targetRpe,
      widget.intensityMode,
    );

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      builder: (context, scrollController) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Text(
                'Pre-Workout Check-In',
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${widget.slot.label} • ${widget.mesocycle.weekLabel}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      widget.mesocycle.isDeloadWeek
                          ? 'Deload ($targetText)'
                          : 'Target $targetText',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Scrollable body
              Expanded(
                child: ListView(
                  controller: scrollController,
                  children: [
                    Text(
                      'How ready / energized do you feel today?',
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [1, 2, 3, 4].map((level) {
                        return ChoiceChip(
                          label: Text(WorkoutCheckIn.readinessLabel(level)),
                          selected: _readiness == level,
                          onSelected: (_) => setState(() => _readiness = level),
                        );
                      }).toList(),
                    ),
                    if (!widget.mesocycle.isDeloadWeek &&
                        widget.muscles.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Text(
                        'Muscle Soreness Entering Today',
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Used to adjust working sets and load for each muscle group.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ...widget.muscles.map((muscle) {
                        final selected = _soreness[muscle] ?? 2;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            side: BorderSide(color: theme.dividerColor),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  muscle,
                                  style: theme.textTheme.titleSmall
                                      ?.copyWith(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [1, 2, 3, 4].map((level) {
                                    return ChoiceChip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(
                                        WorkoutCheckIn.sorenessLabel(level),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      selected: selected == level,
                                      onSelected: (_) => setState(
                                        () => _soreness[muscle] = level,
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                    if (widget.mesocycle.isDeloadWeek) ...[
                      const SizedBox(height: 16),
                      Card(
                        elevation: 0,
                        color: theme.colorScheme.surfaceContainerHighest,
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Icon(Icons.spa_outlined),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Classic RP Deload: Sets will be halved and weights scaled to ~85% so fatigue clears before your next mesocycle.',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 12),
              Row(
                children: [
                  TextButton(
                    onPressed: () => _submit(skipped: true),
                    child: const Text('Skip'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _submit(skipped: false),
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('Autofill & Start'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
