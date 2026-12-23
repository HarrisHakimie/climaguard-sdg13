import 'package:flutter/material.dart';
import 'language_store.dart';
import 'readiness_extras.dart';
import '../../models/readiness_log_model.dart';
import '../../models/shelter_model.dart';
import '../../services/data_signal.dart';
import '../../services/database_helper.dart';
import '../../services/readiness_calculator.dart';
import '../../services/registration_rules.dart';
import '../../theme/app_theme.dart';
import '../../widgets/registration_fields.dart';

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

// User page: register a household, answer the readiness checklist and see
// the score. Viewing, editing and deleting records is done by the admin.
class M3ReadinessScreen extends StatefulWidget {
  const M3ReadinessScreen({super.key});

  @override
  State<M3ReadinessScreen> createState() => _M3ReadinessScreenState();
}

class _M3ReadinessScreenState extends State<M3ReadinessScreen> {
  final _nameController = TextEditingController();
  final _householdController = TextEditingController(text: '4');
  final _scrollController = ScrollController();
  final _form = RegistrationForm();

  bool _water = false;
  bool _food = false;
  bool _firstAid = false;
  bool _powerbank = false;
  bool _docs = false;

  List<Shelter> _shelters = [];
  int? _selectedShelterId;
  ReadinessLog? _result;
  String? _message;
  bool _isError = false;
  bool _isLoading = true;
  bool _isSaving = false;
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

  Shelter? get _selectedShelter {
    for (final shelter in _shelters) {
      if (shelter.shelterId == _selectedShelterId) return shelter;
    }
    return null;
  }

  String _shelterName(int shelterId) {
    for (final shelter in _shelters) {
      if (shelter.shelterId == shelterId) return shelter.name;
    }
    return '-';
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
        _t('Original documents in a waterproof bag',
            'Dokumen asli dalam beg kalis air'),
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
    _scrollController.dispose();
    _form.dispose();
    appDataChanged.removeListener(_onDataChanged);
    super.dispose();
  }

  void _onDataChanged() {
    if (mounted) _loadData();
  }

  Future<void> _loadData() async {
    final prefs = await LanguageStore.getInstance();
    final shelters = await DatabaseHelper.instance.getAllShelters();
    if (!mounted) return;
    setState(() {
      _isMalay = prefs.getBool(_languageKey) ?? false;
      _shelters = shelters;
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
      _form.clear();
      _water = false;
      _food = false;
      _firstAid = false;
      _powerbank = false;
      _docs = false;
    });
  }

  void _scrollToTop() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOut,
      );
    }
  }

  // CREATE: register the household and calculate the readiness score
  Future<void> _submit() async {
    if (_isSaving) return;
    FocusScope.of(context).unfocus();
    final name = _nameController.text.trim();
    final household = int.tryParse(_householdController.text.trim());

    if (name.isEmpty) {
      _showMessage(
          _t('Error: Please enter your full name.',
              'Ralat: Sila masukkan nama penuh anda.'),
          isError: true);
      return;
    }
    if (name.length > RegistrationRules.maxNameLength) {
      _showMessage(
          _t('Error: Name must be at most ${RegistrationRules.maxNameLength} characters.',
              'Ralat: Nama paling banyak ${RegistrationRules.maxNameLength} aksara.'),
          isError: true);
      return;
    }
    final formError = _form.validate(isMalay: _isMalay);
    if (formError != null) {
      _showMessage(formError, isError: true);
      return;
    }
    if (household == null ||
        household < RegistrationRules.minHousehold ||
        household > RegistrationRules.maxHousehold) {
      _showMessage(
          _t('Error: Household size must be between ${RegistrationRules.minHousehold} and ${RegistrationRules.maxHousehold}.',
              'Ralat: Isi rumah mestilah antara ${RegistrationRules.minHousehold} hingga ${RegistrationRules.maxHousehold} orang.'),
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

    // Read the centre again so the space check uses the newest numbers
    final shelter =
        await DatabaseHelper.instance.getShelterById(_selectedShelterId!);
    if (!mounted) return;
    if (shelter == null) {
      _showMessage(
          _t('Error: This evacuation centre no longer exists. Please choose another.',
              'Ralat: PPS ini sudah tiada. Sila pilih PPS lain.'),
          isError: true);
      await _loadData();
      return;
    }
    if (household > shelter.spacesLeft) {
      _showMessage(
          _t('Error: "${shelter.name}" has only ${shelter.spacesLeft} spaces left for $household people. Please choose another centre.',
              'Ralat: "${shelter.name}" hanya ada ${shelter.spacesLeft} ruang kosong untuk $household orang. Sila pilih PPS lain.'),
          isError: true);
      await _loadData();
      return;
    }

    final score = ReadinessCalculator.score(
      water: _water,
      food: _food,
      firstAid: _firstAid,
      powerbank: _powerbank,
      docs: _docs,
      householdSize: household,
    );

    final log = ReadinessLog(
      userName: name,
      householdSize: household,
      waterChecked: _water,
      foodChecked: _food,
      firstAidChecked: _firstAid,
      powerbankChecked: _powerbank,
      docsChecked: _docs,
      readinessScore: score,
      riskTier: ReadinessCalculator.tierFor(score),
      shelterId: _selectedShelterId!,
      updatedAt: DateTime.now().toString().substring(0, 16),
      details: _form.toDetails(),
    );

    setState(() => _isSaving = true);
    try {
      await DatabaseHelper.instance.insertReadinessLog(log);
    } on ArgumentError catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showMessage('${_t('Error', 'Ralat')}: ${e.message}', isError: true);
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showMessage(
          _t('Error: The record could not be saved. Please try again.',
              'Ralat: Rekod tidak dapat disimpan. Sila cuba lagi.'),
          isError: true);
      return;
    }
    if (!mounted) return;

    setState(() {
      _result = log;
      _isSaving = false;
    });
    _resetForm();
    // Tells the Readiness extras, the Shelters tab and this screen to reload
    notifyDataChanged();
    _showMessage(_t('Success! Registration for "$name" has been saved.',
        'Berjaya! Pendaftaran "$name" telah disimpan.'));
    _scrollToTop();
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
        if (_result != null) ...[
          _buildResult(_result!),
          const SizedBox(height: 12),
        ],
        _buildForm(),
        const SizedBox(height: 12),
        ReadinessExtras(isMalay: _isMalay, shelterId: _selectedShelterId),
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
    final validPeople = people >= RegistrationRules.minHousehold &&
        people <= RegistrationRules.maxHousehold;
    final selected = _selectedShelter;
    final selectedIsFull = selected != null && selected.spacesLeft == 0;
    final tooBig = selected != null &&
        !selectedIsFull &&
        validPeople &&
        people > selected.spacesLeft;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _t('Registration & 72-Hour Readiness Check',
                  'Pendaftaran & Penilaian Kesiapsiagaan 72 Jam'),
              style:
                  textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            FormSectionTitle(
              text: _t('About you', 'Tentang anda'),
              icon: Icons.person_outline,
            ),
            TextField(
              controller: _nameController,
              decoration: InputDecoration(
                labelText: _t('Full name', 'Nama penuh'),
                prefixIcon: const Icon(Icons.person_outline),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            RegistrationPersonFields(
              form: _form,
              isMalay: _isMalay,
              onChanged: () => setState(() {}),
            ),
            FormSectionTitle(
              text: _t('Household', 'Isi rumah'),
              icon: Icons.groups_outlined,
            ),
            TextField(
              controller: _householdController,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: _t('Household Size (people)',
                    'Bilangan Ahli Isi Rumah (orang)'),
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
            RegistrationCareFields(
              form: _form,
              isMalay: _isMalay,
              onChanged: () => setState(() {}),
            ),
            FormSectionTitle(
              text: _t('Evacuation centre', 'Pusat pemindahan (PPS)'),
              icon: Icons.location_city_outlined,
            ),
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
            if (selected != null) ...[
              const SizedBox(height: 6),
              Text(
                '${_t('Spaces left', 'Ruang kosong')}: '
                '${selected.spacesLeft} / ${selected.capacity}',
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (selectedIsFull) ...[
              const SizedBox(height: 6),
              Text(
                _t('Warning: This centre is full. Please choose another.',
                    'Amaran: PPS ini sudah penuh. Sila pilih PPS lain.'),
                style: const TextStyle(color: ClimaColors.coralAlert),
              ),
            ],
            if (tooBig) ...[
              const SizedBox(height: 6),
              Text(
                _t('Warning: Your household ($people) is bigger than the spaces left. Please choose another centre.',
                    'Amaran: Isi rumah anda ($people) melebihi ruang kosong. Sila pilih PPS lain.'),
                style: const TextStyle(color: ClimaColors.coralAlert),
              ),
            ],
            FormSectionTitle(
              text: _t('Readiness checklist', 'Senarai semak kesiapsiagaan'),
              icon: Icons.checklist_rounded,
            ),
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
                _t('Original documents in a waterproof bag',
                    'Dokumen asli dalam beg kalis air'),
                _docs,
                (v) => _docs = v),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: _isSaving ? null : _submit,
                icon: const Icon(Icons.calculate_rounded),
                label: Text(_t('Register & Calculate Score',
                    'Daftar & Kira Skor')),
              ),
            ),
            Center(
              child: TextButton(
                onPressed: () {
                  _resetForm();
                  setState(() => _message = null);
                },
                child: Text(_t('Clear Form', 'Kosongkan Borang')),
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
            const SizedBox(height: 4),
            Text(
              '${_t('Registered at', 'Didaftarkan di')}: '
              '${_shelterName(log.shelterId)}',
              style: textTheme.bodyMedium,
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
}
// END OF FILE
