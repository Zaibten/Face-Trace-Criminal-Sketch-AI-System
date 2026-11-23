// ═══════════════════════════════════════════════════════════════════════════════
//  records_screen.dart
//    • RecordsScreen      – online criminal records, filters, "match my photo"
//    • RecordDetailScreen – full details of one record + similar records
//    • FtMatchPanel       – "possible match in records" card
// ═══════════════════════════════════════════════════════════════════════════════
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../constants/ft_core.dart';

// ─────────────────────────────────────────────────────────────────────────────
//  RECORDS LIST
// ─────────────────────────────────────────────────────────────────────────────
class RecordsScreen extends StatefulWidget {
  static const String routeName = '/records';
  const RecordsScreen({Key? key, required bool embedded}) : super(key: key);
  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  final _search = TextEditingController();
  static const MethodChannel _imageChannel =
    MethodChannel('com.example.pictureai/image_picker');

  List<Map<String, dynamic>> _records = [];
  final Map<String, String> _filters = {};
  bool _loading = true;
  String? _error;
  int _total = 0;

  // photo-match mode
  bool _matching = false;
  Uint8List? _photoBytes;
  List<Map<String, dynamic>>? _photoMatches;
  Map<String, dynamic> _photoAttrs = {};

  bool get _photoMode => _photoBytes != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = <String, String>{..._filters};
      if (_search.text.trim().isNotEmpty) q['q'] = _search.text.trim();
      final body = await FtApi.get('/api/records', q);
      if (!mounted) return;
      setState(() {
        _records = FtApi.list(body['records']);
        _total = (body['total'] as num?)?.toInt() ?? _records.length;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = ftErr(e);
        _loading = false;
      });
    }
  }

  // ── Photo matching ──────────────────────────────────────────────────────────
  Future<void> _pickPhoto() async {
    final src = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: FtC.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded, color: FtC.blue),
              title: const Text('Choose from gallery',
                  style: TextStyle(color: FtC.textPrimary)),
              onTap: () => Navigator.pop(context, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded, color: FtC.blue),
              title: const Text('Take a photo',
                  style: TextStyle(color: FtC.textPrimary)),
              onTap: () => Navigator.pop(context, 'camera'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (src == null) return;

    try {
      final result = await _imageChannel.invokeMethod<Map<dynamic, dynamic>>(
        'pickImage',
        {'source': src},
      );

      if (result == null || result['bytes'] == null) return;

      final bytes = Uint8List.fromList((result['bytes'] as Uint8List));
      final mime = result['mimeType']?.toString() ?? 'image/jpeg';

      if (!mounted) return;

      setState(() {
        _matching = true;
        _photoBytes = bytes;
        _photoMatches = null;
        _photoAttrs = {};
      });

      HapticFeedback.mediumImpact();

      final body = await FtApi.post('/api/match-photo', {
        'imageBase64': base64Encode(bytes),
        'mimeType': mime,
      });

      if (!mounted) return;

      setState(() {
        _photoMatches = FtApi.list(body['matches']);
        _photoAttrs = Map<String, dynamic>.from((body['attributes'] as Map?) ?? {});
        _matching = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _matching = false;
        _photoBytes = null;
        _photoMatches = null;
        _photoAttrs = {};
      });

      ftSnack(context, ftErr(e));
    }
  }

  void _clearPhoto() => setState(() {
        _photoBytes = null;
        _photoMatches = null;
        _photoAttrs = {};
      });

  // ── Filters ─────────────────────────────────────────────────────────────────
  Future<void> _openFilters() async {
    final temp = Map<String, String>.from(_filters);
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Container(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
          decoration: const BoxDecoration(
            color: FtC.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: FtC.borderHi, width: 1.2)),
          ),
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: 12),
              Container(
                  width: 42, height: 4,
                  decoration: BoxDecoration(
                      color: FtC.border, borderRadius: BorderRadius.circular(2))),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
                child: Row(children: [
                  const Icon(Icons.filter_alt_rounded, color: FtC.blue, size: 18),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Filter Records',
                          style: TextStyle(color: FtC.textPrimary, fontSize: 15,
                              fontWeight: FontWeight.w800)),
                      Text('فلٹر', style: FtC.tsUrdu),
                    ]),
                  ),
                  TextButton(
                    onPressed: () => setSheet(temp.clear),
                    child: const Text('Clear',
                        style: TextStyle(color: FtC.red, fontWeight: FontWeight.w700)),
                  ),
                ]),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
                  child: Column(
                    children: FtOptions.filters.map((f) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          color: FtC.card,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: temp.containsKey(f.key)
                                  ? FtC.blue.withOpacity(0.5)
                                  : FtC.border),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: temp[f.key],
                            isExpanded: true,
                            hint: Text(f.label,
                                style: const TextStyle(color: FtC.textMuted, fontSize: 13)),
                            dropdownColor: FtC.card,
                            style: const TextStyle(color: FtC.textPrimary, fontSize: 13),
                            icon: const Icon(Icons.expand_more_rounded,
                                color: FtC.blue, size: 18),
                            onChanged: (v) => setSheet(() {
                              if (v == null) {
                                temp.remove(f.key);
                              } else {
                                temp[f.key] = v;
                              }
                            }),
                            items: f.options
                                .map((o) => DropdownMenuItem(value: o, child: Text(o)))
                                .toList(),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                child: SizedBox(
                  width: double.infinity, height: 50,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                        gradient: FtC.blueGrad, borderRadius: BorderRadius.circular(14)),
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14))),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Apply Filters  /  لاگو کریں',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );

    if (applied == true) {
      setState(() {
        _filters
          ..clear()
          ..addAll(temp);
      });
      _load();
    }
  }

  // ── UI ──────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: FtC.bg,
      body: Column(children: [
        FtHeader(
          accent: 'CRIMINAL',
          title: 'RECORDS',
          subtitle: 'ONLINE DATABASE  •  مجرمانہ ریکارڈ',
          actions: [ftIconBtn(Icons.refresh_rounded, _load)],
        ),
        Expanded(
          child: RefreshIndicator(
            color: FtC.blue,
            backgroundColor: FtC.card,
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
              children: [
                _searchRow(),
                const SizedBox(height: 10),
                _photoButton(),
                if (_filters.isNotEmpty && !_photoMode) ...[
                  const SizedBox(height: 10),
                  _activeFilterChips(),
                ],
                const SizedBox(height: 14),
                if (_photoMode) ..._photoSection() else ..._listSection(),
              ],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _searchRow() => Row(children: [
        Expanded(
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
                color: FtC.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: FtC.border)),
            child: Row(children: [
              const Icon(Icons.search_rounded, color: FtC.textMuted, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _load(),
                  style: const TextStyle(color: FtC.textPrimary, fontSize: 13),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    hintText: 'Case no, station, description…',
                    hintStyle: FtC.tsHint,
                  ),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 10),
        GestureDetector(
          onTap: _openFilters,
          child: Container(
            width: 48, height: 48,
            decoration: BoxDecoration(
              color: _filters.isEmpty ? FtC.card : FtC.blue.withOpacity(0.18),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: _filters.isEmpty ? FtC.border : FtC.blue.withOpacity(0.6)),
            ),
            child: Stack(alignment: Alignment.center, children: [
              Icon(Icons.tune_rounded,
                  color: _filters.isEmpty ? FtC.textSecondary : FtC.blue, size: 20),
              if (_filters.isNotEmpty)
                Positioned(
                  top: 6, right: 6,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(color: FtC.blue, shape: BoxShape.circle),
                    child: Text('${_filters.length}',
                        style: const TextStyle(color: Colors.white, fontSize: 8,
                            fontWeight: FontWeight.w900)),
                  ),
                ),
            ]),
          ),
        ),
      ]);

  Widget _photoButton() => GestureDetector(
        onTap: _matching ? null : _pickPhoto,
        child: Container(
          height: 52,
          decoration: BoxDecoration(
            gradient: FtC.blueGrad,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(color: FtC.blue.withOpacity(0.3), blurRadius: 18, offset: const Offset(0, 6))
            ],
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _matching
                ? const SizedBox(
                    width: 18, height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.face_retouching_natural_rounded,
                    color: Colors.white, size: 20),
            const SizedBox(width: 10),
            Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_matching ? 'Analysing photo…' : 'Upload Photo & Match Records',
                      style: const TextStyle(color: Colors.white, fontSize: 13,
                          fontWeight: FontWeight.w800)),
                  Text(_matching ? 'تصویر کا تجزیہ' : 'تصویر اپلوڈ کر کے ریکارڈ ملائیں',
                      style: const TextStyle(color: Colors.white60, fontSize: 10)),
                ]),
          ]),
        ),
      );

  Widget _activeFilterChips() => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: _filters.entries.map((e) {
          final label =
              FtOptions.filters.firstWhere((f) => f.key == e.key).label;
          return GestureDetector(
            onTap: () {
              setState(() => _filters.remove(e.key));
              _load();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                  color: FtC.blue.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: FtC.blue.withOpacity(0.4))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text('$label: ${e.value}',
                    style: const TextStyle(color: FtC.blue, fontSize: 11,
                        fontWeight: FontWeight.w700)),
                const SizedBox(width: 6),
                const Icon(Icons.close_rounded, color: FtC.blue, size: 12),
              ]),
            ),
          );
        }).toList(),
      );

  List<Widget> _listSection() {
    if (_loading) {
      return [
        const Padding(
          padding: EdgeInsets.only(top: 60),
          child: Center(child: CircularProgressIndicator(color: FtC.blue)),
        )
      ];
    }
    if (_error != null) {
      return [
        _stateBox(Icons.cloud_off_rounded, 'Could not load records', _error!,
            action: TextButton(
                onPressed: _load,
                child: const Text('Retry', style: TextStyle(color: FtC.blue))))
      ];
    }
    if (_records.isEmpty) {
      return [
        _stateBox(
          Icons.folder_off_rounded,
          'No online records found',
          _filters.isEmpty && _search.text.isEmpty
              ? 'Reports appear here when "Online" is switched on while submitting.'
              : 'Try removing some filters.',
        )
      ];
    }
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text('$_total record${_total == 1 ? '' : 's'}',
            style: const TextStyle(color: FtC.textMuted, fontSize: 11, letterSpacing: 1)),
      ),
      ..._records.map((r) => RecordCard(record: r)),
    ];
  }

  List<Widget> _photoSection() {
    final matches = _photoMatches;
    return [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: FtC.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: FtC.borderHi)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(_photoBytes!, width: 72, height: 72, fit: BoxFit.cover),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Your photo',
                    style: TextStyle(color: FtC.textPrimary, fontSize: 13,
                        fontWeight: FontWeight.w800)),
                Text('آپ کی تصویر', style: FtC.tsUrdu),
              ]),
            ),
            TextButton.icon(
              onPressed: _clearPhoto,
              icon: const Icon(Icons.close_rounded, color: FtC.red, size: 16),
              label: const Text('Clear', style: TextStyle(color: FtC.red)),
            ),
          ]),
          if (_photoAttrs.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('FEATURES READ FROM PHOTO',
                style: TextStyle(color: FtC.textMuted, fontSize: 9, letterSpacing: 1.5,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            ftAttrChips(_photoAttrs),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      if (_matching)
        const Padding(
          padding: EdgeInsets.only(top: 30),
          child: Center(child: CircularProgressIndicator(color: FtC.blue)),
        )
      else if (matches != null && matches.isEmpty)
        _stateBox(Icons.search_off_rounded, 'No similar records',
            'No saved record is similar enough to this photo.')
      else if (matches != null) ...[
        Text('${matches.length} possible match${matches.length == 1 ? '' : 'es'}',
            style: const TextStyle(color: FtC.amber, fontSize: 11, letterSpacing: 1,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        ...matches.map((r) => RecordCard(record: r)),
        const _MatchDisclaimer(),
      ],
    ];
  }

  Widget _stateBox(IconData icon, String title, String sub, {Widget? action}) =>
      Container(
        margin: const EdgeInsets.only(top: 24),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
            color: FtC.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: FtC.border)),
        child: Column(children: [
          Icon(icon, color: FtC.textMuted, size: 40),
          const SizedBox(height: 12),
          Text(title,
              textAlign: TextAlign.center,
              style: const TextStyle(color: FtC.textPrimary, fontSize: 14,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(sub,
              textAlign: TextAlign.center,
              style: const TextStyle(color: FtC.textSecondary, fontSize: 12, height: 1.5)),
          if (action != null) action,
        ]),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
//  RECORD CARD (list item, also used for match results)
// ─────────────────────────────────────────────────────────────────────────────
class RecordCard extends StatelessWidget {
  final Map<String, dynamic> record;
  const RecordCard({Key? key, required this.record}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final attrs = Map<String, dynamic>.from((record['attributes'] as Map?) ?? {});
    final score = (record['score'] as num?)?.toDouble();
    final byImage = record['matchedBy'] == 'image';
    final summary = [attrs['gender'], attrs['ageGroup'], attrs['ethnicity']]
        .where((v) => v != null && '$v'.isNotEmpty)
        .map((v) => '$v'.split('/').first.trim())
        .join('  •  ');

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => RecordDetailScreen(
                    recordId: '${record['id']}', initial: record)));
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: FtC.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: FtC.border),
        ),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(
              '${record['imageUrl']}',
              width: 88, height: 88, fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                  width: 88, height: 88, color: FtC.surface,
                  child: const Icon(Icons.broken_image_outlined, color: FtC.textMuted)),
              loadingBuilder: (_, child, p) => p == null
                  ? child
                  : Container(width: 88, height: 88, color: FtC.surface,
                      alignment: Alignment.center,
                      child: const SizedBox(width: 18, height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: FtC.blue))),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text('${record['caseNumber']}',
                      style: const TextStyle(color: FtC.textPrimary, fontSize: 13,
                          fontWeight: FontWeight.w800, letterSpacing: 0.5)),
                ),
                if (score != null) _ScoreBadge(score: score),
              ]),
              if (summary.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(summary,
                    style: const TextStyle(color: FtC.textSecondary, fontSize: 11)),
              ],
              if ('${record['station']}'.isNotEmpty) ...[
                const SizedBox(height: 4),
                Row(children: [
                  const Icon(Icons.location_on_rounded, color: FtC.textMuted, size: 11),
                  const SizedBox(width: 3),
                  Expanded(
                    child: Text('${record['station']}',
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: FtC.textMuted, fontSize: 11)),
                  ),
                ]),
              ],
              const SizedBox(height: 4),
              Row(children: [
                Text(ftDate(record['createdAt']),
                    style: const TextStyle(color: FtC.textMuted, fontSize: 10)),
                if (byImage) ...[
                  const SizedBox(width: 8),
                  const Icon(Icons.image_search_rounded, color: FtC.blue, size: 11),
                  const SizedBox(width: 3),
                  const Text('SIMILAR IMAGE',
                      style: TextStyle(color: FtC.blue, fontSize: 9,
                          fontWeight: FontWeight.w800, letterSpacing: 0.5)),
                ],
              ]),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: FtC.textMuted),
        ]),
      ),
    );
  }
}

class _ScoreBadge extends StatelessWidget {
  final double score;
  const _ScoreBadge({required this.score});
  @override
  Widget build(BuildContext context) {
    final strong = score >= 0.8;
    final color = strong ? FtC.red : FtC.amber;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
          color: color.withOpacity(0.15),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withOpacity(0.5))),
      child: Text('${(score * 100).round()}% ${strong ? 'STRONG' : 'POSSIBLE'}',
          style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w900,
              letterSpacing: 0.5)),
    );
  }
}

class _MatchDisclaimer extends StatelessWidget {
  const _MatchDisclaimer();
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          'Matches compare described features only. They are investigative leads, '
          'not positive identification.\n'
          'یہ صرف تفتیشی اشارہ ہے، حتمی شناخت نہیں۔',
          style: FtC.tsUrdu.copyWith(fontSize: 10),
        ),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
//  MATCH PANEL  – shown under a sketch / record when it matches other records
// ─────────────────────────────────────────────────────────────────────────────
class FtMatchPanel extends StatelessWidget {
  final List<Map<String, dynamic>> matches;
  const FtMatchPanel({Key? key, required this.matches}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (matches.isEmpty) return const SizedBox.shrink();
    final top = (matches.first['score'] as num?)?.toDouble() ?? 0;
    final color = top >= 0.8 ? FtC.red : FtC.amber;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withOpacity(0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(0.45)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.warning_amber_rounded, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  'Possible match in previous records (${matches.length})',
                  style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w800)),
              const Text('پچھلے ریکارڈ میں ممکنہ مماثلت', style: FtC.tsUrdu),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        ...matches.map((m) {
          final fields =
              ((m['matchedFields'] as List?) ?? []).map((e) => '$e').toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            RecordCard(record: m),
            if (fields.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12, left: 4),
                child: Text('Matching: ${fields.join(', ')}',
                    style: const TextStyle(color: FtC.textSecondary, fontSize: 10,
                        height: 1.5)),
              ),
          ]);
        }),
        const _MatchDisclaimer(),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  RECORD DETAIL  (+ similar records by features / image likeness)
// ─────────────────────────────────────────────────────────────────────────────
class RecordDetailScreen extends StatefulWidget {
  final String recordId;
  final Map<String, dynamic>? initial;
  const RecordDetailScreen({Key? key, required this.recordId, this.initial})
      : super(key: key);
  @override
  State<RecordDetailScreen> createState() => _RecordDetailScreenState();
}

class _RecordDetailScreenState extends State<RecordDetailScreen> {
  Map<String, dynamic>? _r;
  String? _error;
  List<Map<String, dynamic>>? _similar;
  bool _loadingSimilar = true;

  @override
  void initState() {
    super.initState();
    _r = widget.initial;
    _load();
    _loadSimilar();
  }

  Future<void> _load() async {
    try {
      final body = await FtApi.get('/api/records/${widget.recordId}');
      if (!mounted) return;
      setState(() => _r = Map<String, dynamic>.from(body['record'] as Map));
    } catch (e) {
      if (!mounted) return;
      if (_r == null) setState(() => _error = ftErr(e));
    }
  }

  Future<void> _loadSimilar() async {
    try {
      final body = await FtApi.get('/api/records/${widget.recordId}/similar');
      if (!mounted) return;
      setState(() {
        _similar = FtApi.list(body['matches']);
        _loadingSimilar = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingSimilar = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    return Scaffold(
      backgroundColor: FtC.bg,
      body: Column(children: [
        const FtHeader(
            accent: 'RECORD',
            title: 'DETAILS',
            subtitle: 'PREVIOUS CASE FILE  •  ریکارڈ کی تفصیل'),
        Expanded(
          child: r == null
              ? Center(
                  child: _error != null
                      ? Text(_error!, style: const TextStyle(color: FtC.red))
                      : const CircularProgressIndicator(color: FtC.blue))
              : SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: FtC.borderHi, width: 1.5),
                        boxShadow: [
                          BoxShadow(color: FtC.blue.withOpacity(0.2),
                              blurRadius: 40, spreadRadius: -8)
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Image.network('${r['imageUrl']}', fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => Container(
                                height: 200, color: FtC.card,
                                child: const Icon(Icons.broken_image_outlined,
                                    color: FtC.textMuted, size: 48))),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (r['score'] != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _ScoreBadge(score: (r['score'] as num).toDouble()),
                      ),
                    _info('Case number', 'کیس نمبر', '${r['caseNumber']}', mono: true),
                    _info('Police station / location', 'تھانہ / مقام', '${r['station']}'),
                    _info('FIR / case no.', 'ایف آئی آر نمبر', '${r['externalCase']}'),
                    _info('Filed on', 'تاریخ', ftDate(r['createdAt'])),
                    const SizedBox(height: 8),
                    _title('Suspect Profile', 'ملزم کا پروفائل'),
                    ftAttrChips(Map<String, dynamic>.from((r['attributes'] as Map?) ?? {})),
                    _text('Witness Statement', 'گواہ کا بیان', '${r['description']}'),
                    _text('Additional Clues', 'اضافی اشارے', '${r['additionalPrompt']}'),
                    _text("Reporter's Notes", 'رپورٹر کے نوٹس', '${r['notes']}'),
                    _similarSection(),
                  ]),
                ),
        ),
      ]),
    );
  }

  Widget _similarSection() {
    if (_loadingSimilar) {
      return const Padding(
        padding: EdgeInsets.only(top: 24),
        child: Center(
            child: SizedBox(width: 20, height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: FtC.blue))),
      );
    }
    final list = _similar ?? [];
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title('Similar Records', 'ملتے جلتے ریکارڈ'),
      FtMatchPanel(matches: list),
    ]);
  }

  Widget _title(String en, String ur) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Row(children: [
          Text(en.toUpperCase(),
              style: const TextStyle(color: FtC.blue, fontSize: 11,
                  fontWeight: FontWeight.w800, letterSpacing: 1.5)),
          const SizedBox(width: 8),
          Text(ur, style: FtC.tsUrdu),
        ]),
      );

  Widget _text(String en, String ur, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title(en, ur),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: FtC.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: FtC.border)),
        child: Text(value,
            style: const TextStyle(color: FtC.textPrimary, fontSize: 13, height: 1.6)),
      ),
    ]);
  }

  Widget _info(String en, String ur, String value, {bool mono = false}) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
          color: FtC.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: FtC.border)),
      child: Row(children: [
        Expanded(
          flex: 4,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(en, style: const TextStyle(color: FtC.textSecondary, fontSize: 11,
                fontWeight: FontWeight.w600)),
            Text(ur, style: const TextStyle(color: FtC.textMuted, fontSize: 9)),
          ]),
        ),
        Expanded(
          flex: 5,
          child: Text(value,
              textAlign: TextAlign.right,
              style: TextStyle(color: FtC.textPrimary, fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFamily: mono ? 'monospace' : null)),
        ),
      ]),
    );
  }
}