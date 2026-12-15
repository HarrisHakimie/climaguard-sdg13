import 'package:flutter/material.dart';

class M2RoutesScreen extends StatelessWidget {
  const M2RoutesScreen({super.key});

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
                  'M2: Flood-Safe Route Map',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Starter placeholder for Member 2: live hazard zones, safe detours, and GPS navigation.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
