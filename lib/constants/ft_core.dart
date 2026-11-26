// ═══════════════════════════════════════════════════════════════════════════════
//  ft_core.dart – shared by home_screen.dart, records_screen.dart and
//  saved_sketches_screen.dart  (design constants, session, API client,
//  filter options and small shared widgets)
// ═══════════════════════════════════════════════════════════════════════════════
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class FtServer {
  /// ← the ONLY place to change host/port (home_screen's _Server uses it too)
  static const baseUrl = 'http://192.168.0.109:7000';
  static Uri uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$baseUrl$path').replace(queryParameters: query);
}

// ── Logged-in user (keeps the two accounts apart) ────────────────────────────
//  The login token is read from SharedPreferences key 'x-auth-token'
//  (the usual place). If your login keeps it somewhere else, call once after
//  login:   FtSession.use(user.token);      and on logout:  FtSession.clear();
class FtSession {
  static String? _override;
  static String name = '';

  static void use(String token) {
    _override = token;
    name = '';
  }

  static void clear() {
    _override = null;
    name = '';
  }

  static Future<String> token() async {
    if (_override != null && _override!.isNotEmpty) return _override!;
    final p = await SharedPreferences.getInstance();
    return p.getString('x-auth-token') ?? '';
  }

  static Future<Map<String, String>> headers({bool json = false}) async => {
        if (json) 'Content-Type': 'application/json',
        'x-auth-token': await token(),
      };

  /// Fetches the username of the logged-in account from the server.
  static Future<String> loadName() async {
    try {
      final b = await FtApi.get('/api/me');
      name = '${(b['user'] as Map)['name'] ?? ''}';
    } catch (_) {}
    return name;
  }
}

class FtC {
  static const bg = Color(0xFF080C12);
  static const surface = Color(0xFF0F1923);
  static const card = Color(0xFF131F2E);
  static const border = Color(0xFF1E3050);
  static const borderHi = Color(0xFF2D4E7A);
  static const blue = Color(0xFF4D9FFF);
  static const cyan = Color(0xFF00D4FF);
  static const green = Color(0xFF00E676);
  static const red = Color(0xFFFF5252);
  static const amber = Color(0xFFFFD740);
  static const textPrimary = Color(0xFFECF0F5);
  static const textSecondary = Color(0xFF8BAAC8);
  static const textMuted = Color(0xFF4A6580);
  static const textUrdu = Color(0xFF6B8FAF);

  static const headerGrad = LinearGradient(
    colors: [Color(0xFF0A1628), Color(0xFF0D2040), Color(0xFF0A1628)],
    begin: Alignment.topLeft, end: Alignment.bottomRight,
  );
  static const blueGrad =
      LinearGradient(colors: [Color(0xFF0D47A1), Color(0xFF1565C0)]);
  static const redGrad =
      LinearGradient(colors: [Color(0xFFB71C1C), Color(0xFFD32F2F)]);

  static const tsUrdu = TextStyle(color: textUrdu, fontSize: 11, height: 1.4);
  static const tsHint = TextStyle(color: textMuted, fontSize: 13);
}

// ── Filter definitions (key = server attribute key) ──────────────────────────
class FtFilter {
  final String key, label;
  final List<String> options;
  const FtFilter(this.key, this.label, this.options);
}

class FtOptions {
  static const filters = <FtFilter>[
    FtFilter('gender', 'Gender', ['Male', 'Female']),
    FtFilter('ageGroup', 'Age Group', [
      'Child (5-12)', 'Teen (13-19)', 'Young Adult (20-30)',
      'Adult (31-45)', 'Middle Age (46-60)', 'Senior (61+)'
    ]),
    FtFilter('ethnicity', 'Ethnicity', [
      'South Asian', 'East Asian', 'African', 'Caucasian',
      'Middle Eastern', 'Hispanic', 'Mixed'
    ]),
    FtFilter('complexion', 'Complexion', [
      'Very Fair', 'Fair', 'Wheat', 'Medium', 'Olive', 'Dark', 'Very Dark'
    ]),
    FtFilter('build', 'Build',
        ['Slim', 'Average', 'Athletic', 'Heavy', 'Muscular', 'Obese']),
    FtFilter('hairColor', 'Hair Color', [
      'Black', 'Dark Brown', 'Light Brown', 'Blonde', 'Red', 'Grey', 'White', 'Bald'
    ]),
    FtFilter('hairStyle', 'Hair Style', [
      'Bald', 'Very Short', 'Short', 'Medium', 'Long', 'Curly', 'Wavy',
      'Straight', 'Shaved sides'
    ]),
    FtFilter('faceShape', 'Face Shape',
        ['Oval', 'Round', 'Square', 'Heart', 'Diamond', 'Oblong', 'Triangular']),
    FtFilter('facialHair', 'Facial Hair', [
      'None', 'Clean shaven', 'Light stubble', 'Heavy stubble', 'Moustache only',
      'Goatee', 'Chin strap', 'Short beard', 'Long beard', 'Full beard'
    ]),
    FtFilter('glasses', 'Glasses', [
      'None', 'Thin frame', 'Thick frame', 'Sunglasses', 'Half-rim', 'Rimless'
    ]),
    FtFilter('headCovering', 'Head Covering',
        ['None', 'Cap', 'Hat', 'Turban', 'Hijab', 'Hood', 'Beanie']),
    FtFilter('scarsMarks', 'Scars / Marks', [
      'None', 'Scar on left cheek', 'Scar on right cheek', 'Scar on forehead',
      'Scar on chin', 'Birthmark', 'Tattoo on face', 'Mole', 'Acne marks', 'Burns'
    ]),
  ];

  /// server key → display label (used for attribute chips)
  static const labels = <String, String>{
    'gender': 'Gender', 'ageGroup': 'Age', 'ethnicity': 'Ethnicity',
    'complexion': 'Complexion', 'build': 'Build', 'hairColor': 'Hair color',
    'hairStyle': 'Hair style', 'expression': 'Expression', 'glasses': 'Glasses',
    'headCovering': 'Head covering', 'faceShape': 'Face shape', 'eyes': 'Eyes',
    'eyeColor': 'Eye color', 'nose': 'Nose', 'ears': 'Ears', 'lips': 'Lips',
    'eyebrows': 'Eyebrows', 'jaw': 'Jaw', 'forehead': 'Forehead',
    'cheekbones': 'Cheekbones', 'facialHair': 'Facial hair',
    'scarsMarks': 'Scars/Marks', 'skinTexture': 'Skin',
  };
}

// ── API client (sends the login token with every call) ───────────────────────
//  NOTE: always pass RELATIVE paths such as '/api/saved-sketches'.
class FtApi {
  static Map<String, dynamic> _decode(http.Response res) {
    Map<String, dynamic> body;
    try {
      body = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw Exception('Server error (HTTP ${res.statusCode})');
    }
    if (res.statusCode >= 200 && res.statusCode < 300 && body['success'] == true) {
      return body;
    }
    throw Exception(body['error'] ?? 'Request failed (HTTP ${res.statusCode})');
  }

  static Future<Map<String, dynamic>> get(String path,
      [Map<String, String>? query]) async {
    final r = await http
        .get(FtServer.uri(path, query), headers: await FtSession.headers())
        .timeout(const Duration(seconds: 30),
            onTimeout: () => throw Exception('Request timed out'));
    return _decode(r);
  }

  static Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body,
      {int timeoutSec = 90}) async {
    final r = await http
        .post(FtServer.uri(path),
            headers: await FtSession.headers(json: true), body: jsonEncode(body))
        .timeout(Duration(seconds: timeoutSec),
            onTimeout: () => throw Exception('Request timed out'));
    return _decode(r);
  }

  static Future<Map<String, dynamic>> delete(String path) async {
    final r = await http
        .delete(FtServer.uri(path), headers: await FtSession.headers())
        .timeout(const Duration(seconds: 30),
            onTimeout: () => throw Exception('Request timed out'));
    return _decode(r);
  }

  static List<Map<String, dynamic>> list(dynamic raw) => ((raw as List?) ?? [])
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
}

// ── Small helpers / widgets ──────────────────────────────────────────────────
String ftErr(Object e) => e.toString().replaceFirst('Exception: ', '');

String ftDate(dynamic iso) {
  final d = DateTime.tryParse('$iso')?.toLocal();
  if (d == null) return '';
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}

void ftSnack(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: const TextStyle(color: FtC.textPrimary)),
      backgroundColor: FtC.card,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    ));

/// Same header look as CriminalSketchScreen.
class FtHeader extends StatelessWidget {
  final String title, accent, subtitle;
  final List<Widget> actions;
  final bool showBack; // false when the screen is a bottom-nav tab
  const FtHeader({
    Key? key,
    required this.accent,
    required this.title,
    required this.subtitle,
    this.actions = const [],
    this.showBack = true,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
          gradient: FtC.headerGrad,
          border: Border(bottom: BorderSide(color: FtC.border)),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 12, 12),
            child: Row(children: [
              if (showBack) ...[
                GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    Navigator.pop(context);
                  },
                  child: Container(
                    width: 36, height: 36,
                    decoration: BoxDecoration(
                        color: FtC.card,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: FtC.border)),
                    child: const Icon(Icons.arrow_back_ios_new_rounded,
                        color: FtC.blue, size: 16),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text(accent,
                        style: const TextStyle(color: FtC.blue, fontSize: 16,
                            fontWeight: FontWeight.w900, letterSpacing: 2.5)),
                    Text(' $title',
                        style: const TextStyle(color: FtC.textPrimary, fontSize: 16,
                            fontWeight: FontWeight.w900, letterSpacing: 2.5)),
                  ]),
                  Text(subtitle,
                      style: const TextStyle(color: FtC.textMuted, fontSize: 9,
                          letterSpacing: 1.5)),
                ]),
              ),
              ...actions,
            ]),
          ),
        ),
      );
}

Widget ftIconBtn(IconData icon, VoidCallback? onTap,
        {Color color = FtC.textSecondary}) =>
    GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36, height: 36,
        margin: const EdgeInsets.only(left: 8),
        decoration: BoxDecoration(
            color: FtC.card,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: FtC.border)),
        child: Icon(icon, color: color, size: 18),
      ),
    );

Widget ftBadge(IconData icon, String label, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withOpacity(0.25))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 10),
        const SizedBox(width: 4),
        Text(label,
            style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w700)),
      ]),
    );

/// APPROVED / PENDING badge for a report.
Widget ftStatusBadge(bool approved) => approved
    ? ftBadge(Icons.check_circle_rounded, 'APPROVED', FtC.green)
    : ftBadge(Icons.hourglass_top_rounded, 'PENDING APPROVAL', FtC.amber);

/// All filled attributes as small chips.
Widget ftAttrChips(Map<String, dynamic> attrs) {
  final chips = <Widget>[];
  FtOptions.labels.forEach((key, label) {
    final v = attrs[key];
    if (v == null || '$v'.trim().isEmpty) return;
    chips.add(Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
          color: FtC.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: FtC.border)),
      child: RichText(
        text: TextSpan(children: [
          TextSpan(text: '$label: ',
              style: const TextStyle(color: FtC.textMuted, fontSize: 10)),
          TextSpan(text: '$v',
              style: const TextStyle(color: FtC.textPrimary, fontSize: 11,
                  fontWeight: FontWeight.w600)),
        ]),
      ),
    ));
  });
  if (chips.isEmpty) {
    return const Text('No attributes recorded',
        style: TextStyle(color: FtC.textMuted, fontSize: 12));
  }
  return Wrap(spacing: 6, runSpacing: 6, children: chips);
}

// ─────────────────────────────────────────────────────────────────────────────
//  MATCH ALERT (single sketch image) – used under a freshly generated sketch.
// ─────────────────────────────────────────────────────────────────────────────
class FtMatchAlert extends StatelessWidget {
  final List<Map<String, dynamic>> matches;
  final String? sketchImageUrl;
  final int sketchCount; // identical sketches grouped together
  final int maxShow;
  final int? totalCount;
  const FtMatchAlert({
    Key? key,
    required this.matches,
    this.sketchImageUrl,
    this.sketchCount = 1,
    this.maxShow = 3,
    this.totalCount,
  }) : super(key: key);

  Widget _thumb(String url, {String? tag}) => ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 56, height: 56,
          child: Stack(fit: StackFit.expand, children: [
            Image.network(url, fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                    color: FtC.surface,
                    child: const Icon(Icons.person_outline, color: FtC.textMuted))),
            if (tag != null)
              Positioned(
                right: 2, bottom: 2,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                      color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                  child: Text(tag,
                      style: const TextStyle(color: Colors.white, fontSize: 9,
                          fontWeight: FontWeight.w800)),
                ),
              ),
          ]),
        ),
      );

  Widget _row(Map<String, dynamic> m) {
    final pct = (((m['score'] as num?) ?? 0).toDouble() * 100).round();
    final scene = '${m['crimeScene'] ?? ''}'.trim();
    final type = '${m['crimeType'] ?? ''}'.trim();
    final details = '${m['crimeDetails'] ?? ''}'.trim();
    final station = '${m['station'] ?? ''}'.trim();
    final by = '${m['submittedBy'] ?? ''}'.trim();
    final mine = m['mine'] == true;
    final date = m['crimeDate'] == null ? '' : ftDate(m['crimeDate']);
    final where = [type, scene].where((e) => e.isNotEmpty).join(' • ');

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
          color: FtC.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: FtC.border)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (sketchImageUrl != null) ...[
          _thumb(sketchImageUrl!, tag: sketchCount > 1 ? '×$sketchCount' : null),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 18),
            child: Icon(Icons.compare_arrows_rounded, color: FtC.textMuted, size: 16),
          ),
        ],
        _thumb('${m['imageUrl']}'),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text('${m['caseNumber']}',
                    style: const TextStyle(color: FtC.textPrimary, fontSize: 12,
                        fontWeight: FontWeight.w800)),
              ),
              Text('$pct%',
                  style: TextStyle(
                      color: pct >= 80 ? FtC.red : FtC.amber,
                      fontSize: 13,
                      fontWeight: FontWeight.w900)),
            ]),
            if (where.isNotEmpty) ...[
              const SizedBox(height: 2),
              Row(children: [
                const Icon(Icons.place_outlined, size: 11, color: FtC.amber),
                const SizedBox(width: 3),
                Expanded(
                  child: Text(where,
                      maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: FtC.amber, fontSize: 11)),
                ),
              ]),
            ],
            if (date.isNotEmpty)
              Text('Date: $date',
                  style: const TextStyle(color: FtC.textSecondary, fontSize: 10)),
            if (station.isNotEmpty)
              Text('Station: $station',
                  style: const TextStyle(color: FtC.textSecondary, fontSize: 10)),
            if (details.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(details,
                  maxLines: 3, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: FtC.textSecondary, fontSize: 11, height: 1.4)),
            ],
            if (by.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('Reported by @$by',
                    style: const TextStyle(color: FtC.textMuted, fontSize: 10)),
              ),
            if (mine)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: ftBadge(Icons.verified_user_rounded,
                    'ALREADY REPORTED BY YOU', FtC.cyan),
              ),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (matches.isEmpty) return const SizedBox.shrink();
    final top = ((matches.first['score'] as num?) ?? 0).toDouble();
    final color = top >= 0.8 ? FtC.red : FtC.amber;
    final total = totalCount ?? matches.length;
    final shown = matches.take(maxShow).toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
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
              Text('Sketch matches $total record${total == 1 ? '' : 's'}',
                  style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w800)),
              const Text('خاکہ ریکارڈ سے مماثل ہے', style: FtC.tsUrdu),
            ]),
          ),
        ]),
        const SizedBox(height: 10),
        ...shown.map(_row),
        if (total > shown.length)
          Text('+${total - shown.length} more in My Sketches',
              style: const TextStyle(color: FtC.textMuted, fontSize: 10)),
        const Text(
          'Investigative lead only, not positive identification.  /  یہ صرف تفتیشی اشارہ ہے۔',
          style: TextStyle(color: FtC.textUrdu, fontSize: 9, height: 1.4),
        ),
      ]),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
//  NEW  –  GROUPED SKETCH MATCH CARD (home screen)
//   • all identical sketches in ONE horizontal strip (swipe left / right)
//   • "×N" badge + "1/N" counter, no duplicate cards
//   • tap any image or the record → full detail sheet
// ═════════════════════════════════════════════════════════════════════════════

String _ftS(Map m, String key) => '${m[key] ?? ''}'.trim();

List<String> _ftImages(Map<String, dynamic> sketch) {
  final l = ((sketch['images'] as List?) ?? [])
      .map((e) => '$e')
      .where((e) => e.isNotEmpty)
      .toList();
  final main = '${sketch['imageUrl'] ?? ''}';
  if (l.isEmpty && main.isNotEmpty) l.add(main);
  return l;
}

/// Full-screen viewer: swipe left/right through the images, pinch to zoom.
void ftOpenImages(BuildContext context, List<String> urls,
    {int start = 0, String? caption}) {
  if (urls.isEmpty) return;
  showDialog(
    context: context,
    barrierColor: Colors.black87,
    builder: (_) => _FtImageViewer(urls: urls, start: start, caption: caption),
  );
}

class _FtImageViewer extends StatefulWidget {
  final List<String> urls;
  final int start;
  final String? caption;
  const _FtImageViewer({required this.urls, required this.start, this.caption});
  @override
  State<_FtImageViewer> createState() => _FtImageViewerState();
}

class _FtImageViewerState extends State<_FtImageViewer> {
  late final PageController _pc = PageController(initialPage: widget.start);
  late int _i = widget.start;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.urls.length;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.zero,
      child: Stack(children: [
        Positioned.fill(
          child: PageView.builder(
            controller: _pc,
            itemCount: n,
            onPageChanged: (i) => setState(() => _i = i),
            itemBuilder: (_, i) => InteractiveViewer(
              minScale: 1,
              maxScale: 5,
              child: Center(
                child: Image.network(widget.urls[i],
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(
                        Icons.broken_image_outlined,
                        color: FtC.textMuted,
                        size: 48)),
              ),
            ),
          ),
        ),
        Positioned(
          top: MediaQuery.of(context).padding.top + 10,
          right: 14,
          child: GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              width: 38, height: 38,
              decoration: const BoxDecoration(
                  color: Colors.black54, shape: BoxShape.circle),
              child: const Icon(Icons.close_rounded, color: Colors.white, size: 20),
            ),
          ),
        ),
        Positioned(
          bottom: MediaQuery.of(context).padding.bottom + 18,
          left: 0,
          right: 0,
          child: Column(children: [
            if (widget.caption != null)
              Text(widget.caption!,
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
            if (n > 1)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                    color: Colors.black54, borderRadius: BorderRadius.circular(14)),
                child: Text('${_i + 1} / $n   •   ×$n',
                    style: const TextStyle(color: Colors.white,
                        fontSize: 12, fontWeight: FontWeight.w700)),
              ),
          ]),
        ),
      ]),
    );
  }
}

/// Horizontal strip of ALL identical sketches (scroll left / right) with a ×N badge.
class FtSketchStrip extends StatelessWidget {
  final List<String> images;
  final int count; // total identical sketches (can be > images.length)
  final double height;
  final void Function(int index)? onTap;
  const FtSketchStrip({
    Key? key,
    required this.images,
    this.count = 1,
    this.height = 110,
    this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final n = images.length;
    final total = count > n ? count : n;
    return SizedBox(
      height: height,
      child: Stack(children: [
        ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: n,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) => GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap?.call(i);
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: height * 0.85,
                height: height,
                child: Stack(fit: StackFit.expand, children: [
                  Image.network(images[i],
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                          color: FtC.surface,
                          child: const Icon(Icons.broken_image_outlined,
                              color: FtC.textMuted)),
                      loadingBuilder: (_, child, p) => p == null
                          ? child
                          : Container(
                              color: FtC.surface,
                              alignment: Alignment.center,
                              child: const SizedBox(
                                  width: 18, height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: FtC.blue)))),
                  if (n > 1)
                    Positioned(
                      left: 4, bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(6)),
                        child: Text('${i + 1}/$n',
                            style: const TextStyle(color: Colors.white,
                                fontSize: 9, fontWeight: FontWeight.w800)),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
        if (total > 1)
          Positioned(
            top: 4, right: 4,
            child: IgnorePointer(
                child: ftBadge(Icons.layers_rounded, '×$total', FtC.blue)),
          ),
      ]),
    );
  }
}

/// One matched sketch GROUP (home screen "match record" area).
class FtGroupMatchCard extends StatelessWidget {
  final Map<String, dynamic> sketch; // one item of GET /api/saved-sketches
  const FtGroupMatchCard({Key? key, required this.sketch}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final top = sketch['topMatch'] is Map
        ? Map<String, dynamic>.from(sketch['topMatch'] as Map)
        : <String, dynamic>{};
    if (top.isEmpty) return const SizedBox.shrink();

    final images = _ftImages(sketch);
    final count = ((sketch['count'] as num?) ?? 1).toInt();
    final total = ((sketch['matchCount'] as num?) ?? 1).toInt();
    final pct = (((top['score'] as num?) ?? 0).toDouble() * 100).round();
    final color = pct >= 80 ? FtC.red : FtC.amber;

    final scene = _ftS(top, 'crimeScene');
    final type = _ftS(top, 'crimeType');
    final station = _ftS(top, 'station');
    final by = _ftS(top, 'submittedBy');
    final details = _ftS(top, 'crimeDetails');
    final date = top['crimeDate'] == null ? '' : ftDate(top['crimeDate']);
    final where = [type, scene].where((e) => e.isNotEmpty).join(' • ');
    final mine = top['mine'] == true;
    final recId = '${top['id']}';

    void open([int start = 0]) {
      HapticFeedback.lightImpact();
      ftShowMatchDetail(context, sketch, recordId: recId, startImage: start);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(0.45)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // ── header
        Row(children: [
          Icon(Icons.warning_amber_rounded, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Sketch matches $total record${total == 1 ? '' : 's'}',
                  style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w800)),
              const Text('خاکہ ریکارڈ سے مماثل ہے', style: FtC.tsUrdu),
            ]),
          ),
          if (count > 1) ftBadge(Icons.layers_rounded, '×$count SAME', FtC.blue),
        ]),
        const SizedBox(height: 10),

        // ── ALL identical sketches, scroll left / right
        FtSketchStrip(images: images, count: count, height: 110, onTap: open),
        if (images.length > 1)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('◀  swipe to see all sketches  ▶  /  سب خاکے دیکھنے کے لیے سوائپ کریں',
                style: TextStyle(color: FtC.textMuted, fontSize: 9)),
          ),
        const SizedBox(height: 10),

        // ── top matched record (tap → full info)
        GestureDetector(
          onTap: () => open(),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                color: FtC.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: FtC.border)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 64, height: 64,
                  child: Image.network(_ftS(top, 'imageUrl'),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                          color: FtC.surface,
                          child: const Icon(Icons.person_outline,
                              color: FtC.textMuted))),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(_ftS(top, 'caseNumber'),
                          style: const TextStyle(color: FtC.textPrimary,
                              fontSize: 12, fontWeight: FontWeight.w800)),
                    ),
                    Text('$pct%',
                        style: TextStyle(color: color, fontSize: 13,
                            fontWeight: FontWeight.w900)),
                  ]),
                  if (where.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(children: [
                        const Icon(Icons.place_outlined, size: 11, color: FtC.amber),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(where,
                              maxLines: 2, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: FtC.amber, fontSize: 11)),
                        ),
                      ]),
                    ),
                  if (date.isNotEmpty)
                    Text('Date: $date',
                        style: const TextStyle(color: FtC.textSecondary, fontSize: 10)),
                  if (station.isNotEmpty)
                    Text('Station: $station',
                        style: const TextStyle(color: FtC.textSecondary, fontSize: 10)),
                  if (details.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(details,
                          maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: FtC.textSecondary,
                              fontSize: 11, height: 1.4)),
                    ),
                  if (by.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text('Reported by @$by',
                          style: const TextStyle(color: FtC.textMuted, fontSize: 10)),
                    ),
                  if (mine)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: ftBadge(Icons.verified_user_rounded,
                          'ALREADY REPORTED BY YOU', FtC.cyan),
                    ),
                ]),
              ),
              const Icon(Icons.chevron_right_rounded, color: FtC.textMuted, size: 20),
            ]),
          ),
        ),
        const SizedBox(height: 6),
        Row(children: [
          const Icon(Icons.touch_app_rounded, size: 11, color: FtC.blue),
          const SizedBox(width: 4),
          Text(
              total > 1
                  ? 'Tap for full details of all $total matches  /  تفصیل کے لیے دبائیں'
                  : 'Tap for full details  /  تفصیل کے لیے دبائیں',
              style: const TextStyle(color: FtC.blue, fontSize: 10,
                  fontWeight: FontWeight.w600)),
        ]),
        const SizedBox(height: 4),
        const Text(
          'Investigative lead only, not positive identification.  /  یہ صرف تفتیشی اشارہ ہے۔',
          style: TextStyle(color: FtC.textUrdu, fontSize: 9, height: 1.4),
        ),
      ]),
    );
  }
}

Future<void> ftShowMatchDetail(BuildContext context, Map<String, dynamic> sketch,
        {String? recordId, int startImage = 0}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FtMatchDetailSheet(
          sketch: sketch, recordId: recordId, startImage: startImage),
    );

// ─────────────────────────────────────────────────────────────────────────────
//  DETAIL SHEET – sketch group + every matched record with full info
//  GET /api/saved-sketches/:id/matches
// ─────────────────────────────────────────────────────────────────────────────
class FtMatchDetailSheet extends StatefulWidget {
  final Map<String, dynamic> sketch;
  final String? recordId;
  final int startImage;
  const FtMatchDetailSheet({
    Key? key,
    required this.sketch,
    this.recordId,
    this.startImage = 0,
  }) : super(key: key);
  @override
  State<FtMatchDetailSheet> createState() => _FtMatchDetailSheetState();
}

class _FtMatchDetailSheetState extends State<FtMatchDetailSheet> {
  List<Map<String, dynamic>> _matches = [];
  bool _loading = true;
  String? _error;
  String? _selId;

  List<String> get _images => _ftImages(widget.sketch);
  int get _count {
    final c = ((widget.sketch['count'] as num?) ?? 1).toInt();
    return c > _images.length ? c : _images.length;
  }

  Map<String, dynamic>? get _selected {
    for (final m in _matches) {
      if ('${m['id']}' == _selId) return m;
    }
    return _matches.isEmpty ? null : _matches.first;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final body =
          await FtApi.get('/api/saved-sketches/${widget.sketch['id']}/matches');
      if (!mounted) return;
      final list = FtApi.list(body['matches']);
      setState(() {
        _matches = list;
        _loading = false;
        _selId = list.any((m) => '${m['id']}' == widget.recordId)
            ? widget.recordId
            : (list.isNotEmpty ? '${list.first['id']}' : null);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = ftErr(e);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final attrs =
        Map<String, dynamic>.from((widget.sketch['attributes'] as Map?) ?? {});
    final desc = _ftS(widget.sketch, 'description');
    final extra = _ftS(widget.sketch, 'additionalPrompt');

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
                  width: 42, height: 4,
                  decoration: BoxDecoration(
                      color: FtC.border, borderRadius: BorderRadius.circular(2))),
            ),
            const SizedBox(height: 14),

            // ── your sketch(es)
            _ftSection('YOUR SKETCH', 'آپ کا خاکہ', Icons.draw_rounded),
            FtSketchStrip(
              images: _images,
              count: _count,
              height: 160,
              onTap: (i) => ftOpenImages(context, _images,
                  start: i, caption: 'Your sketch'),
            ),
            if (_count > 1)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  ftBadge(Icons.layers_rounded, '$_count identical sketches grouped',
                      FtC.blue),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('◀ swipe ▶',
                        style: TextStyle(color: FtC.textMuted, fontSize: 10)),
                  ),
                ]),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Saved ${ftDate(widget.sketch['createdAt'])}',
                  style: const TextStyle(color: FtC.textMuted, fontSize: 11)),
            ),
            const SizedBox(height: 10),
            ftAttrChips(attrs),
            if (desc.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(desc,
                  style: const TextStyle(
                      color: FtC.textSecondary, fontSize: 12, height: 1.6)),
            ],
            if (extra.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(extra,
                  style: const TextStyle(
                      color: FtC.textSecondary, fontSize: 12, height: 1.6)),
            ],
            const SizedBox(height: 16),
            const Divider(color: FtC.border, height: 1),
            const SizedBox(height: 14),

            // ── matched record(s)
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 30),
                child: Center(child: CircularProgressIndicator(color: FtC.blue)),
              )
            else if (_error != null)
              Column(children: [
                Text(_error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: FtC.textSecondary, fontSize: 12)),
                TextButton(
                    onPressed: _load,
                    child: const Text('Retry', style: TextStyle(color: FtC.blue))),
              ])
            else if (_matches.isEmpty)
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
              )
            else ...[
              _ftSection('MATCHED RECORDS (${_matches.length})',
                  'مماثل ریکارڈ', Icons.folder_shared_rounded),
              if (_matches.length > 1) _selector(),
              if (_selected != null) _record(_selected!),
            ],

            const SizedBox(height: 14),
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                width: double.infinity,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: FtC.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: FtC.border)),
                child: const Text('Close  /  بند کریں',
                    style: TextStyle(
                        color: FtC.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // horizontal selector of all matched records
  Widget _selector() => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: _matches.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final m = _matches[i];
              final sel = '${m['id']}' == _selId;
              final pct = (((m['score'] as num?) ?? 0).toDouble() * 100).round();
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _selId = '${m['id']}');
                },
                child: Container(
                  width: 74,
                  decoration: BoxDecoration(
                      color: FtC.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: sel ? FtC.blue : FtC.border,
                          width: sel ? 1.8 : 1)),
                  child: Column(children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius:
                            const BorderRadius.vertical(top: Radius.circular(10)),
                        child: SizedBox(
                          width: double.infinity,
                          child: Image.network(_ftS(m, 'imageUrl'),
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                  color: FtC.surface,
                                  child: const Icon(Icons.person_outline,
                                      color: FtC.textMuted))),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text('$pct%',
                          style: TextStyle(
                              color: sel ? FtC.blue : FtC.textSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w800)),
                    ),
                  ]),
                ),
              );
            },
          ),
        ),
      );

  // full info of the selected matched record
  Widget _record(Map<String, dynamic> m) {
    final pct = (((m['score'] as num?) ?? 0).toDouble() * 100).round();
    final color = pct >= 80 ? FtC.red : (pct >= 70 ? FtC.amber : FtC.blue);
    final by = _ftS(m, 'submittedBy');
    final mine = m['mine'] == true;
    final cmp = FtApi.list(m['comparison']);
    final img = _ftS(m, 'imageUrl');

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GestureDetector(
        onTap: () => ftOpenImages(context, [img], caption: _ftS(m, 'caseNumber')),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            width: double.infinity,
            height: 230,
            color: FtC.card,
            child: Image.network(img,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Icon(
                    Icons.broken_image_outlined,
                    color: FtC.textMuted,
                    size: 40)),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: Text(_ftS(m, 'caseNumber'),
              style: const TextStyle(
                  color: FtC.textPrimary, fontSize: 15, fontWeight: FontWeight.w900)),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
              color: color.withOpacity(0.15),
              borderRadius: BorderRadius.circular(10)),
          child: Text('$pct% match',
              style: TextStyle(
                  color: color, fontSize: 12, fontWeight: FontWeight.w900)),
        ),
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, children: [
        ftStatusBadge(m['approved'] == true || m['isOnline'] == true),
        if (mine)
          ftBadge(Icons.verified_user_rounded, 'ALREADY REPORTED BY YOU', FtC.cyan),
      ]),
      const SizedBox(height: 12),
      _ftSection('CRIME SCENE', 'جائے وقوعہ', Icons.place_outlined),
      _ftKv('Location', _ftS(m, 'crimeScene')),
      _ftKv('Crime type', _ftS(m, 'crimeType')),
      _ftKv('Date', m['crimeDate'] == null ? '' : ftDate(m['crimeDate'])),
      if (_ftS(m, 'crimeDetails').isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(_ftS(m, 'crimeDetails'),
            style: const TextStyle(
                color: FtC.textSecondary, fontSize: 12, height: 1.6)),
      ],
      const SizedBox(height: 12),
      _ftSection('CASE DETAILS', 'کیس کی تفصیل', Icons.gavel_rounded),
      _ftKv('Case No.', _ftS(m, 'caseNumber')),
      _ftKv('Reported by', by.isEmpty ? '' : (mine ? '@$by (you)' : '@$by')),
      _ftKv('Police station', _ftS(m, 'station')),
      _ftKv('External case', _ftS(m, 'externalCase')),
      _ftKv('Reported', m['createdAt'] == null ? '' : ftDate(m['createdAt'])),
      _ftKv('Description', _ftS(m, 'description')),
      _ftKv('Notes', _ftS(m, 'notes')),
      if (cmp.isNotEmpty) ...[
        const SizedBox(height: 12),
        _ftSection('SKETCH vs RECORD', 'خاکہ بمقابلہ ریکارڈ',
            Icons.compare_arrows_rounded),
        for (final r in cmp) _ftCmpRow(r),
      ],
    ]);
  }
}

Widget _ftSection(String en, String ur, IconData icon) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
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

Widget _ftKv(String k, String v) {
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

Widget _ftCmpRow(Map<String, dynamic> r) {
  final ok = r['match'] == true;
  final c = ok ? FtC.green : FtC.textMuted;
  final rec = '${r['record']}'.split('/').first.trim();
  final sk = '${r['sketch']}'.split('/').first.trim();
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
        child: Text(ok ? rec : '$sk  ≠  $rec',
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