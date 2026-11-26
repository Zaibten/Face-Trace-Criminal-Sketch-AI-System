// ═══════════════════════════════════════════════════════════════════════════════
//  saved_sketches_screen.dart
//  MY saved sketches (only the logged-in user's) + automatic match against
//  ONLINE criminal records. Identical sketches are grouped into one tile.
//  When a match is the user's own report it says "Already reported by you".
//
//    GET    /api/saved-sketches                      list (grouped, + matchCount, topMatch)
//    GET    /api/saved-sketches/:id/matches[?deep=true]   full matches
//    DELETE /api/saved-sketches/:id                  deletes the whole group
//
//  NOTE: FtApi adds the server address itself → always use RELATIVE paths.
// ═══════════════════════════════════════════════════════════════════════════════
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../constants/ft_core.dart';

class SavedSketchesScreen extends StatefulWidget {
  static const String routeName = '/saved-sketches';
  final bool embedded; // true when shown as a bottom-nav tab (no back button)
  const SavedSketchesScreen({Key? key, required this.embedded}) : super(key: key);
  @override
  State<SavedSketchesScreen> createState() => _SavedSketchesScreenState();
}

class _SavedSketchesScreenState extends State<SavedSketchesScreen> {
  List<Map<String, dynamic>> _sketches = [];
  bool _loading = true;
  bool _onlyMatched = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final body = await FtApi.get('/api/saved-sketches'); // ← relative path
      if (!mounted) return;
      setState(() {
        _sketches = FtApi.list(body['sketches']);
        _loading = false;
      });
    } catch (e) {
      if (!mounted || silent) return;
      setState(() {
        _error = ftErr(e);
        _loading = false;
      });
    }
  }

  Future<void> _openDetail(Map<String, dynamic> s) async {
    final deleted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SketchSheet(sketch: s),
    );
    if (deleted == true) {
      setState(() => _sketches.removeWhere((x) => x['id'] == s['id']));
    } else {
      _load(silent: true); // refresh MATCH badges after a re-check
    }
  }

  List<Map<String, dynamic>> get _visible => _onlyMatched
      ? _sketches.where((s) => ((s['matchCount'] as num?) ?? 0) > 0).toList()
      : _sketches;

  int get _matchedTotal =>
      _sketches.where((s) => ((s['matchCount'] as num?) ?? 0) > 0).length;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: FtC.bg,
      body: Column(children: [
        FtHeader(
          accent: 'MY',
          title: 'SKETCHES',
          subtitle: FtSession.name.isEmpty
              ? 'AUTO-SAVED COMPOSITES  •  محفوظ شدہ خاکے'
              : '@${FtSession.name}  •  محفوظ شدہ خاکے',
          showBack: !widget.embedded,
          actions: [ftIconBtn(Icons.refresh_rounded, () => _load())],
        ),
        if (!_loading && _error == null && _sketches.isNotEmpty) _filterBar(),
        Expanded(child: _body()),
      ]),
    );
  }

  Widget _filterBar() {
    Widget chip(String label, bool selected, VoidCallback onTap, {Color? color}) {
      final c = color ?? FtC.blue;
      return GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? c.withOpacity(0.15) : FtC.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: selected ? c : FtC.border),
          ),
          child: Text(label,
              style: TextStyle(
                  color: selected ? c : FtC.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700)),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(children: [
        chip('All (${_sketches.length})', !_onlyMatched,
            () => setState(() => _onlyMatched = false)),
        const SizedBox(width: 8),
        chip('Matches ($_matchedTotal)', _onlyMatched,
            () => setState(() => _onlyMatched = true),
            color: FtC.amber),
      ]),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: FtC.blue));
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off_rounded, color: FtC.textMuted, size: 40),
            const SizedBox(height: 10),
            Text(_error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: FtC.textSecondary, fontSize: 12)),
            TextButton(
                onPressed: () => _load(),
                child: const Text('Retry', style: TextStyle(color: FtC.blue))),
          ]),
        ),
      );
    }
    if (_sketches.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.history_rounded, color: FtC.textMuted, size: 44),
            SizedBox(height: 12),
            Text('No sketches yet',
                style: TextStyle(
                    color: FtC.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700)),
            SizedBox(height: 4),
            Text('Generated sketches are saved here automatically.',
                textAlign: TextAlign.center,
                style: TextStyle(color: FtC.textSecondary, fontSize: 12)),
            Text('بنائے گئے خاکے خود بخود یہاں محفوظ ہوتے ہیں', style: FtC.tsUrdu),
          ]),
        ),
      );
    }

    final items = _visible;
    if (items.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.verified_user_outlined, color: FtC.green, size: 42),
            SizedBox(height: 12),
            Text('No sketch matches any record',
                style: TextStyle(
                    color: FtC.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700)),
            SizedBox(height: 4),
            Text('کسی خاکے کا کوئی ریکارڈ سے میل نہیں', style: FtC.tsUrdu),
          ]),
        ),
      );
    }

    return RefreshIndicator(
      color: FtC.blue,
      backgroundColor: FtC.card,
      onRefresh: () => _load(),
      child: GridView.builder(
        physics:
            const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.78,
        ),
        itemCount: items.length,
        itemBuilder: (_, i) => _tile(items[i]),
      ),
    );
  }

  Widget _tile(Map<String, dynamic> s) {
    final attrs = Map<String, dynamic>.from((s['attributes'] as Map?) ?? {});
    final score = ((s['topMatchScore'] as num?) ?? 0).toDouble();
    final count = ((s['count'] as num?) ?? 1).toInt();
    final hasMatch = score > 0;
    final top = s['topMatch'] is Map
        ? Map<String, dynamic>.from(s['topMatch'] as Map)
        : <String, dynamic>{};
    final crimeScene = '${top['crimeScene'] ?? ''}'.trim();
    final mine = top['mine'] == true;
    final summary = [attrs['gender'], attrs['ageGroup']]
        .where((v) => v != null && '$v'.isNotEmpty)
        .map((v) => '$v'.split('/').first.trim())
        .join(' • ');

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        _openDetail(s);
      },
      child: Container(
        decoration: BoxDecoration(
            color: FtC.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: hasMatch ? FtC.amber.withOpacity(0.6) : FtC.border,
                width: hasMatch ? 1.4 : 1)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Stack(children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(15)),
                  child: Image.network('${s['imageUrl']}',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                          color: FtC.surface,
                          child: const Icon(Icons.broken_image_outlined,
                              color: FtC.textMuted, size: 36)),
                      loadingBuilder: (_, child, p) => p == null
                          ? child
                          : Container(
                              color: FtC.surface,
                              alignment: Alignment.center,
                              child: const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: FtC.blue)))),
                ),
              ),
              if (hasMatch)
                Positioned(
                  top: 8,
                  left: 8,
                  child: ftBadge(Icons.warning_amber_rounded,
                      'MATCH ${(score * 100).round()}%', FtC.amber),
                ),
              if (count > 1)
                Positioned(
                  top: 8,
                  right: 8,
                  child: ftBadge(Icons.layers_rounded, '×$count SAME', FtC.blue),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(summary.isEmpty ? 'Composite sketch' : summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: FtC.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              if (hasMatch && mine)
                Row(children: const [
                  Icon(Icons.verified_user_rounded, size: 11, color: FtC.cyan),
                  SizedBox(width: 3),
                  Expanded(
                    child: Text('Already reported by you',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: FtC.cyan, fontSize: 10)),
                  ),
                ])
              else if (hasMatch && crimeScene.isNotEmpty)
                Row(children: [
                  const Icon(Icons.place_outlined, size: 11, color: FtC.amber),
                  const SizedBox(width: 3),
                  Expanded(
                    child: Text(crimeScene,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: FtC.amber, fontSize: 10)),
                  ),
                ])
              else
                Text(ftDate(s['createdAt']),
                    style: const TextStyle(color: FtC.textMuted, fontSize: 10)),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  DETAIL SHEET  – image(s), attributes, matched criminal records, delete
// ─────────────────────────────────────────────────────────────────────────────
class _SketchSheet extends StatefulWidget {
  final Map<String, dynamic> sketch;
  const _SketchSheet({required this.sketch});
  @override
  State<_SketchSheet> createState() => _SketchSheetState();
}

class _SketchSheetState extends State<_SketchSheet> {
  List<Map<String, dynamic>>? _matches;
  bool _checking = false, _deleting = false, _deep = false;
  String? _expandedId;

  List<String> get _imgs {
    final l = ((widget.sketch['images'] as List?) ?? [])
        .map((e) => '$e')
        .where((e) => e.isNotEmpty)
        .toList();
    final main = '${widget.sketch['imageUrl'] ?? ''}';
    if (l.isEmpty && main.isNotEmpty) l.add(main);
    return l;
  }

  int get _count {
    final c = ((widget.sketch['count'] as num?) ?? 1).toInt();
    return c > _imgs.length ? c : _imgs.length;
  }

  @override
  void initState() {
    super.initState();
    // The list already knows if there is a match → load the records right away.
    if (((widget.sketch['matchCount'] as num?) ?? 0) > 0 ||
        ((widget.sketch['topMatchScore'] as num?) ?? 0) > 0) {
      _check();
    }
  }

  Future<void> _check({bool deep = false}) async {
    setState(() {
      _checking = true;
      _deep = deep;
    });
    try {
      final path = '/api/saved-sketches/${widget.sketch['id']}/matches'
          '${deep ? '?deep=true' : ''}'; // ← relative path
      final body = await FtApi.get(path);
      if (!mounted) return;
      final list = FtApi.list(body['matches']);
      setState(() {
        _matches = list;
        _expandedId = list.isNotEmpty ? '${list.first['id']}' : null;
        _checking = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _checking = false);
      ftSnack(context, ftErr(e));
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: FtC.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete sketch?',
            style: TextStyle(color: FtC.textPrimary, fontSize: 16)),
        content: Text(
            _count > 1
                ? 'This removes the sketch and its $_count grouped copies from your saved list.\n\nکیا آپ یہ خاکہ حذف کرنا چاہتے ہیں؟'
                : 'This removes the sketch from your saved list.\n\nکیا آپ یہ خاکہ حذف کرنا چاہتے ہیں؟',
            style: const TextStyle(
                color: FtC.textSecondary, fontSize: 13, height: 1.6)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel', style: TextStyle(color: FtC.textMuted))),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete',
                  style: TextStyle(color: FtC.red, fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _deleting = true);
    try {
      await FtApi.delete('/api/saved-sketches/${widget.sketch['id']}'); // ← relative
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ftSnack(context, ftErr(e));
    }
  }

  // All identical sketches: swipe left/right, ×N badge, tap to zoom.
  Widget _images() => FtSketchStrip(
        images: _imgs,
        count: _count,
        height: 190,
        onTap: (i) =>
            ftOpenImages(context, _imgs, start: i, caption: 'Saved sketch'),
      );

  @override
  Widget build(BuildContext context) {
    final s = widget.sketch;
    final attrs = Map<String, dynamic>.from((s['attributes'] as Map?) ?? {});
    final desc = '${s['description'] ?? ''}'.trim();
    final extra = '${s['additionalPrompt'] ?? ''}'.trim();

    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
      decoration: const BoxDecoration(
        color: FtC.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: FtC.borderHi, width: 1.2)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(
              child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                      color: FtC.border, borderRadius: BorderRadius.circular(2))),
            ),
            const SizedBox(height: 14),
            _images(),
            const SizedBox(height: 8),
            Row(children: [
              Text('Saved ${ftDate(s['createdAt'])}',
                  style: const TextStyle(color: FtC.textMuted, fontSize: 11)),
              if (_count > 1) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: ftBadge(Icons.layers_rounded,
                      '$_count identical sketches grouped', FtC.blue),
                ),
              ],
            ]),
            if (_imgs.length > 1)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('◀ swipe to see all ▶  /  سب دیکھنے کے لیے سوائپ کریں',
                    style: TextStyle(color: FtC.textMuted, fontSize: 9)),
              ),
            const SizedBox(height: 12),
            ftAttrChips(attrs),
            if (desc.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(desc,
                  style: const TextStyle(
                      color: FtC.textSecondary, fontSize: 12, height: 1.6)),
            ],
            if (extra.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(extra,
                  style: const TextStyle(
                      color: FtC.textSecondary, fontSize: 12, height: 1.6)),
            ],
            const SizedBox(height: 16),
            _matchSection(),
            const SizedBox(height: 10),
            _btn(
              icon: Icons.delete_outline_rounded,
              label: _count > 1 ? 'Delete Sketch + $_count copies' : 'Delete Sketch',
              urdu: 'حذف کریں',
              grad: FtC.redGrad,
              busy: _deleting,
              onTap: _delete,
            ),
          ]),
        ),
      ),
    );
  }

  // ── Match area: check button / no match / list of matched criminals ──────
  Widget _matchSection() {
    if (_matches == null) {
      return _btn(
        icon: Icons.manage_search_rounded,
        label: 'Check Against Records',
        urdu: 'ریکارڈ سے ملائیں',
        grad: FtC.blueGrad,
        busy: _checking,
        onTap: () => _check(),
      );
    }

    if (_matches!.isEmpty) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: FtC.green.withOpacity(0.06),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: FtC.green.withOpacity(0.3))),
          child: const Text(
              'No similar record found.  /  کوئی مماثل ریکارڈ نہیں ملا',
              style: TextStyle(
                  color: FtC.green, fontSize: 12, fontWeight: FontWeight.w600)),
        ),
        if (!_deep) ...[
          const SizedBox(height: 10),
          _btn(
            icon: Icons.auto_awesome_rounded,
            label: 'Deep Check (AI reads sketch)',
            urdu: 'گہری جانچ',
            grad: FtC.blueGrad,
            busy: _checking,
            onTap: () => _check(deep: true),
          ),
        ],
      ]);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: FtC.amber.withOpacity(0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: FtC.amber.withOpacity(0.4))),
        child: Row(children: [
          const Icon(Icons.warning_amber_rounded, color: FtC.amber, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${_matches!.length} possible match${_matches!.length == 1 ? '' : 'es'} found in criminal records\n'
              'ریکارڈ میں ${_matches!.length} ممکنہ مماثلت ملی',
              style: const TextStyle(
                  color: FtC.amber,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  height: 1.5),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      for (final m in _matches!)
        _MatchCard(
          m: m,
          expanded: _expandedId == '${m['id']}',
          onToggle: () => setState(() =>
              _expandedId = _expandedId == '${m['id']}' ? null : '${m['id']}'),
        ),
      if (!_deep) ...[
        const SizedBox(height: 4),
        _btn(
          icon: Icons.auto_awesome_rounded,
          label: 'Deep Check (AI reads sketch)',
          urdu: 'گہری جانچ',
          grad: FtC.blueGrad,
          busy: _checking,
          onTap: () => _check(deep: true),
        ),
      ],
    ]);
  }

  Widget _btn({
    required IconData icon,
    required String label,
    required String urdu,
    required LinearGradient grad,
    required bool busy,
    required VoidCallback onTap,
  }) =>
      GestureDetector(
        onTap: busy ? null : onTap,
        child: Container(
          width: double.infinity,
          height: 50,
          decoration: BoxDecoration(
              gradient: busy ? null : grad,
              color: busy ? FtC.card : null,
              borderRadius: BorderRadius.circular(14)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: FtC.blue))
                : Icon(icon, color: Colors.white, size: 18),
            const SizedBox(width: 10),
            Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w800)),
                  Text(urdu,
                      style: const TextStyle(color: Colors.white60, fontSize: 9)),
                ]),
          ]),
        ),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
//  ONE MATCHED CRIMINAL RECORD  – photo, score, crime scene, details, compare
// ─────────────────────────────────────────────────────────────────────────────
class _MatchCard extends StatelessWidget {
  final Map<String, dynamic> m;
  final bool expanded;
  final VoidCallback onToggle;
  const _MatchCard(
      {required this.m, required this.expanded, required this.onToggle});

  String _s(String key) => '${m[key] ?? ''}'.trim();

  @override
  Widget build(BuildContext context) {
    final pct = (((m['score'] as num?) ?? 0).toDouble() * 100).round();
    final scoreColor = pct >= 80 ? FtC.red : (pct >= 70 ? FtC.amber : FtC.blue);
    final crimeScene = _s('crimeScene');
    final crimeType = _s('crimeType');
    final by = _s('submittedBy');
    final mine = m['mine'] == true;
    final cmp = FtApi.list(m['comparison']);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
          color: FtC.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scoreColor.withOpacity(0.45))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // ── header (tap to expand / collapse)
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              GestureDetector(
                onTap: () => ftOpenImages(context, [_s('imageUrl')],
                    caption: _s('caseNumber')),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(_s('imageUrl'),
                      width: 64,
                      height: 64,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                          width: 64,
                          height: 64,
                          color: FtC.surface,
                          child: const Icon(Icons.person_outline,
                              color: FtC.textMuted))),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_s('caseNumber'),
                          style: const TextStyle(
                              color: FtC.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      if (crimeType.isNotEmpty || crimeScene.isNotEmpty)
                        Text(
                            [crimeType, crimeScene]
                                .where((e) => e.isNotEmpty)
                                .join(' • '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: FtC.textSecondary, fontSize: 11)),
                      if (mine)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: ftBadge(Icons.verified_user_rounded,
                              'ALREADY REPORTED BY YOU', FtC.cyan),
                        ),
                    ]),
              ),
              const SizedBox(width: 8),
              Column(children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                      color: scoreColor.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(10)),
                  child: Text('$pct%',
                      style: TextStyle(
                          color: scoreColor,
                          fontSize: 13,
                          fontWeight: FontWeight.w900)),
                ),
                const SizedBox(height: 4),
                Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: FtC.textMuted,
                    size: 20),
              ]),
            ]),
          ),
        ),

        // ── expanded: crime scene, case details, comparison
        if (expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Divider(color: FtC.border, height: 14),

              _sectionTitle('CRIME SCENE', 'جائے وقوعہ', Icons.place_outlined),
              _kv('Location', crimeScene),
              _kv('Crime type', crimeType),
              _kv('Date', m['crimeDate'] == null ? '' : ftDate(m['crimeDate'])),
              if (_s('crimeDetails').isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(_s('crimeDetails'),
                    style: const TextStyle(
                        color: FtC.textSecondary, fontSize: 12, height: 1.6)),
              ],

              const SizedBox(height: 12),
              _sectionTitle('CASE DETAILS', 'کیس کی تفصیل', Icons.gavel_rounded),
              _kv('Case No.', _s('caseNumber')),
              _kv('Reported by', by.isEmpty ? '' : (mine ? '@$by (you)' : '@$by')),
              _kv('Police station', _s('station')),
              _kv('External case', _s('externalCase')),
              _kv('Reported', m['createdAt'] == null ? '' : ftDate(m['createdAt'])),
              if (_s('description').isNotEmpty) _kv('Description', _s('description')),
              if (_s('notes').isNotEmpty) _kv('Notes', _s('notes')),

              if (cmp.isNotEmpty) ...[
                const SizedBox(height: 12),
                _sectionTitle(
                    'SKETCH vs RECORD', 'خاکہ بمقابلہ ریکارڈ', Icons.compare_arrows_rounded),
                const SizedBox(height: 4),
                for (final r in cmp) _cmpRow(r),
              ],
            ]),
          ),
      ]),
    );
  }

  Widget _sectionTitle(String en, String ur, IconData icon) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          Icon(icon, size: 14, color: FtC.blue),
          const SizedBox(width: 6),
          Text(en,
              style: const TextStyle(
                  color: FtC.blue,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8)),
          const SizedBox(width: 8),
          Text(ur, style: const TextStyle(color: FtC.textMuted, fontSize: 10)),
        ]),
      );

  Widget _kv(String k, String v) {
    if (v.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
            width: 96,
            child: Text(k,
                style: const TextStyle(color: FtC.textMuted, fontSize: 11))),
        Expanded(
            child: Text(v,
                style: const TextStyle(
                    color: FtC.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    height: 1.4))),
      ]),
    );
  }

  Widget _cmpRow(Map<String, dynamic> r) {
    final ok = r['match'] == true;
    final c = ok ? FtC.green : FtC.textMuted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(children: [
        Icon(ok ? Icons.check_circle_rounded : Icons.cancel_outlined,
            size: 14, color: c),
        const SizedBox(width: 6),
        SizedBox(
            width: 92,
            child: Text('${r['label']}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: FtC.textMuted, fontSize: 11))),
        Expanded(
          child: Text(
              ok
                  ? '${r['record']}'.split('/').first.trim()
                  : '${r['sketch']}'.split('/').first.trim() +
                      '  ≠  ' +
                      '${r['record']}'.split('/').first.trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: ok ? FtC.textPrimary : FtC.textSecondary,
                  fontSize: 11,
                  fontWeight: ok ? FontWeight.w700 : FontWeight.w500)),
        ),
      ]),
    );
  }
}