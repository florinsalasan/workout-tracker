import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:workout_tracker/providers/exercise_provider.dart';
import 'package:workout_tracker/providers/history_provider.dart';
import 'package:workout_tracker/providers/mesocycle_provider.dart';
import 'package:workout_tracker/providers/workout_provider.dart';
import 'services/db_factory_init.dart';
import 'services/db_helpers.dart';
import 'services/exercise_visual_service.dart';
import 'app.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  initDatabaseFactory();
  await ExerciseVisualService.instance.init();
  final dbHelper = DatabaseHelper.instance;

  final Database database = await dbHelper.database;
  runApp(
    MultiProvider(
      providers: [
        Provider<Database>.value(value: database),
        // ChangeNotifierProvider(create: (_) => UserPreferences()),
        ChangeNotifierProvider(create: (_) => WorkoutState()),
        ChangeNotifierProvider(create: (_) => ExerciseProvider()),
        ChangeNotifierProvider(create: (_) => HistoryProvider()),
        ChangeNotifierProvider(
          create: (_) => MesocycleProvider()..loadMesocycles(),
        ),
      ],
      child: const MyApp(),
    ),
  );
}
