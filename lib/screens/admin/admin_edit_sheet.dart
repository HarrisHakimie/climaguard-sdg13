import 'package:flutter/material.dart';
import '../../models/readiness_log_model.dart';
import '../../models/shelter_model.dart';
import '../../services/readiness_calculator.dart';
import '../../theme/app_theme.dart';

Color adminTierColor(String tier) {
  switch (tier) {
    case 'Ready':
      return ClimaColors.safeGreen;
    case 'Moderate':
      return Colors.orange.shade700;
    default:
      return ClimaColors.coralAlert;
  }
}

// Bottom sheet used to edit one record. Returns the updated record
// (score and tier recalculated) or null when cancelled.
class AdminEditLogSheet extends StatefulWidget {
  final ReadinessLog log;
  final List<Shelter> shelters;

  const AdminEditLogSheet({
    super.key,
    required this.log,
    required this.shelters,
  });

  @override
  State<AdminEditLogSheet> createState() => _AdminEditLogSheetState();
}

class _AdminEditLogSheetState extends State<AdminEditLogSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _householdController;
  late int _shelterId;
  late bool _water;
  late bool _food;
  late bool _firstAid;
  late bool _powerbank;
  late bool _docs;
  String? _error;

  @override
  void initState() {
    super.initState();
    final log = widget.log;
    _nameController = TextEditingController(text: log.userName);
    _householdController = TextEditingController(text: '${log.householdSize}');
    _shelterId = log.shelterId;
    _water = log.waterChecked;
    _food = log.foodChecked;
    _firstAid = log.firstAidChecked;
    _powerbank = log.powerbankChecked;
    _docs = log.docsChecked;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _householdController.dispose();
    super.dispose();
  }

  double _scoreFor(int household) {
    return ReadinessCalculator.score(
      water: _water,
      food: _food,
      firstAid: _firstAid,
      powerbank: _powerbank,
      docs: _docs,
      householdSize: household,
    );
  }

  void _save() {
    final name = _nameController.text.trim();
    final household = int.tryParse(_householdController.text.trim());

    if (name.isEmpty) {
      setState(() => _error = 'Error: Please enter the head of household name.');
      return;
    }
    if (household == null || household < 1 || household > 30) {
      setState(() => _error = 'Error: Household size must be between 1 and 30.');
      return;
    }

    final score = _scoreFor(household);
    final updated = ReadinessLog(
      logId: widget.log.logId,
      userName: name,
      householdSize: household,
      waterChecked: _water,
      foodChecked: _food,
      firstAidChecked: _firstAid,
      powerbankChecked: _powerbank,
      docsChecked: _docs,
      readinessScore: score,
      riskTier: ReadinessCalculator.tierFor(score),
      shelterId: _shelterId,
      updatedAt: DateTime.now().toString().substring(0, 16),
    );
    Navigator.pop(context, updated);
  }

  Widget _checkTile(String title, bool value, void Function(bool) assign) {
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(title),
      value: value,
      onChanged: (v) => setState(() => assign(v ?? false)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final household = int.tryParse(_householdController.text.trim()) ?? 1;
    final previewScore = _scoreFor(household);
    final previewTier = ReadinessCalculator.tierFor(previewScore);
    final previewColor = adminTierColor(previewTier);
    final shelterExists =
        widget.shelters.any((shelter) => shelter.shelterId == _shelterId);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Edit Record #${widget.log.logId}',
              style:
                  textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Head of Household Name',
                prefixIcon: Icon(Icons.person_outline),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _householdController,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Household Size',
                prefixIcon: Icon(Icons.groups_outlined),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: shelterExists ? _shelterId : null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Evacuation Centre',
                prefixIcon: Icon(Icons.location_city_outlined),
                border: OutlineInputBorder(),
              ),
              items: widget.shelters.map((shelter) {
                return DropdownMenuItem<int>(
                  value: shelter.shelterId,
                  child: Text(
                    '${shelter.name} (${shelter.status})',
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) setState(() => _shelterId = value);
              },
            ),
            const SizedBox(height: 8),
            _checkTile('Clean drinking water', _water, (v) => _water = v),
            _checkTile('Non-perishable food', _food, (v) => _food = v),
            _checkTile(
                'First aid kit & medicine', _firstAid, (v) => _firstAid = v),
            _checkTile('Power bank, flashlight & whistle', _powerbank,
                (v) => _powerbank = v),
            _checkTile('Original documents in a waterproof bag', _docs,
                (v) => _docs = v),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: previewColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'New score: ${previewScore.toInt()}% ($previewTier)',
                style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold, color: previewColor),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!,
                  style: const TextStyle(color: ClimaColors.coralAlert)),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Save changes'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
// END OF FILE