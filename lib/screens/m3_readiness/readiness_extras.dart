import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/data_signal.dart';
import '../../services/database_helper.dart';
import 'language_store.dart';

// Extra go-bag items: key, English, Malay
const List<List<String>> _baseItems = [
  ['clothes', 'Clothes for 3 days', 'Pakaian untuk 3 hari'],
  ['blanket', 'Blanket or sleeping mat', 'Selimut atau tikar'],
  ['toiletries', 'Toiletries', 'Barang mandian'],
  ['cash', 'Some cash', 'Sedikit wang tunai'],
  ['radio', 'Battery radio', 'Radio bateri'],
  ['mask', 'Face masks', 'Pelitup muka'],
];

// Special needs: key, chip English, chip Malay, item English, item Malay
const List<List<String>> _needs = [
  ['baby', 'Baby', 'Bayi', 'Baby milk and diapers', 'Susu bayi dan lampin'],
  [
    'elderly',
    'Elderly / OKU',
    'Warga emas / OKU',
    'Walking aid and glasses',
    'Alat bantu jalan dan cermin mata'
  ],
  [
    'medicine',
    'Medication',
    'Ubat',
    'Daily medication and prescription',
    'Ubat harian dan preskripsi'
  ],
  [
    'pet',
    'Pet',
    'Haiwan',
    'Pet food and carrier',
    'Makanan dan sangkar haiwan'
  ],
];

class ReadinessExtras extends StatefulWidget {
  const ReadinessExtras({
    super.key,
    required this.isMalay,
    required this.shelterId,
  });

  final bool isMalay;
  final int? shelterId;

  @override
  State<ReadinessExtras> createState() => _ReadinessExtrasState();
}

class _ReadinessExtrasState extends State<ReadinessExtras>
    with AutomaticKeepAliveClientMixin {
  LanguageStore? _store;
  List<Map<String, Object?>> _shelters = [];
  ReadinessStats? _stats;

  @override
  bool get wantKeepAlive => true;

  String _t(String english, String malay) => widget.isMalay ? malay : english;

  bool _get(String key) => _store?.getBool(key) ?? false;

  Future<void> _set(String key, bool value) async {
    await _store?.setBool(key, value);
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    appDataChanged.addListener(_onDataChanged);
    _load();
  }

  @override
  void dispose() {
    appDataChanged.removeListener(_onDataChanged);
    super.dispose();
  }

  // A registration, an admin edit or an admin delete changes the spaces left
  // and the statistics, so load them again.
  void _onDataChanged() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    final store = await LanguageStore.getInstance();
    final db = await DatabaseHelper.instance.database;
    final shelters = await db.query('shelters');
    final stats = await DatabaseHelper.instance.getReadinessStats();
    if (!mounted) return;
    setState(() {
      _store = store;
      _shelters = shelters;
      _stats = stats;
    });
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_t('Copied', 'Disalin'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: [
        _centreCard(),
        _bagCard(),
        _statsCard(),
        _tipsCard(),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _centreCard() {
    final matches =
        _shelters.where((s) => s['shelter_id'] == widget.shelterId);
    if (matches.isEmpty) return const SizedBox.shrink();
    final shelter = matches.first;
    final capacity = shelter['capacity'] as int;
    final occupied = shelter['occupied'] as int;

    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.location_city_outlined),
            title: Text('${shelter['name']}'),
            subtitle: Text('${shelter['district']}\n'
                '${_t('Spaces left', 'Ruang kosong')}: '
                '${capacity - occupied} / $capacity\n'
                '${_t('Sample data', 'Data contoh')}'),
            isThreeLine: true,
          ),
          _phoneTile(_t('Centre phone', 'Telefon PPS'),
              '${shelter['contact_phone']}'),
          _phoneTile(_t('Emergency', 'Kecemasan'), '999'),
        ],
      ),
    );
  }

  Widget _phoneTile(String label, String number) {
    return ListTile(
      leading: const Icon(Icons.phone_outlined),
      title: Text(number),
      subtitle: Text(label),
      trailing: IconButton(
        icon: const Icon(Icons.copy),
        onPressed: () => _copy(number),
      ),
    );
  }

  Widget _bagCard() {
    final items = <List<String>>[
      for (final item in _baseItems)
        ['bag_${item[0]}', _t(item[1], item[2])],
      for (final need in _needs)
        if (_get('need_${need[0]}'))
          ['bag_${need[0]}', _t(need[3], need[4])],
    ];
    final packed = items.where((item) => _get(item[0])).length;
    final missing = items
        .where((item) => !_get(item[0]))
        .map((item) => '- ${item[1]}')
        .join('\n');

    return Card(
      child: ExpansionTile(
        shape: const Border(),
        leading: const Icon(Icons.backpack_outlined),
        title: Text(_t('Extra go-bag items', 'Barang tambahan')),
        subtitle: Text('$packed / ${items.length} ${_t('packed', 'siap')}'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          LinearProgressIndicator(value: packed / items.length, minHeight: 8),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final need in _needs)
                FilterChip(
                  label: Text(_t(need[1], need[2])),
                  selected: _get('need_${need[0]}'),
                  onSelected: (value) => _set('need_${need[0]}', value),
                ),
            ],
          ),
          for (final item in items)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(item[1]),
              value: _get(item[0]),
              onChanged: (value) => _set(item[0], value ?? false),
            ),
          TextButton.icon(
            onPressed: () => _copy(missing.isEmpty
                ? _t('All items packed', 'Semua barang siap')
                : missing),
            icon: const Icon(Icons.copy),
            label: Text(_t('Copy missing list', 'Salin senarai belum siap')),
          ),
        ],
      ),
    );
  }

  // Summary numbers only. Personal details are only visible to the admin.
  Widget _statsCard() {
    final stats = _stats;
    if (stats == null || stats.total == 0) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _stat('${stats.total}', _t('Registered', 'Didaftar')),
            _stat('${stats.average.round()}%', _t('Average', 'Purata')),
            _stat('${stats.ready}', _t('Ready', 'Sedia')),
          ],
        ),
      ),
    );
  }

  Widget _stat(String value, String label) {
    return Column(
      children: [
        Text(value, style: Theme.of(context).textTheme.headlineSmall),
        Text(label),
      ],
    );
  }

  Widget _tipsCard() {
    return Card(
      child: Column(
        children: [
          _tip(
            _t('Before a flood', 'Sebelum banjir'),
            _t(
                '• Pack your emergency bag\n• Know your nearest centre\n• Charge your phone and power bank',
                '• Sediakan beg kecemasan\n• Kenal pasti PPS terdekat\n• Cas telefon dan powerbank'),
          ),
          _tip(
            _t('During a flood', 'Semasa banjir'),
            _t(
                '• Switch off main power only if safe and dry\n• Do not walk or drive through floodwater\n• Follow instructions from authorities',
                '• Tutup suis utama hanya jika selamat dan kering\n• Jangan redah air banjir\n• Ikut arahan pihak berkuasa'),
          ),
          _tip(
            _t('After a flood', 'Selepas banjir'),
            _t(
                '• Return only when authorities say it is safe\n• Do not use wet electrical items\n• Boil water before drinking',
                '• Balik bila pihak berkuasa sahkan selamat\n• Jangan guna alat elektrik yang basah\n• Masak air sebelum minum'),
          ),
        ],
      ),
    );
  }

  Widget _tip(String title, String body) {
    return ExpansionTile(
      shape: const Border(),
      leading: const Icon(Icons.tips_and_updates_outlined),
      title: Text(title),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedAlignment: Alignment.centerLeft,
      children: [Text(body)],
    );
  }
}
// END OF FILE