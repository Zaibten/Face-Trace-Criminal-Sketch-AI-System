// ═══════════════════════════════════════════════════════════════════════════════
//  saved_sketches_screen.dart
//  Shows only the logged-in user's sketches (server filters by login token).
// ═══════════════════════════════════════════════════════════════════════════════
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../constants/ft_core.dart';
import '../RecordSketches/records_screen.dart';

class SavedSketchesScreen extends StatefulWidget {
  static const String routeName = '/saved-sketches';
  const SavedSketchesScreen({Key? key, required bool embedded}) : super(key: key);
  @override
  State<SavedSketchesScreen> createState() => _SavedSketchesScreenState();
}

class _SavedSketchesScreenState extends State<SavedSketchesScreen> {
  List<Map<String, dynamic>> _sketches = [];
  bool _loading = true;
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
      final body = await FtApi.get('/api/saved-sketches');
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
      _load(silent: true); // refresh MATCH badge after a re-check
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: FtC.bg,
      body: Column(children: [
        FtHeader(
          accent: 'MY',
          title: 'SKETCHES',
          subtitle: 'AUTO-SAVED COMPOSITES  •  محفوظ شدہ خاکے',
          actions: [ftIconBtn(Icons.refresh_rounded, _load)],
        ),
        Expanded(child: _body()),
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
                onPressed: _load,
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
                style: TextStyle(color: FtC.textPrimary, fontSize: 14,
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

    return RefreshIndicator(
      color: FtC.blue,
      backgroundColor: FtC.card,
      onRefresh: _load,
      child: GridView.builder(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.82,
        ),
        itemCount: _sketches.length,
        itemBuilder: (_, i) => _tile(_sketches[i]),
      ),
    );
  }

  Widget _tile(Map<String, dynamic> s) {
    final attrs = Map<String, dynamic>.from((s['attributes'] as Map?) ?? {});
    final hasMatch = ((s['topMatchScore'] as num?) ?? 0) > 0;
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
            border: Border.all(color: hasMatch ? FtC.amber.withOpacity(0.5) : FtC.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Stack(children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
                  child: Image.network('${s['imageUrl']}', fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                          color: FtC.surface,
                          child: const Icon(Icons.broken_image_outlined,
                              color: FtC.textMuted, size: 36)),
                      loadingBuilder: (_, child, p) => p == null
                          ? child
                          : Container(color: FtC.surface, alignment: Alignment.center,
                              child: const SizedBox(width: 20, height: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: FtC.blue)))),
                ),
              ),
              if (hasMatch)
                Positioned(
                  top: 8, left: 8,
                  child: ftBadge(Icons.warning_amber_rounded, 'MATCH FOUND', FtC.amber),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(summary.isEmpty ? 'Composite sketch' : summary,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: FtC.textPrimary, fontSize: 12,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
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
//  DETAIL SHEET  – image, attributes, match check, delete
// ─────────────────────────────────────────────────────────────────────────────
class _SketchSheet extends StatefulWidget {
  final Map<String, dynamic> sketch;
  const _SketchSheet({required this.sketch});
  @override
  State<_SketchSheet> createState() => _SketchSheetState();
}

class _SketchSheetState extends State<_SketchSheet> {
  List<Map<String, dynamic>>? _matches;
  bool _checking = false, _deleting = false;

  @override
  void initState() {
    super.initState();
    // If the list already flagged a match, show the matching records right away.
    if (((widget.sketch['topMatchScore'] as num?) ?? 0) > 0) _check();
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    try {
      final body =
          await FtApi.get('/api/saved-sketches/${widget.sketch['id']}/matches');
      if (!mounted) return;
      setState(() {
        _matches = FtApi.list(body['matches']);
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
        content: const Text(
            'This removes the sketch from your saved list.\n\nکیا آپ یہ خاکہ حذف کرنا چاہتے ہیں؟',
            style: TextStyle(color: FtC.textSecondary, fontSize: 13, height: 1.6)),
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
      await FtApi.delete('/api/saved-sketches/${widget.sketch['id']}');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ftSnack(context, ftErr(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.sketch;
    final attrs = Map<String, dynamic>.from((s['attributes'] as Map?) ?? {});
    final desc = '${s['description']}'.trim();
    final extra = '${s['additionalPrompt']}'.trim();

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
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
                  width: 42, height: 4,
                  decoration: BoxDecoration(
                      color: FtC.border, borderRadius: BorderRadius.circular(2))),
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.network('${s['imageUrl']}', fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => Container(
                      height: 180, color: FtC.card,
                      child: const Icon(Icons.broken_image_outlined,
                          color: FtC.textMuted, size: 44))),
            ),
            const SizedBox(height: 8),
            Text('Saved ${ftDate(s['createdAt'])}',
                style: const TextStyle(color: FtC.textMuted, fontSize: 11)),
            const SizedBox(height: 12),
            ftAttrChips(attrs),
            if (desc.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(desc,
                  style: const TextStyle(color: FtC.textSecondary, fontSize: 12, height: 1.6)),
            ],
            if (extra.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(extra,
                  style: const TextStyle(color: FtC.textSecondary, fontSize: 12, height: 1.6)),
            ],
            const SizedBox(height: 16),
            if (_matches == null)
              _btn(
                icon: Icons.manage_search_rounded,
                label: 'Check Against Records',
                urdu: 'ریکارڈ سے ملائیں',
                grad: FtC.blueGrad,
                busy: _checking,
                onTap: _check,
              )
            else if (_matches!.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    color: FtC.green.withOpacity(0.06),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: FtC.green.withOpacity(0.3))),
                child: const Text('No similar record found.  /  کوئی مماثل ریکارڈ نہیں ملا',
                    style: TextStyle(color: FtC.green, fontSize: 12,
                        fontWeight: FontWeight.w600)),
              )
            else
              FtMatchPanel(matches: _matches!),
            const SizedBox(height: 10),
            _btn(
              icon: Icons.delete_outline_rounded,
              label: 'Delete Sketch',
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
          width: double.infinity, height: 50,
          decoration: BoxDecoration(
              gradient: busy ? null : grad,
              color: busy ? FtC.card : null,
              borderRadius: BorderRadius.circular(14)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            busy
                ? const SizedBox(width: 18, height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: FtC.blue))
                : Icon(icon, color: Colors.white, size: 18),
            const SizedBox(width: 10),
            Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: const TextStyle(color: Colors.white, fontSize: 13,
                          fontWeight: FontWeight.w800)),
                  Text(urdu, style: const TextStyle(color: Colors.white60, fontSize: 9)),
                ]),
          ]),
        ),
      );
}