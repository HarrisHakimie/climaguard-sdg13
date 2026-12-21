import 'package:flutter/material.dart';
import 'language_store.dart';
import 'readiness_extras.dart';
import '../../models/readiness_log_model.dart';
import '../../models/shelter_model.dart';
import '../../services/database_helper.dart';
import '../../services/data_signal.dart';
import '../../theme/app_theme.dart';

// Saved language choice
const String _languageKey = 'm3_is_malay';

// Estimated needs for 72 hours
const double _waterPerPersonPerDay = 3.8;
const int _mealsPerDay = 3;
const int _days = 3;

String _waterNeeded(int people) =>
    (people * _waterPerPersonPerDay * _days).toStringAsFixed(1);

int _mealsNeeded(int people) => people * _mealsPerDay * _days;

Color _tierColor(String tier) {
  switch (tier) {
    case 'Ready':
      return ClimaColors.safeGreen;
    case 'Moderate':
      return Colors.orange.shade700;
    default:
      return ClimaColors.coralAlert;
  }
}

class M3ReadinessScreen extends StatefulWidget {
  const M3ReadinessScreen({super.key});

  @override
  State<M3ReadinessScreen> createState() => _M3ReadinessScreenState();
}

class _M3ReadinessScreenState extends State<M3ReadinessScreen> {
  final _nameController = TextEditingController();
  final _householdController = TextEditingController(text: '4');
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();

  bool _water = false;
  bool _food = false;
  bool _firstAid = false;
  bool _powerbank = false;
  bool _docs = false;

  List<Shelter> _shelters = [];
  List<ReadinessLog> _logs = [];
  int? _selectedShelterId;
  int? _editingId;
  int? _resultId;
  ReadinessLog? _result;
  String _filter = 'All';
  String? _message;
  bool _isError = false;
  bool _isLoading = true;
  bool _isMalay = false;

  String _t(String english, String malay) => _isMalay ? malay : english;

  String _tierName(String tier) {
    switch (tier) {
      case 'Ready':
        return _t('Ready', 'Sedia');
      case 'Moderate':
        return _t('Moderate', 'Sederhana');
      case 'Critical':
        return _t('Critical', 'Kritikal');
      default:
        return _t('All', 'Semua');
    }
  }

  String _statusName(String status) {
    if (status == 'Open') return _t('Open', 'Dibuka');
    if (status == 'Full') return _t('Full', 'Penuh');
    if (status == 'Limited') return _t('Limited', 'Terhad');
    return status;
  }

  List<String> _missingItems(ReadinessLog log) {
    final water = _waterNeeded(log.householdSize);
    final meals = _mealsNeeded(log.householdSize);
    return [
      if (!log.waterChecked) _t('Water: $water litres', 'Air: $water liter'),
      if (!log.foodChecked)
        _t('Food: $meals meals', 'Makanan: $meals hidangan'),
      if (!log.firstAidChecked)
        _t('First aid kit and medicine', 'Kit pertolongan cemas dan ubat'),
      if (!log.powerbankChecked)
        _t('Power bank, flashlight and whistle',
            'Powerbank, lampu suluh dan wisel'),
      if (!log.docsChecked)
        _t('Original documents in a waterproof bag', 'Dokumen asli dalam beg kalis air'),
    ];
  }

  @override
  void initState() {
    super.initState();
    appDataChanged.addListener(_onDataChanged);
    _loadData();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _householdController.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    appDataChanged.removeListener(_onDataChanged);
    super.dispose();
  }

  void _onDataChanged() {
    if (mounted) _loadData();
  }

  Future<void> _loadData() async {
    final prefs = await LanguageStore.getInstance();
    final shelters = await DatabaseHelper.instance.getAllShelters();
    final logs = await DatabaseHelper.instance.getAllReadinessLogs();
    if (!mounted) return;
    setState(() {
      _isMalay = prefs.getBool(_languageKey) ?? false;
      _shelters = shelters;
      _logs = logs;
      if (_shelters.isNotEmpty) {
        _selectedShelterId ??= _shelters.first.shelterId;
      }
      _isLoading = false;
    });
  }

  Future<void> _changeLanguage(bool isMalay) async {
    setState(() {
      _isMalay = isMalay;
      _message = null;
    });
    ScaffoldMessenger.of(context).clearSnackBars();
    final prefs = await LanguageStore.getInstance();
    await prefs.setBool(_languageKey, isMalay);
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

  void _resetForm() {
    setState(() {
      _nameController.clear();
      _householdController.text = '4';
      _water = false;
      _food = false;
      _firstAid = false;
      _powerbank = false;
      _docs = false;
      _editingId = null;
    });
  }

  // CREATE and UPDATE
  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final name = _nameController.text.trim();
    final household = int.tryParse(_householdController.text.trim());

    if (name.isEmpty) {
      _showMessage(
          _t('Error: Please enter the head of household name.',
              'Ralat: Sila masukkan nama ketua isi rumah.'),
          isError: true);
      return;
    }
    if (household == null || household < 1 || household > 30) {
      _showMessage(
          _t('Error: Household size must be between 1 and 30.',
              'Ralat: Isi rumah mestilah antara 1 hingga 30 orang.'),
          isError: true);
      return;
    }
    if (_selectedShelterId == null) {
      _showMessage(
          _t('Error: Please select an evacuation centre.',
              'Ralat: Sila pilih pusat pemindahan.'),
          isError: true);
      return;
    }

    // Score: 20% per item, minus 10% if household > 4 without water/food
    final checked = [_water, _food, _firstAid, _powerbank, _docs]
        .where((item) => item)
        .length;
    double score = checked * 20.0;
    if (household > 4 && (!_water || !_food)) {
      score = (score - 10).clamp(0.0, 100.0).toDouble();
    }
    final tier = score >= 80
        ? 'Ready'
        : score >= 40
            ? 'Moderate'
            : 'Critical';

    final log = ReadinessLog(
      logId: _editingId,
      userName: name,
      householdSize: household,
      waterChecked: _water,
      foodChecked: _food,
      firstAidChecked: _firstAid,
      powerbankChecked: _powerbank,
      docsChecked: _docs,
      readinessScore: score,
      riskTier: tier,
      shelterId: _selectedShelterId!,
      updatedAt: DateTime.now().toString().substring(0, 16),
    );

    final isUpdate = _editingId != null;
    int savedId;
    if (isUpdate) {
      savedId = _editingId!;
      await DatabaseHelper.instance.updateReadinessLog(log);
    } else {
      savedId = await DatabaseHelper.instance.insertReadinessLog(log);
    }
    await _loadData();
    if (!mounted) return;

    setState(() {
      _result = log;
      _resultId = savedId;
    });
    _resetForm();
    _showMessage(isUpdate
        ? _t('Success! Record for "$name" has been updated.',
            'Berjaya! Rekod "$name" telah dikemas kini.')
        : _t('Success! Record for "$name" has been saved.',
            'Berjaya! Rekod "$name" telah disimpan.'));
  }

  void _startEdit(ReadinessLog log) {
    setState(() {
      _editingId = log.logId;
      _nameController.text = log.userName;
      _householdController.text = '${log.householdSize}';
      _selectedShelterId = log.shelterId;
      _water = log.waterChecked;
      _food = log.foodChecked;
      _firstAid = log.firstAidChecked;
      _powerbank = log.powerbankChecked;
      _docs = log.docsChecked;
      _message = null;
    });
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOut,
      );
    }
  }

  // DELETE
  Future<void> _confirmDelete(ReadinessLog log) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t('Delete record?', 'Padam rekod?')),
        content: Text(_t(
            'The record for "${log.userName}" will be permanently deleted.',
            'Rekod "${log.userName}" akan dipadam terus.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_t('Cancel', 'Batal')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: ClimaColors.coralAlert,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_t('Delete', 'Padam')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await DatabaseHelper.instance.deleteReadinessLog(log.logId!);
    await _loadData();
    if (!mounted) return;

    if (_editingId == log.logId) _resetForm();
    if (_resultId == log.logId) setState(() => _result = null);
    _showMessage(_t('Record for "${log.userName}" has been deleted.',
        'Rekod "${log.userName}" telah dipadam.'));
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return ListView(
      controller: _scrollController,
      padding: const EdgeInsets.all(16),
      children: [
        _buildLanguageSwitch(),
        const SizedBox(height: 12),
        if (_message != null) ...[
          _buildBanner(),
          const SizedBox(height: 12),
        ],
        _buildForm(),
        const SizedBox(height: 12),
        if (_result != null) ...[
          _buildResult(_result!),
          const SizedBox(height: 12),
        ],
        ReadinessExtras(isMalay: _isMalay, shelterId: _selectedShelterId, logs: _logs),
        ..._buildHistory(),
      ],
    );
  }

  Widget _buildLanguageSwitch() {
    return Align(
      alignment: Alignment.centerRight,
      child: SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('English')),
          ButtonSegment(value: true, label: Text('Melayu')),
        ],
        selected: {_isMalay},
        onSelectionChanged: (selection) => _changeLanguage(selection.first),
      ),
    );
  }

  Widget _buildBanner() {
    final color = _isError ? ClimaColors.coralAlert : ClimaColors.safeGreen;
    return Container(
      padding: const EdgeInsets.all(12),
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
        ],
      ),
    );
  }

  Widget _buildForm() {
    final textTheme = Theme.of(context).textTheme;
    final people = int.tryParse(_householdController.text.trim()) ?? 0;
    final validPeople = people >= 1 && people <= 30;
    final selectedIsFull = _shelters.any(
      (s) => s.shelterId == _selectedShelterId && s.status == 'Full',
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _editingId == null
                  ? _t('72-Hour Readiness Check',
                      'Penilaian Kesiapsiagaan 72 Jam')
                  : _t('Update Record', 'Kemas Kini Rekod'),
              style:
                  textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              decoration: InputDecoration(
                labelText:
                    _t('Head of Household Name', 'Nama Ketua Keluarga'),
                prefixIcon: const Icon(Icons.person_outline),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _householdController,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: _t('Household Size', 'Bilangan Ahli Isi Rumah'),
                prefixIcon: const Icon(Icons.groups_outlined),
                border: const OutlineInputBorder(),
              ),
            ),
            if (validPeople) ...[
              const SizedBox(height: 8),
              Text(
                _t(
                    '3-day needs: ${_waterNeeded(people)} litres of water, '
                        '${_mealsNeeded(people)} meals',
                    'Keperluan 3 hari: ${_waterNeeded(people)} liter air, '
                        '${_mealsNeeded(people)} hidangan makanan'),
                style:
                    textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: ValueKey('$_selectedShelterId-$_isMalay'),
              initialValue: _selectedShelterId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: _t('Preferred Evacuation Centre', 'PPS Pilihan'),
                prefixIcon: const Icon(Icons.location_city_outlined),
                border: const OutlineInputBorder(),
              ),
              items: _shelters.map((shelter) {
                return DropdownMenuItem<int>(
                  value: shelter.shelterId,
                  child: Text(
                    '${shelter.name} (${_statusName(shelter.status)})',
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: (value) => setState(() => _selectedShelterId = value),
            ),
            if (selectedIsFull) ...[
              const SizedBox(height: 6),
              Text(
                _t('Warning: This centre is full. Please choose another.',
                    'Amaran: PPS ini sudah penuh. Sila pilih PPS lain.'),
                style: const TextStyle(color: ClimaColors.coralAlert),
              ),
            ],
            const SizedBox(height: 12),
            _checkItem(_t('Clean drinking water', 'Air minuman bersih'),
                _water, (v) => _water = v),
            _checkItem(_t('Non-perishable food', 'Makanan tahan lama'), _food,
                (v) => _food = v),
            _checkItem(
                _t('First aid kit & medicine', 'Kit pertolongan cemas & ubat'),
                _firstAid,
                (v) => _firstAid = v),
            _checkItem(
                _t('Power bank, flashlight & whistle',
                    'Powerbank, lampu suluh & wisel'),
                _powerbank,
                (v) => _powerbank = v),
            _checkItem(
                _t('Original documents in a waterproof bag', 'Dokumen asli dalam beg kalis air'),
                _docs,
                (v) => _docs = v),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: _submit,
                icon: const Icon(Icons.calculate_rounded),
                label: Text(_editingId == null
                    ? _t('Calculate & Save', 'Kira Skor & Simpan')
                    : _t('Recalculate & Update', 'Kira Semula & Kemas Kini')),
              ),
            ),
            Center(
              child: TextButton(
                onPressed: () {
                  _resetForm();
                  setState(() => _message = null);
                },
                child: Text(_editingId == null
                    ? _t('Clear Form', 'Kosongkan Borang')
                    : _t('Cancel Edit', 'Batal Edit')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _checkItem(String title, bool value, void Function(bool) assign) {
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      value: value,
      onChanged: (v) => setState(() => assign(v ?? false)),
    );
  }

  Widget _buildResult(ReadinessLog log) {
    final textTheme = Theme.of(context).textTheme;
    final color = _tierColor(log.riskTier);
    final missing = _missingItems(log);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_t('Result', 'Keputusan')}: ${log.userName}',
              style:
                  textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: log.readinessScore / 100,
              minHeight: 10,
              color: color,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 8),
            Text(
              '${log.readinessScore.toInt()}% - ${_tierName(log.riskTier)}',
              style: textTheme.titleLarge
                  ?.copyWith(color: color, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (missing.isEmpty)
              Text(_t('Kit complete. Keep your emergency bag near the exit.',
                  'Kit lengkap. Letak beg kecemasan dekat pintu keluar.'))
            else ...[
              Text(_t('Still needed:', 'Perlu disediakan:')),
              ...missing.map((item) => Text('• $item')),
            ],
          ],
        ),
      ),
    );
  }

  // READ: record history with search and filter
  List<Widget> _buildHistory() {
    final query = _searchController.text.trim().toLowerCase();
    final visible = _logs.where((log) {
      final matchTier = _filter == 'All' || log.riskTier == _filter;
      return matchTier && log.userName.toLowerCase().contains(query);
    }).toList();

    return [
      Text(
        '${_t('Record History', 'Sejarah Rekod')} (${visible.length})',
        style: Theme.of(context)
            .textTheme
            .titleMedium
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _searchController,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: _t('Search by name', 'Cari nama'),
          prefixIcon: const Icon(Icons.search),
          border: const OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: ['All', 'Ready', 'Moderate', 'Critical'].map((tier) {
          return ChoiceChip(
            label: Text(_tierName(tier)),
            selected: _filter == tier,
            onSelected: (_) => setState(() => _filter = tier),
          );
        }).toList(),
      ),
      const SizedBox(height: 8),
      if (visible.isEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: Text(_t('No records found.', 'Tiada rekod dijumpai.')),
          ),
        ),
      ...visible.map(_buildLogCard),
    ];
  }

  Widget _buildLogCard(ReadinessLog log) {
    final color = _tierColor(log.riskTier);
    final missing = _missingItems(log);

    return Card(
      key: ValueKey(log.logId),
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        shape: const Border(),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.15),
          child: Text(
            '${log.readinessScore.toInt()}%',
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.bold, color: color),
          ),
        ),
        title: Text(_t('${log.userName} - household of ${log.householdSize}',
            '${log.userName} - ${log.householdSize} orang')),
        subtitle: Text('${_tierName(log.riskTier)} | ${log.updatedAt}'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${_t('Centre', 'PPS')}: ${log.shelterName ?? '-'}'),
          Text(missing.isEmpty
              ? _t('All items complete.', 'Semua item lengkap.')
              : '${_t('Missing', 'Belum cukup')}: ${missing.join(', ')}'),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () => _startEdit(log),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit'),
              ),
              TextButton.icon(
                onPressed: () => _confirmDelete(log),
                icon: const Icon(Icons.delete_outline),
                label: Text(_t('Delete', 'Padam')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
// END OF FILE