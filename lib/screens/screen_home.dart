import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:workout_tracker/widgets/sliver_layout.dart';

import '../widgets/pre_workout_checkin_sheet.dart';
import '../widgets/template_preview.dart';
import '../models/periodization_models.dart';
import '../models/workout_model.dart';
import '../models/workout_template_model.dart';
import '../providers/history_provider.dart';
import '../providers/mesocycle_provider.dart';
import '../providers/user_preferences_provider.dart';
import '../providers/workout_provider.dart';
import '../screens/mesocycle_overview_screen.dart';
import '../screens/mesocycle_setup_screen.dart';
import '../screens/template_edit_screen.dart';
import '../services/db_helpers.dart';
import '../services/periodization_engine.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return CustomLayout(
      title: 'Start Workout',
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            // Active Mesocycle / Weekly Plan section
            _buildMesocycleSection(context),
            // Section for starting a new workout
            Padding(
              padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    height: 35.0,
                    width: double.infinity,
                    child: FilledButton(
                      // padding: const EdgeInsets.all(0),
                      child: const Text(
                          style: TextStyle(fontWeight: FontWeight.bold),
                          'Start Empty Workout'),
                      onPressed: () {
                        // Navigate to the current workout screen or start a new workout
                        context.read<WorkoutState>().startWorkout();
                      },
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),
            // Section for choosing or creating a template
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Add your template buttons or grid here
                  _buildTemplateSection(context),
                ],
              ),
            ),
          ],
          ),
        ),
      ),
    );
  }

  Widget _buildTemplateSection(BuildContext context) {
    return Consumer<HistoryProvider>(
      builder: (context, historyProvider, child) {
        return FutureBuilder<List<WorkoutTemplate>>(
          future: DatabaseHelper.instance.getAllTemplates(),
          builder: (context, templateSnapshot) {
            if (templateSnapshot.connectionState == ConnectionState.waiting) {
              return const CircularProgressIndicator();
            }
            if (!templateSnapshot.hasData || templateSnapshot.data!.isEmpty) {
              return Column(
                children: [
                  const Text(
                    "No templates available",
                  ),
                  const SizedBox(
                    height: 35,
                  ),
                  SizedBox(
                    width: double.infinity,
                    height: 35.0,
                    child: FilledButton(
                      child: const Text(
                        'Create new template',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const TemplateEditScreen(),
                          ),
                        );
                        if (context.mounted) {
                          await historyProvider.loadTemplates();
                        }
                      },
                    ),
                  ),
                ],
              );
            }

            final templates = templateSnapshot.data!;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Workout Templates",
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    mainAxisExtent: 130,
                  ),
                  itemCount: templates.length,
                  itemBuilder: (context, index) {
                    final template = templates[index];
                    final previewWorkout = CompletedWorkout(
                      id: template.id,
                      name: template.name,
                      exercises: template.exercises
                          .map((e) => CompletedExercise(
                                workoutId: null,
                                name: e.name,
                                sets: e.sets
                                    .map((s) => CompletedSet(
                                          reps: s.reps,
                                          weight: s.weight,
                                          rpe: s.rpe,
                                          exerciseId: null,
                                        ))
                                    .toList(),
                              ))
                          .toList(),
                      durationInSeconds: 0,
                      date: DateTime.now(),
                    );

                    return TemplatePreviewCard(
                      template: previewWorkout,
                      templateId: template.id ?? 0,
                      name: template.name,
                      workoutTemplate: template,
                      onTap: () =>
                          _startWorkoutFromTemplate(context, template),
                    );
                  },
                ),
                const SizedBox(
                  height: 35,
                ),
                SizedBox(
                  width: double.infinity,
                  height: 35.0,
                  child: FilledButton(
                    child: const Text(
                      'Create new template',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const TemplateEditScreen(),
                        ),
                      );
                      if (context.mounted) {
                        await historyProvider.loadTemplates();
                      }
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _startWorkoutFromTemplate(
      BuildContext context, WorkoutTemplate template) {
    final workoutState = Provider.of<WorkoutState>(context, listen: false);
    workoutState.startWorkoutFromTemplate(template);
  }

  Widget _buildMesocycleSection(BuildContext context) {
    MesocycleProvider? provider;
    try {
      provider = Provider.of<MesocycleProvider>(context);
    } catch (_) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final meso = provider.activeMesocycle;

    if (meso == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: theme.dividerColor),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(
                  Icons.auto_awesome,
                  color: theme.colorScheme.secondary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Weekly Periodization Plan',
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Schedule your split (e.g. 3x Upper/Lower/Full) with RP-style autofilled sets & targets.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const MesocycleSetupScreen(),
                      ),
                    );
                  },
                  child: const Text('Set Up'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final targetRpe = PeriodizationEngine.targetRpeForWeek(
      currentWeek: meso.currentWeek,
      accumulationWeeks: meso.accumulationWeeks,
      isDeload: meso.isDeloadWeek,
    );
    final targetIntensity = PeriodizationEngine.formatTargetIntensity(
      targetRpe,
      UserPreferences().intensityMode,
    );
    final nextSlot = provider.nextIncompleteSlot;
    final earlyDeload = provider.earlyDeloadAssessment;
    final readyToFinish = provider.isReadyToFinishMesocycle;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            color: meso.isDeloadWeek
                ? theme.colorScheme.secondary
                : theme.dividerColor,
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header row
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                meso.name,
                                style: theme.textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.bold),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                meso.nutritionPhase.shortLabel,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color:
                                      theme.colorScheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${meso.weekLabel} • Target $targetIntensity',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Mesocycle Overview',
                    icon: const Icon(Icons.tune),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const MesocycleOverviewScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),

              // Early deload suggestion banner
              if (earlyDeload.recommended) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Recovery dipping — consider an early deload',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onErrorContainer,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        earlyDeload.reasons.first,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              foregroundColor:
                                  theme.colorScheme.onErrorContainer,
                            ),
                            onPressed: () =>
                                provider!.dismissEarlyDeloadBanner(),
                            child: const Text('Dismiss'),
                          ),
                          const SizedBox(width: 4),
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => provider!.triggerEarlyDeload(),
                            child: const Text('Switch to Deload'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 12),

              // Weekly slots list
              ...meso.slots.map((slot) {
                final done = provider!.isSlotCompletedThisWeek(slot.id);
                final isNext = !done && nextSlot?.id == slot.id;
                final dayPrefix =
                    slot.weekdayLabel != null ? '${slot.weekdayLabel} • ' : '';

                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () =>
                        _startMesocycleSlot(context, provider!, meso, slot),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isNext
                            ? theme.colorScheme.secondaryContainer
                                .withValues(alpha: 0.45)
                            : theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(10),
                        border: isNext
                            ? Border.all(color: theme.colorScheme.secondary)
                            : null,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            done
                                ? Icons.check_circle
                                : (isNext
                                    ? Icons.play_circle_fill
                                    : Icons.radio_button_unchecked),
                            size: 20,
                            color: done
                                ? Colors.green
                                : (isNext
                                    ? theme.colorScheme.secondary
                                    : theme.colorScheme.onSurfaceVariant),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$dayPrefix${slot.label}',
                                  style: TextStyle(
                                    fontWeight: isNext
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                    decoration: done
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                                if (slot.templateName != null &&
                                    slot.templateName != slot.label)
                                  Text(
                                    slot.templateName!,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color:
                                          theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Text(
                            done ? 'Done' : (isNext ? 'Start' : 'Log'),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: isNext
                                  ? theme.colorScheme.secondary
                                  : theme.colorScheme.onSurfaceVariant,
                              fontWeight:
                                  isNext ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),

              if (readyToFinish) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const MesocycleOverviewScreen(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.flag_outlined),
                    label: const Text('Mesocycle Complete • Start Next'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _startMesocycleSlot(
    BuildContext context,
    MesocycleProvider mesocycleProvider,
    Mesocycle meso,
    MesocycleSlot slot,
  ) async {
    final templates = await DatabaseHelper.instance.getAllTemplates();
    final template =
        templates.where((t) => t.id == slot.templateId).firstOrNull;
    if (template == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'The template for this day was deleted. Edit your mesocycle to assign a new one.',
            ),
          ),
        );
      }
      return;
    }

    final muscles = await mesocycleProvider.getMusclesForTemplate(template);
    if (!context.mounted) return;

    final checkInResult = await showPreWorkoutCheckInSheet(
      context: context,
      mesocycle: meso,
      slot: slot,
      muscles: muscles,
      intensityMode: UserPreferences().intensityMode,
    );

    if (!checkInResult.started || !context.mounted) return;

    final plans = await mesocycleProvider.buildAutofillPlanForSlot(
      mesocycle: meso,
      slot: slot,
      template: template,
      preCheckIn: checkInResult.checkIn,
    );

    if (!context.mounted) return;
    context.read<WorkoutState>().startMesocycleWorkout(
          mesocycle: meso,
          slot: slot,
          plans: plans,
          preCheckIn: checkInResult.checkIn,
        );
  }
}
