import 'package:flutter/material.dart';
import '../screens/m1_dashboard/m1_dashboard_screen.dart';
import '../screens/m2_routes/m2_routes_screen.dart';
import '../screens/m3_readiness/m3_readiness_screen.dart';
import '../screens/m4_shelters_admin/m4_shelters_admin_screen.dart';
import '../theme/app_theme.dart';
import '../screens/admin/admin_gate.dart';
import 'sync_button.dart';

class AppShell extends StatefulWidget {
  final ThemeMode themeMode;
  final VoidCallback onToggleTheme;

  const AppShell({
    super.key,
    required this.themeMode,
    required this.onToggleTheme,
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;

  final List<Widget> _screens = const [
    M1DashboardScreen(),
    M2RoutesScreen(),
    M3ReadinessScreen(),
    M4SheltersAdminScreen(),
  ];

  final List<String> _titles = const [
    'ClimaGuard • SDG 13',
    'Flood-Safe Routes',
    '72-Hr Readiness',
    'Shelters & Frontliner',
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = widget.themeMode == ThemeMode.dark;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: ClimaColors.tealPrimary,
        foregroundColor: Colors.white,
        title: Text(
          _titles[_selectedIndex],
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
        ),
        actions: [
          const SyncButton(),
          IconButton(
            tooltip: 'Admin',
            icon: const Icon(Icons.admin_panel_settings_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AdminGate()),
            ),
          ),
          IconButton(
            tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
            icon: Icon(isDark ? Icons.light_mode : Icons.dark_mode),
            onPressed: widget.onToggleTheme,
          ),
        ],
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) => setState(() => _selectedIndex = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.warning_amber_rounded),
            label: 'Alerts',
          ),
          NavigationDestination(
            icon: Icon(Icons.alt_route_rounded),
            label: 'Routes',
          ),
          NavigationDestination(
            icon: Icon(Icons.fact_check_rounded),
            label: 'Readiness',
          ),
          NavigationDestination(
            icon: Icon(Icons.shield_rounded),
            label: 'Shelters/Admin',
          ),
        ],
      ),
    );
  }
}
