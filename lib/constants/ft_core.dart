// ═══════════════════════════════════════════════════════════════════════════════
//  ft_core.dart – shared by home_screen.dart, records_screen.dart and
//  saved_sketches_screen.dart  (public versions of _C / _Server, API client,
//  filter options and a few small widgets)
// ═══════════════════════════════════════════════════════════════════════════════
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

class FtServer {
  /// ← the ONLY place to change host/port (home_screen's _Server uses it too)
  static const baseUrl = 'http://192.168.0.109:7000';
  static Uri uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$baseUrl$path').replace(queryParameters: query);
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

// ── API client ───────────────────────────────────────────────────────────────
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
        .get(FtServer.uri(path, query))
        .timeout(const Duration(seconds: 30),
            onTimeout: () => throw Exception('Request timed out'));
    return _decode(r);
  }

  static Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body,
      {int timeoutSec = 90}) async {
    final r = await http
        .post(FtServer.uri(path),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body))
        .timeout(Duration(seconds: timeoutSec),
            onTimeout: () => throw Exception('Request timed out'));
    return _decode(r);
  }

  static Future<Map<String, dynamic>> delete(String path) async {
    final r = await http
        .delete(FtServer.uri(path))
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