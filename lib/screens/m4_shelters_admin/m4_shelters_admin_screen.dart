import 'package:flutter/material.dart';

class M4SheltersAdminScreen extends StatelessWidget {
  const M4SheltersAdminScreen({super.key});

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
                  'M4: Relief Shelters & Admin Hub',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Starter placeholder for Member 4: evacuation center capacity, admin login, and CRUD management.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
