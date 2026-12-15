import 'package:flutter/material.dart';

class M1DashboardScreen extends StatelessWidget {
  const M1DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'M1: Hazard & Risk Dashboard',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Starter placeholder for Member 1: risk gauge, weather telemetry, and active climate alerts.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
