import 'package:flutter/material.dart';
import 'services/db_init_stub.dart'
    if (dart.library.js_interop) 'services/db_init_web.dart';
import 'theme/app_theme.dart';
import 'widgets/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Web: switch sqflite to SQLite for the browser. Other platforms: no-op.
  await initDatabaseFactory();
  runApp(const ClimaGuardApp());
}

class ClimaGuardApp extends StatefulWidget {
  const ClimaGuardApp({super.key});

  @override
  State<ClimaGuardApp> createState() => _ClimaGuardAppState();
}

class _ClimaGuardAppState extends State<ClimaGuardApp> {
  ThemeMode _themeMode = ThemeMode.light;

  void _toggleTheme() {
    setState(() {
      _themeMode =
          _themeMode == ThemeMode.light ? ThemeMode.dark : ThemeMode.light;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ClimaGuard',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: _themeMode,
      home: AppShell(
        themeMode: _themeMode,
        onToggleTheme: _toggleTheme,
      ),
    );
  }
}