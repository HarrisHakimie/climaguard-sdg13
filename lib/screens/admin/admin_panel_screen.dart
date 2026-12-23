import 'package:flutter/material.dart';
import '../../models/readiness_log_model.dart';
import '../../models/shelter_model.dart';
import '../../services/database_helper.dart';
import '../../services/data_signal.dart';
import '../../theme/app_theme.dart';
import 'admin_edit_sheet.dart';

const List<String> _tierFilters = ['All', 'Ready', 'Moderate', 'Critical'];

// Admin panel: view all records, edit, delete.
// Login and logout are handled by AdminGate.
class AdminPanelScreen extends StatefulWidget {
  final String adminName;

  const AdminPanelScreen({super.key, required this.adminName});

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen> {
  final _searchController = TextEditingController();

  List<ReadinessLog> _logs = [];
  List<Shelter> _shelters = [];
  bool _isLoading = true;
  String? _loadError;
  String _filter = 'All';
  String? _message;
  bool _isError = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // READ: all records from all users
  Future<void> _loadData() async {
    try {
      final logs = await DatabaseHelper.instance.getAllReadinessLogs();
      final shelters = await DatabaseHelper.instance.getAllShelters();
      if (!mounted) return;
      setState(() {
        _logs = logs;
        _shelters = shelters;
        _isLoading = false;
        _loadError = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = 'Error: Could not load the records.';
      });
    }
  }

  List<ReadinessLog> get _visibleLogs {
    final query = _searchController.text.trim().toLowerCase();
    return _logs.where((log) {
      final tierOk = _filter == 'All' || log.riskTier == _filter;
      final textOk = query.isEmpty ||
          log.userName.toLowerCase().contains(query) ||
          log.details.phone.toLowerCase().contains(query) ||
          (log.shelterName ?? '').toLowerCase().contains(query);
      return tierOk && textOk;
    }).toList();
  }

  int _countTier(String tier) =>
      _logs.where((log) => log.riskTier == tier).length;

  int get _totalPeople =>
      _logs.fold<int>(0, (sum, log) => sum + log.householdSize);

  int get _allergyCount => _logs.where((log) => log.details.hasAllergy).length;

  int get _conditionCount =>
      _logs.where((log) => log.details.hasCondition).length;

  int get _specialNeedsCount =>
      _logs.where((log) => log.details.hasSpecialNeeds).length;

  String get _averageScore {
    if (_logs.isEmpty) return '-';
    final total = _logs.fold<double>(0, (sum, log) => sum + log.readinessScore);
    return '${(total / _logs.length).toStringAsFixed(1)}%';
  }

  void _showMessage(String text, {bool isError = false}) {
    setState(() {
      _message = text;
      _isError = isError;
    });
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor:
            isError ? ClimaColors.coralAlert : ClimaColors.safeGreen,
      ),
    );
  }

  // UPDATE
  Future<void> _editLog(ReadinessLog log) async {
    final updated = await showModalBottomSheet<ReadinessLog>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => AdminEditLogSheet(log: log, shelters: _shelters),
    );
    if (updated == null) return;

    try {
      await DatabaseHelper.instance.updateReadinessLog(updated);
      notifyDataChanged();
    } on ArgumentError catch (e) {
      if (!mounted) return;
      _showMessage('Error: ${e.message}', isError: true);
      return;
    } catch (_) {
      if (!mounted) return;
      _showMessage('Error: The record could not be updated. Please try again.',
          isError: true);
      return;
    }
    await _loadData();
    if (!mounted) return;
    _showMessage(
        'Success! Record for "${updated.userName}" has been updated.');
  }

  // DELETE
  Future<void> _deleteLog(ReadinessLog log) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete record?'),
        content: Text(
            'The record for "${log.userName}" will be permanently deleted. '
            'This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: ClimaColors.coralAlert,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await DatabaseHelper.instance.deleteReadinessLog(log.logId!);
      notifyDataChanged();
    } catch (_) {
      if (!mounted) return;
      _showMessage('Error: The record could not be deleted. Please try again.',
          isError: true);
      return;
    }
    await _loadData();
    if (!mounted) return;
    _showMessage('Record for "${log.userName}" has been deleted.');
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline,
                  size: 48, color: ClimaColors.coralAlert),
              const SizedBox(height: 12),
              Text(_loadError!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () {
                  setState(() => _isLoading = true);
                  _loadData();
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final visible = _visibleLogs;

    return RefreshIndicator(
      onRefresh: _loadData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _buildSummary(),
          if (_message != null) ...[
            const SizedBox(height: 12),
            _buildBanner(),
          ],
          const SizedBox(height: 12),
          _buildSearchAndFilter(visible.length),
          const SizedBox(height: 12),
          if (visible.isEmpty)
            _buildEmptyState()
          else
            ...visible.map(_buildLogCard),
        ],
      ),
    );
  }

  Widget _buildSummary() {
    final textTheme = Theme.of(context).textTheme;
    final primary = Theme.of(context).colorScheme.primary;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.verified_user_rounded,
                    color: ClimaColors.safeGreen),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Signed in as ${widget.adminName}',
                    style: textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'All registrations and readiness records submitted on this device.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _StatTile(
                    label: 'Records',
                    value: '${_logs.length}',
                    color: primary),
                const SizedBox(width: 8),
                _StatTile(
                    label: 'People registered',
                    value: '$_totalPeople',
                    color: primary),
                const SizedBox(width: 8),
                _StatTile(
                    label: 'Average score',
                    value: _averageScore,
                    color: primary),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _StatTile(
                    label: 'Ready',
                    value: '${_countTier('Ready')}',
                    color: adminTierColor('Ready')),
                const SizedBox(width: 8),
                _StatTile(
                    label: 'Moderate',
                    value: '${_countTier('Moderate')}',
                    color: adminTierColor('Moderate')),
                const SizedBox(width: 8),
                _StatTile(
                    label: 'Critical',
                    value: '${_countTier('Critical')}',
                    color: adminTierColor('Critical')),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _StatTile(
                    label: 'Drug allergies',
                    value: '$_allergyCount',
                    color: ClimaColors.coralAlert),
                const SizedBox(width: 8),
                _StatTile(
                    label: 'Medical conditions',
                    value: '$_conditionCount',
                    color: Colors.orange.shade700),
                const SizedBox(width: 8),
                _StatTile(
                    label: 'Special needs',
                    value: '$_specialNeedsCount',
                    color: primary),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBanner() {
    final color = _isError ? ClimaColors.coralAlert : ClimaColors.safeGreen;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color),
      ),
      child: Row(
        children: [
          Icon(
            _isError ? Icons.error_outline : Icons.check_circle_outline,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(_message!)),
          IconButton(
            tooltip: 'Dismiss',
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => _message = null),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilter(int shown) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _searchController,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Search by name, phone or centre',
            prefixIcon: const Icon(Icons.search),
            border: const OutlineInputBorder(),
            suffixIcon: _searchController.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _searchController.clear();
                      setState(() {});
                    },
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: _tierFilters.map((tier) {
            return ChoiceChip(
              label: Text(tier),
              selected: _filter == tier,
              onSelected: (_) => setState(() => _filter = tier),
            );
          }).toList(),
        ),
        const SizedBox(height: 8),
        Text(
          'Showing $shown of ${_logs.length} records',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          const Icon(Icons.inbox_outlined, size: 48),
          const SizedBox(height: 8),
          Text(
            _logs.isEmpty
                ? 'No records have been submitted yet.'
                : 'No records match your search.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildLogCard(ReadinessLog log) {
    final textTheme = Theme.of(context).textTheme;
    final color = adminTierColor(log.riskTier);

    return Card(
      key: ValueKey(log.logId),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: color.withValues(alpha: 0.15),
                  child: Text(
                    '${log.readinessScore.toInt()}%',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: color),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        log.userName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'Record #${log.logId} | Household of ${log.householdSize}',
                        style: textTheme.bodySmall,
                      ),
                      if (log.details.age != 0)
                        Text(
                          '${log.details.householdRole} | ${log.details.gender} | ${log.details.age} yrs',
                          style: textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    log.riskTier,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: color),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Centre: ${log.shelterName ?? '-'}'),
            Text('Updated: ${log.updatedAt}'),
            _buildDetails(log),
            Wrap(
              spacing: 6,
              runSpacing: 0,
              children: [
                _itemChip('Water', log.waterChecked),
                _itemChip('Food', log.foodChecked),
                _itemChip('First aid', log.firstAidChecked),
                _itemChip('Power bank', log.powerbankChecked),
                _itemChip('Documents', log.docsChecked),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: () => _editLog(log),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit'),
                ),
                TextButton.icon(
                  onPressed: () => _deleteLog(log),
                  style: TextButton.styleFrom(
                      foregroundColor: ClimaColors.coralAlert),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Registration and medical details (only the admin can see them)
  Widget _buildDetails(ReadinessLog log) {
    final d = log.details;
    final isOldRecord = d.age == 0;
    final alerts = <String>[
      if (d.hasAllergy) 'Drug allergy',
      if (d.hasCondition) 'Medical condition',
      ...d.specialNeedLabels,
    ];
    final hasWarning = d.hasAllergy || d.hasCondition;

    return ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      leading: Icon(
        hasWarning ? Icons.warning_amber_rounded : Icons.badge_outlined,
        color: hasWarning ? ClimaColors.coralAlert : null,
      ),
      title: const Text('Registration & medical details'),
      subtitle: Text(
        isOldRecord
            ? 'Not recorded (old record)'
            : alerts.isEmpty
                ? 'No medical alerts'
                : alerts.join(' | '),
        style: TextStyle(
          color: hasWarning ? ClimaColors.coralAlert : null,
          fontWeight: hasWarning ? FontWeight.w600 : null,
        ),
      ),
      children: isOldRecord
          ? [
              const Text(
                'This record was made before registration details existed. '
                'Use Edit to add them.',
              ),
            ]
          : [
              _detailRow('Age', '${d.age}'),
              _detailRow('Gender', d.gender),
              _detailRow('Role in household', d.householdRole),
              _detailRow('Phone', d.phone),
              _detailRow('Blood type', d.bloodType),
              _detailRow(
                'Medical conditions',
                d.hasCondition ? d.medicalConditions : 'None',
                valueColor: d.hasCondition ? Colors.orange.shade700 : null,
              ),
              _detailRow(
                'Drug allergies',
                d.hasAllergy ? d.drugAllergies : 'None',
                valueColor: d.hasAllergy ? ClimaColors.coralAlert : null,
              ),
              _detailRow(
                'Regular medication',
                d.takesMedication ? d.currentMedication : 'None',
              ),
              _detailRow(
                'Special diet',
                d.specialDiet.isEmpty ? 'None' : d.specialDiet,
              ),
              _detailRow(
                'Special needs',
                d.hasSpecialNeeds ? d.specialNeedLabels.join(', ') : 'None',
              ),
              _detailRow(
                'Emergency contact',
                '${d.emergencyName} (${d.emergencyPhone})',
              ),
            ],
    );
  }

  Widget _detailRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 128,
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              style: TextStyle(color: valueColor, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _itemChip(String label, bool done) {
    return Chip(
      avatar: Icon(
        done ? Icons.check_circle : Icons.cancel_outlined,
        size: 18,
        color: done ? ClimaColors.safeGreen : ClimaColors.coralAlert,
      ),
      label: Text(label),
      labelStyle: const TextStyle(fontSize: 12),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _StatTile({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold, color: color),
            ),
            const SizedBox(height: 2),
            Text(label, style: textTheme.bodySmall, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
// END OF FILE