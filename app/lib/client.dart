import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'core.dart';
import 'scenes.dart';
import 'shop.dart';

// ---------- Porosia që po përgatitet ----------
class DraftPhoto {
  DraftPhoto(this.path, this.width, this.height);
  final String path;
  final int width, height;
  String size = '10x15';
  int copies = 1;

  /// Nën 150 pika për inç fotoja del e paqartë në letër.
  bool get low {
    final (s, l) = paperMm[size]!;
    return min(width, height) < s / 25.4 * 150 || max(width, height) < l / 25.4 * 150;
  }
}

class Draft extends ChangeNotifier {
  final photos = <DraftPhoto>[];
  Map<String, dynamic>? _created;
  final _done = <int>{};

  int get copies => photos.fold(0, (a, p) => a + p.copies);

  void change(VoidCallback fn) {
    fn();
    _created = null;
    _done.clear();
    notifyListeners();
  }

  /// Nëse ngarkimi ndërpritet, thirrja tjetër vazhdon aty ku mbeti.
  Future<(int, String)> submit(Map<String, String> address, void Function(int done, int all) progress) async {
    final files = [for (final p in photos) File(p.path)];
    var created = _created;
    if (created == null) {
      final metas = <Map<String, Object>>[];
      for (var i = 0; i < files.length; i++) {
        final bytes = await files[i].readAsBytes();
        metas.add({'content_type': mimeOf(bytes), 'bytes': bytes.length, 'size': photos[i].size, 'copies': photos[i].copies});
      }
      created = await Api.send('POST', '/orders', body: {...address, 'photos': metas}) as Map<String, dynamic>;
      _created = created;
    }
    final nr = created['nr'] as int, token = created['token'] as String;
    final uploads = created['uploads'] as List;
    for (var i = 0; i < files.length; i++) {
      progress(i, files.length);
      if (_done.contains(i)) continue;
      final u = uploads[i] as Map<String, dynamic>;
      await Api.upload(u['url'] as String, u['content_type'] as String, await files[i].readAsBytes());
      _done.add(i);
    }
    progress(files.length, files.length);
    try {
      await Api.send('POST', '/orders/$nr/complete', orderToken: token);
    } on ApiError catch (e) {
      final d = e.detail;
      if (d is Map && d['missing'] is List) _done.removeAll((d['missing'] as List).cast<int>());
      rethrow;
    }
    await Api.prefs.setStringList('orders', ['$nr|$token', ...?Api.prefs.getStringList('orders')]);
    change(photos.clear);
    return (nr, token);
  }
}

String mimeOf(Uint8List b) =>
    b.length > 3 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E ? 'image/png' : 'image/jpeg';

final draft = Draft();

/// Hap galerinë. iPhone i kthen fotot si JPEG, që t'i lexojë çdo kompjuter.
Future<int> pickPhotos() async {
  final picked = await ImagePicker()
      .pickMultiImage(maxWidth: 4200, maxHeight: 4200, imageQuality: 95, requestFullMetadata: false);
  final fresh = <DraftPhoto>[];
  for (final x in picked) {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(await x.readAsBytes());
      final d = await ui.ImageDescriptor.encoded(buffer);
      fresh.add(DraftPhoto(x.path, d.width, d.height));
      d.dispose();
      buffer.dispose();
    } on Exception {
      continue; // Skedar që nuk është foto e lexueshme.
    }
  }
  final room = 100 - draft.photos.length;
  if (fresh.isNotEmpty) draft.change(() => draft.photos.addAll(fresh.take(max(0, room))));
  return picked.length - min(fresh.length, max(0, room));
}

// ---------- 1. Fillimi ----------
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  Future<void> _start(BuildContext context) async {
    if (draft.photos.isEmpty) {
      try {
        await pickPhotos();
      } on Exception {
        if (context.mounted) toast(context, 'Lejo qasjen te fotot në Cilësimet e telefonit.');
        return;
      }
    }
    if (context.mounted && draft.photos.isNotEmpty) {
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PhotosPage()));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          minimum: const EdgeInsets.fromLTRB(24, 16, 24, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Image.asset('assets/logo.png', width: 36, height: 36, excludeFromSemantics: true),
              const SizedBox(width: 10),
              Text.rich(
                const TextSpan(children: [
                  TextSpan(text: 'Foto'),
                  TextSpan(text: 'Lab', style: TextStyle(color: accent)),
                  TextSpan(text: ' KS'),
                ]),
                style: h1.copyWith(fontSize: 22, letterSpacing: -0.5),
              ),
            ]),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Center(child: Image.asset('assets/hero.png', semanticLabel: 'Tri fotografi të printuara')),
              ),
            ),
            Text('Nga telefoni,\nnë dorën tënde.', style: h1.copyWith(fontSize: 38, height: 1.05, letterSpacing: -1.3)),
            const SizedBox(height: 12),
            const Text("Zgjidh fotot, cakto madhësinë dhe ne t'i printojmë në letër glossy.",
                style: TextStyle(fontSize: 17, height: 1.45, color: muted)),
            const SizedBox(height: 24),
            PrimaryButton('Zgjidh fotot', icon: Icons.add, onTap: () => _start(context)),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: SoftButton('Porositë e mia',
                  height: 52,
                  onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MyOrdersPage()))),
            ),
            const SizedBox(height: 12),
            const Center(child: Text('Pa llogari dhe pa fjalëkalim', style: TextStyle(fontSize: 14, color: muted))),
          ]),
        ),
      );
}

// ---------- 2. Fotot dhe madhësia ----------
class PhotosPage extends StatefulWidget {
  const PhotosPage({super.key});
  @override
  State<PhotosPage> createState() => _PhotosPageState();
}

class _PhotosPageState extends State<PhotosPage> {
  Prices? prices;

  @override
  void initState() {
    super.initState();
    Api.prices().then((p) {
      if (mounted) setState(() => prices = p);
    }, onError: (_) {});
  }

  Future<void> _add() async {
    try {
      final skipped = await pickPhotos();
      if (skipped > 0 && mounted) toast(context, '$skipped foto nuk u shtuan. Një porosi mban deri në 100 foto.');
    } on Exception {
      if (mounted) toast(context, 'Galeria nuk u hap. Provo përsëri.');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: draft,
        builder: (context, _) {
          final photos = draft.photos;
          return Scaffold(
            appBar: AppBar(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.white,
              actions: [Padding(padding: const EdgeInsets.only(right: 20), child: SoftButton('Shto foto', height: 44, onTap: _add))],
            ),
            body: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Cila madhësi?', style: h1),
                  const SizedBox(height: 14),
                  Row(children: [
                    for (final s in sizes) ...[
                      if (s != sizes.first) const SizedBox(width: 8),
                      Expanded(child: _SizeChip(s, on: photos.isNotEmpty && photos.every((p) => p.size == s))),
                    ],
                  ]),
                  const SizedBox(height: 12),
                  const Text('Vlen për të gjitha. Mund ta ndryshosh te secila foto.',
                      style: TextStyle(fontSize: 14, color: muted)),
                ]),
              ),
              Expanded(
                child: ColoredBox(
                  color: mist,
                  child: photos.isEmpty
                      ? const Center(child: Text('Shto të paktën një foto.', style: TextStyle(color: muted)))
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
                          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 240, mainAxisExtent: 248, mainAxisSpacing: 12, crossAxisSpacing: 12),
                          itemCount: photos.length,
                          itemBuilder: (_, i) => _PhotoCard(photos[i]),
                        ),
                ),
              ),
              Container(
                decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: line))),
                child: SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(24, 14, 24, 16),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(draft.copies == 1 ? '1 kopje' : '${draft.copies} kopje',
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                        if (prices != null)
                          Text(money(prices!.photos(photos.map((p) => (p.size, p.copies)))),
                              style: const TextStyle(fontSize: 14, color: muted)),
                      ]),
                    ),
                    SizedBox(
                      width: 150,
                      child: PrimaryButton('Vazhdo',
                          onTap: photos.isEmpty
                              ? null
                              : () => Navigator.push(
                                  context, MaterialPageRoute<void>(builder: (_) => AddressPage(prices: prices)))),
                    ),
                  ]),
                ),
              ),
            ]),
          );
        },
      );
}

class _SizeChip extends StatelessWidget {
  const _SizeChip(this.size, {required this.on});
  final String size;
  final bool on;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: on,
        child: OutlinedButton(
          onPressed: () => draft.change(() {
            for (final p in draft.photos) {
              p.size = size;
            }
          }),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 48),
            padding: EdgeInsets.zero,
            backgroundColor: on ? navy : Colors.white,
            foregroundColor: on ? Colors.white : navy,
            side: BorderSide(color: on ? navy : const Color(0xFFC9D0DE), width: 2),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: Text(size, style: const TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w600)),
        ),
      );
}

class _PhotoCard extends StatelessWidget {
  const _PhotoCard(this.photo);
  final DraftPhoto photo;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(fit: StackFit.expand, children: [
                Image.file(File(photo.path), fit: BoxFit.cover, cacheWidth: 500),
                Align(
                  alignment: Alignment.topRight,
                  child: IconButton(
                    tooltip: 'Hiqe foton',
                    onPressed: () => draft.change(() => draft.photos.remove(photo)),
                    icon: const CircleAvatar(radius: 14, backgroundColor: navy, child: Icon(Icons.close, size: 18, color: Colors.white)),
                  ),
                ),
                if (photo.low)
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: Container(
                      margin: const EdgeInsets.all(6),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: const Color(0xFFFFE39A), borderRadius: BorderRadius.circular(8)),
                      child: const Text('E vogël për këtë madhësi',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF4A3200))),
                    ),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          SizeDropdown(value: photo.size, onChanged: (v) => draft.change(() => photo.size = v)),
          const SizedBox(height: 8),
          Stepper99(value: photo.copies, onChanged: (v) => draft.change(() => photo.copies = v)),
        ]),
      );
}

// ---------- 3. Adresa ----------
class AddressPage extends StatefulWidget {
  const AddressPage({super.key, this.prices});
  final Prices? prices;
  @override
  State<AddressPage> createState() => _AddressPageState();
}

class _AddressPageState extends State<AddressPage> {
  final form = GlobalKey<FormState>();
  late final fields = {
    for (final k in ['name', 'phone', 'city', 'address']) k: TextEditingController(text: Api.prefs.getString('c_$k') ?? '')
  };
  (int, int)? sending;

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    if (!form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final address = {for (final e in fields.entries) e.key: e.value.text.trim()};
    for (final e in address.entries) {
      await Api.prefs.setString('c_${e.key}', e.value);
    }
    setState(() => sending = (0, draft.photos.length));
    try {
      final (nr, token) = await draft.submit(address, (d, a) {
        if (mounted) setState(() => sending = (d, a));
      });
      if (!mounted) return;
      await Navigator.pushAndRemoveUntil(
          context, MaterialPageRoute<void>(builder: (_) => StatusPage(nr: nr, token: token)), (r) => r.isFirst);
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() => sending = null);
      toast(context, e is ApiError ? e : 'Porosia nuk u dërgua. Provo përsëri.');
    }
  }

  Widget _field(String key, String label, String hint, TextInputType type, String autofill, int minLength) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextFormField(
            controller: fields[key],
            // Të dhënat e një porosie të nisur nuk ndryshojnë gjatë ngarkimit.
            onChanged: (_) => draft.change(() {}),
            enabled: sending == null,
            keyboardType: type,
            autofillHints: [autofill],
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(hintText: hint),
            validator: (v) {
              final t = key == 'phone' ? (v ?? '').replaceAll(RegExp(r'\D'), '') : (v ?? '').trim();
              return t.length < minLength ? 'Plotëso këtë fushë.' : null;
            },
          ),
        ]),
      );

  Widget _row(String a, String b, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Expanded(child: Text(a, style: TextStyle(color: bold ? navy : muted, fontWeight: bold ? FontWeight.w600 : null))),
          Text(b, style: TextStyle(fontWeight: bold ? FontWeight.w600 : null)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final p = widget.prices;
    final photos = p?.photos(draft.photos.map((x) => (x.size, x.copies)));
    final total = photos == null || p?.delivery == null ? null : photos + p!.delivery!;
    final s = sending;
    return PopScope(
      canPop: s == null,
      child: Scaffold(
        appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.white, automaticallyImplyLeading: s == null),
        body: Form(
          key: form,
          child: AutofillGroup(
            child: ListView(padding: const EdgeInsets.fromLTRB(24, 4, 24, 20), children: [
              const Text("Ku t'i sjellim?", style: h1),
              const SizedBox(height: 20),
              _field('name', 'Emri dhe mbiemri', 'Shkruaj emrin', TextInputType.name, AutofillHints.name, 2),
              _field('phone', 'Telefoni', '04_ ___ ___', TextInputType.phone, AutofillHints.telephoneNumber, 6),
              _field('city', 'Qyteti', 'p.sh. Prishtinë', TextInputType.text, AutofillHints.addressCity, 2),
              _field('address', 'Adresa', 'Rruga dhe numri', TextInputType.streetAddress, AutofillHints.streetAddressLine1, 2),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                decoration: BoxDecoration(color: mist, borderRadius: BorderRadius.circular(16)),
                child: total == null
                    ? const Text('Do të të telefonojmë për çmimin para se ta printojmë. Paguan kur t\'i marrësh fotot.')
                    : Column(children: [
                        _row('${draft.copies} foto glossy', money(photos)),
                        _row('Dërgesa', money(p!.delivery)),
                        _row("Paguan kur t'i marrësh", money(total), bold: true),
                      ]),
              ),
            ]),
          ),
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(24, 14, 24, 16),
          child: s == null
              ? PrimaryButton('Dërgo porosinë', onTap: _send)
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(s.$1 < s.$2 ? 'Po ngarkohet ${s.$1 + 1} nga ${s.$2}' : 'Po përfundon',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                      value: s.$2 == 0 ? null : s.$1 / s.$2, minHeight: 12, borderRadius: BorderRadius.circular(6), backgroundColor: soft),
                  const SizedBox(height: 10),
                  const Text('Mos e mbyll aplikacionin.', style: TextStyle(fontSize: 14, color: muted)),
                ]),
        ),
      ),
    );
  }
}

// ---------- 4. Statusi i porosisë ----------
class StatusPage extends StatefulWidget {
  const StatusPage({super.key, required this.nr, required this.token});
  final int nr;
  final String token;
  @override
  State<StatusPage> createState() => _StatusPageState();
}

class _StatusPageState extends State<StatusPage> {
  Map<String, dynamic>? data;
  Object? error;
  bool busy = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    _load();
    timer = Timer.periodic(const Duration(seconds: 12), (_) => _load());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _load([String method = 'GET', String path = '']) async {
    try {
      final d = await Api.send(method, '/orders/${widget.nr}$path', orderToken: widget.token) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        data = d;
        error = null;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  Future<void> _received() async {
    if (!await confirm(context, 'I more fotot?', 'Porosia mbyllet dhe fotot fshihen nga sistemi ynë.', 'Po, i mora')) return;
    if (!mounted) return;
    setState(() => busy = true);
    await _load('POST', '/received');
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => StatusView(
        nr: widget.nr,
        status: data?['status'] as String? ?? 'new',
        count: data?['count'] as int?,
        total: data?['total'] as int?,
        error: error?.toString(),
        onReceived: busy ? null : _received,
        onHome: () => Navigator.popUntil(context, (r) => r.isFirst),
      );
}

class StatusView extends StatelessWidget {
  const StatusView({super.key, required this.nr, required this.status, this.count, this.total, this.error, this.onReceived, this.onHome});
  final int nr;
  final String status;
  final int? count, total;
  final String? error;
  final VoidCallback? onReceived, onHome;

  static const steps = [
    ('new', 'U pranua', 'I morëm fotot e tua', 'Së shpejti fillojmë t\'i printojmë.'),
    ('printing', 'Po printohet', 'Po i printojmë fotot', 'Në letër glossy, një nga një.'),
    ('ready', 'Gati', 'Paketa jote është gati', 'E mbyllëm dhe pret të niset.'),
    ('shipped', 'E dërguar', 'Fotot janë rrugës', 'Mbaje telefonin afër, të telefonojmë para se të vijmë.'),
    ('delivered', 'E pranuar', 'Fotot janë te ti', 'Faleminderit! Shpresojmë të të pëlqejnë.'),
  ];

  @override
  Widget build(BuildContext context) {
    const light = Color(0xFFD3D9E6);
    final at = steps.indexWhere((s) => s.$1 == status);
    final cancelled = status == 'cancelled';
    final (_, _, title, text) = at < 0 ? ('', '', cancelled ? 'Porosia u anulua' : 'Porosia jote', cancelled ? 'Fotot u fshinë nga sistemi ynë.' : '') : steps[at];
    return Scaffold(
      backgroundColor: navy,
      body: SafeArea(
        minimum: const EdgeInsets.fromLTRB(24, 16, 24, 20),
        child: Column(children: [
          Expanded(
            child: ListView(padding: EdgeInsets.zero, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(26),
                child: AspectRatio(
                  aspectRatio: 320 / 220,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 500),
                    child: StatusScene(status, key: ValueKey(status)),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(title, style: h1.copyWith(fontSize: 32, color: Colors.white)),
              const SizedBox(height: 8),
              if (text.isNotEmpty) Text(text, style: const TextStyle(fontSize: 17, height: 1.4, color: Colors.white)),
              const SizedBox(height: 6),
              Text(['Nr. $nr', if (count != null) fotoCount(count!), if (total != null) money(total)].join(', '),
                  style: const TextStyle(fontSize: 15, color: light)),
              if (error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error!, style: const TextStyle(color: Color(0xFFFFE39A)))),
              if (!cancelled)
                Container(
                  margin: const EdgeInsets.only(top: 20, bottom: 16),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
                  child: Column(children: [
                    for (final (i, s) in steps.indexed)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(children: [
                          Icon(i <= at ? Icons.check_circle : Icons.circle_outlined,
                              size: 28, color: i <= at ? accent : const Color(0xFFA9B2C5), semanticLabel: i <= at ? 'Kryer' : 'Në pritje'),
                          const SizedBox(width: 14),
                          Text(s.$2,
                              style: TextStyle(fontSize: 17, color: i <= at ? navy : muted, fontWeight: i == at ? FontWeight.w600 : FontWeight.w400)),
                        ]),
                      ),
                  ]),
                ),
            ]),
          ),
          const SizedBox(height: 10),
          if (status == 'shipped') ...[
            PrimaryButton('E mora porosinë', icon: Icons.check, onTap: onReceived),
            TextButton(
                onPressed: onHome,
                style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(0, 48)),
                child: const Text('Kthehu në fillim')),
          ] else
            PrimaryButton('Kthehu në fillim', color: Colors.white, fg: navy, onTap: onHome),
        ]),
      ),
    );
  }
}

// ---------- Porositë e mia ----------
class MyOrdersPage extends StatelessWidget {
  const MyOrdersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final saved = [for (final s in Api.prefs.getStringList('orders') ?? <String>[]) s.split('|')];
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.white),
      body: ListView(padding: const EdgeInsets.fromLTRB(24, 4, 24, 20), children: [
        const Text('Porositë e mia', style: h1),
        const SizedBox(height: 16),
        if (saved.isEmpty) const Text('Ende nuk ke porosi. Kur ta dërgosh të parën, e gjen këtu.', style: TextStyle(color: muted)),
        for (final s in saved)
          Card(
            color: mist,
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: ListTile(
              minTileHeight: 68,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: Text('Nr. ${s[0]}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: navy)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                  context, MaterialPageRoute<void>(builder: (_) => StatusPage(nr: int.parse(s[0]), token: s[1]))),
            ),
          ),
      ]),
      bottomNavigationBar: SafeArea(
        child: TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(0, 52), foregroundColor: muted),
          onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ShopGate())),
          child: const Text('Hyrja e dyqanit'),
        ),
      ),
    );
  }
}
