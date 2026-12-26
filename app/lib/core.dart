import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Për prova me server lokal: --dart-define=API=http://localhost:8000
const apiBase = String.fromEnvironment('API', defaultValue: 'https://server-production-7998f5e7.up.railway.app');

const sizes = ['10x15', '13x18', '20x25', 'A4'];

/// Ana e shkurtër dhe e gjatë e letrës, në milimetra.
const paperMm = <String, (double, double)>{
  '10x15': (101.6, 152.4),
  '13x18': (127, 178),
  '20x25': (203.2, 254),
  'A4': (210, 297),
};

const navy = Color(0xFF14213D);
const accent = Color(0xFFC23C15);
const orange = Color(0xFFE4572E);
const mist = Color(0xFFF3F5FA);
const soft = Color(0xFFEEF1F7);
const muted = Color(0xFF4A5163);
const line = Color(0xFFDDE2EC);

const h1 = TextStyle(
    fontFamily: 'SpaceGrotesk', fontWeight: FontWeight.w700, fontSize: 32, height: 1.1, letterSpacing: -0.8, color: navy);

ThemeData theme() => ThemeData(
      useMaterial3: true,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: Colors.white,
      colorScheme: ColorScheme.fromSeed(seedColor: accent, primary: accent, onPrimary: Colors.white, surface: Colors.white),
      textTheme: const TextTheme(
        bodyLarge: TextStyle(fontSize: 17, color: navy),
        bodyMedium: TextStyle(fontSize: 16, color: navy, height: 1.4),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFA9B2C5))),
      ),
    );

String money(int? cents) => cents == null ? 'Çmimi me telefon' : '${(cents / 100).toStringAsFixed(2)} €';
String fotoCount(int n) => '$n foto';

const statusText = {
  'new': 'E re',
  'printing': 'Po printohet',
  'ready': 'Gati',
  'shipped': 'E dërguar',
  'delivered': 'E pranuar',
  'cancelled': 'E anuluar',
};

class ApiError implements Exception {
  ApiError(this.status, this.message, [this.detail]);
  final int status;
  final String message;
  final dynamic detail;
  @override
  String toString() => message;
}

class Prices {
  Prices(this.sizes, this.delivery);
  factory Prices.fromJson(Map<String, dynamic> j) =>
      Prices(Map<String, int?>.from(j['sizes'] as Map), j['delivery'] as int?);
  final Map<String, int?> sizes;
  final int? delivery;

  /// Shuma e fotove pa dërgesën; null kur mungon ndonjë çmim.
  int? photos(Iterable<(String, int)> items) {
    var sum = 0;
    for (final (size, copies) in items) {
      final p = sizes[size];
      if (p == null) return null;
      sum += p * copies;
    }
    return sum;
  }
}

class Order {
  Order.fromJson(Map<String, dynamic> j)
      : nr = j['nr'] as int,
        status = j['status'] as String,
        name = j['name'] as String? ?? '',
        phone = j['phone'] as String? ?? '',
        city = j['city'] as String? ?? '',
        address = j['address'] as String? ?? '',
        total = j['total'] as int?,
        purged = j['purged'] == true || j['purged'] == 1,
        created = DateTime.fromMillisecondsSinceEpoch(((j['created'] as num? ?? 0) * 1000).round()),
        sizes = Map<String, int>.from(j['sizes'] as Map? ?? {}),
        photos = [for (final p in (j['photos'] as List? ?? [])) RemotePhoto.fromJson(p as Map<String, dynamic>)];

  final int nr;
  String status;
  final String name, phone, city, address;
  final int? total;
  final bool purged;
  final DateTime created;
  final Map<String, int> sizes;
  final List<RemotePhoto> photos;

  int get count => sizes.values.fold(0, (a, b) => a + b);
  String get sizeText => sizes.keys.length == 1 ? sizes.keys.first : '${sizes.keys.length} madhësi';
}

class RemotePhoto {
  RemotePhoto.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        url = j['url'] as String,
        size = j['size'] as String,
        ext = j['ext'] as String,
        copies = j['copies'] as int;
  final String id, url, size, ext;
  final int copies;
}

class Api {
  Api._();
  static late SharedPreferences prefs;
  static final _client = http.Client();

  /// Thirret kur sesioni i dyqanit ka skaduar.
  static String? get adminToken => prefs.getString('admin');

  static Future<dynamic> send(String method, String path, {Object? body, String? orderToken, bool admin = false}) async {
    final req = http.Request(method, Uri.parse('$apiBase$path'));
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    if (orderToken != null) req.headers['X-Order-Token'] = orderToken;
    if (admin) req.headers['Authorization'] = 'Bearer ${adminToken ?? ''}';
    final http.Response r;
    try {
      r = await http.Response.fromStream(await _client.send(req).timeout(const Duration(seconds: 30)));
    } on Exception {
      throw ApiError(0, 'Nuk ka lidhje me serverin. Kontrollo internetin.');
    }
    dynamic data;
    try {
      data = jsonDecode(utf8.decode(r.bodyBytes));
    } on FormatException {
      data = null;
    }
    if (r.statusCode >= 400) {
      if (r.statusCode == 401 && admin) await prefs.remove('admin');
      final detail = data is Map ? data['detail'] : null;
      throw ApiError(r.statusCode, detail is String ? detail : 'Diçka shkoi keq. Provo përsëri.', detail);
    }
    return data;
  }

  static Future<Prices> prices() async => Prices.fromJson(await send('GET', '/prices') as Map<String, dynamic>);

  static Future<void> login(String email, String password) async {
    final r = await send('POST', '/admin/login', body: {'email': email, 'password': password});
    await prefs.setString('admin', r['token'] as String);
  }

  /// Porosi të shpikura, për ta parë dyqanin pa llogari.
  static Future<void> demo() async {
    final r = await send('POST', '/admin/demo');
    await prefs.setString('admin', r['token'] as String);
  }

  static Future<void> logout() => prefs.remove('admin');

  static Future<List<Order>> orders() async =>
      [for (final o in await send('GET', '/admin/orders', admin: true) as List) Order.fromJson(o as Map<String, dynamic>)];

  static Future<Order> order(int nr) async =>
      Order.fromJson(await send('GET', '/admin/orders/$nr', admin: true) as Map<String, dynamic>);

  static Future<void> setStatus(int nr, String status) =>
      send('PATCH', '/admin/orders/$nr', body: {'status': status}, admin: true);

  static Future<List<int>> download(String url) async {
    try {
      final r = await _client.get(Uri.parse(url)).timeout(const Duration(minutes: 2));
      if (r.statusCode == 200) return r.bodyBytes;
    } on Exception {
      // Mesazhi më poshtë vlen për të dy rastet.
    }
    throw ApiError(0, 'Fotoja nuk u shkarkua. Provo përsëri.');
  }

  static Future<void> upload(String url, String type, List<int> bytes) async {
    for (var attempt = 1;; attempt++) {
      try {
        final r = await _client
            .put(Uri.parse(url), headers: {'Content-Type': type}, body: bytes)
            .timeout(const Duration(minutes: 3));
        if (r.statusCode < 300) return;
        if (r.statusCode < 500) throw ApiError(r.statusCode, 'Ngarkimi u refuzua. Provo përsëri.');
      } on ApiError {
        rethrow;
      } on Exception {
        // Provohet përsëri më poshtë.
      }
      if (attempt == 3) throw ApiError(0, 'Lidhja u ndërpre. Shtyp përsëri për të vazhduar.');
      await Future<void>.delayed(Duration(seconds: attempt * 2));
    }
  }
}

// ---------- Pjesë të përbashkëta ----------
class PrimaryButton extends StatelessWidget {
  const PrimaryButton(this.label, {super.key, required this.onTap, this.icon, this.color = accent, this.fg = Colors.white});
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color color, fg;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 60,
        width: double.infinity,
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: color,
            foregroundColor: fg,
            disabledBackgroundColor: line,
            disabledForegroundColor: muted,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 18, fontWeight: FontWeight.w600),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[Icon(icon, size: 22), const SizedBox(width: 10)],
            Flexible(child: Text(label, textAlign: TextAlign.center)),
          ]),
        ),
      );
}

class SoftButton extends StatelessWidget {
  const SoftButton(this.label, {super.key, required this.onTap, this.height = 48, this.color = soft});
  final String label;
  final VoidCallback? onTap;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: color,
            foregroundColor: navy,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w600),
          ),
          child: Text(label),
        ),
      );
}

/// Butonat − n + për numrin e kopjeve.
class Stepper99 extends StatelessWidget {
  const Stepper99({super.key, required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;

  Widget _b(IconData icon, String label, int next) => IconButton(
        onPressed: next < 1 || next > 99 ? null : () => onChanged(next),
        tooltip: label,
        icon: Icon(icon, size: 20),
        style: IconButton.styleFrom(
          backgroundColor: soft,
          foregroundColor: navy,
          fixedSize: const Size(44, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );

  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        _b(Icons.remove, 'Një kopje më pak', value - 1),
        Text('$value', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        _b(Icons.add, 'Një kopje më shumë', value + 1),
      ]);
}

class SizeDropdown extends StatelessWidget {
  const SizeDropdown({super.key, required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
            color: Colors.white, border: Border.all(color: const Color(0xFFC9D0DE)), borderRadius: BorderRadius.circular(12)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: value,
            isExpanded: true,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 16, color: navy),
            items: [for (final s in sizes) DropdownMenuItem(value: s, child: Text(s == 'A4' ? s : '$s cm'))],
            onChanged: (v) => v == null ? null : onChanged(v),
          ),
        ),
      );
}

/// Ndarja "Të reja / Në printim / Të nisura".
class StatusTabs extends StatelessWidget {
  const StatusTabs({super.key, required this.value, required this.orders, required this.onChanged});
  final String value;
  final List<Order> orders;
  final ValueChanged<String> onChanged;
  static const tabs = {'new': 'Të reja', 'printing': 'Në printim', 'ready': 'Gati', 'shipped': 'Dërguar'};

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          for (final e in tabs.entries)
            Expanded(
              child: Semantics(
                selected: e.key == value,
                child: TextButton(
                  onPressed: () => onChanged(e.key),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    backgroundColor: e.key == value ? navy : Colors.transparent,
                    foregroundColor: e.key == value ? Colors.white : navy,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: FittedBox(
                    child: Text('${e.value} ${orders.where((o) => o.status == e.key).length}',
                        style: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            ),
        ]),
      );
}

void toast(BuildContext context, Object message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('$message'), behavior: SnackBarBehavior.floating));
}

Future<bool> confirm(BuildContext context, String title, String text, String yes) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Kthehu')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
        ],
      ),
    ) ??
    false;
