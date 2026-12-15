import 'package:flutter/material.dart';

class M3ReadinessScreen extends StatelessWidget {
  const M3ReadinessScreen({super.key});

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
                  'M3: 72-Hour Preparedness Calculator',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Starter placeholder for Member 3: go-bag checklist inputs, readiness score calculation, and SQLite save.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
