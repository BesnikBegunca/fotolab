import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core.dart';

/// Hyrja e dyqanit në telefon: kërkon llogarinë vetëm kur nuk ka sesion.
class ShopGate extends StatefulWidget {
  const ShopGate({super.key});
  @override
  State<ShopGate> createState() => _ShopGateState();
}

class _ShopGateState extends State<ShopGate> {
  @override
  Widget build(BuildContext context) => Api.adminToken == null
      ? LoginPage(onDone: () => setState(() {}))
      : OrdersPage(onLogout: () => setState(() {}));
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController(), password = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> _go({bool demo = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await (demo ? Api.demo() : Api.login(email.text.trim(), password.text));
      if (mounted) widget.onDone();
    } on ApiError catch (e) {
      if (mounted) setState(() {
          busy = false;
          error = e.message;
        });
    }
  }

  Widget _field(String label, TextEditingController c, String hint, {bool secret = false}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white)),
        const SizedBox(height: 6),
        TextField(
          controller: c,
          obscureText: secret,
          autocorrect: false,
          enableSuggestions: !secret,
          keyboardType: secret ? TextInputType.visiblePassword : TextInputType.emailAddress,
          autofillHints: [hint],
          textInputAction: secret ? TextInputAction.go : TextInputAction.next,
          onSubmitted: secret ? (_) => _go() : null,
        ),
        const SizedBox(height: 20),
      ]);

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: navy,
        appBar: AppBar(backgroundColor: navy, foregroundColor: Colors.white),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
                  Align(alignment: Alignment.centerLeft, child: Image.asset('assets/logo_light.png', width: 84, semanticLabel: 'FotoLab KS')),
                  const SizedBox(height: 22),
                  Text('Hyrja e dyqanit', style: h1.copyWith(color: Colors.white)),
                  const SizedBox(height: 22),
                  _field('Email', email, AutofillHints.username),
                  _field('Fjalëkalimi', password, AutofillHints.password, secret: true),
                  if (error != null)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text(error!, style: const TextStyle(color: Color(0xFFFFE39A)))),
                  PrimaryButton(busy ? 'Po hyn' : 'Hyr', onTap: busy ? null : _go),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: busy ? null : () => _go(demo: true),
                    style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(0, 48)),
                    child: const Text('Shiko demon'),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
}

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key, required this.onLogout});
  final VoidCallback onLogout;
  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  List<Order>? orders;
  Object? error;
  String tab = 'new';
  Timer? timer;

  @override
  void initState() {
    super.initState();
    _load();
    timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final o = await Api.orders();
      if (mounted) setState(() {
          orders = o;
          error = null;
        });
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.status == 401) return widget.onLogout();
      setState(() => error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = orders ?? [];
    final rows = all.where((o) => o.status == tab).toList();
    return Scaffold(
      backgroundColor: mist,
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.white, actions: [
        TextButton(
            onPressed: () async {
              await Api.logout();
              widget.onLogout();
            },
            child: const Text('Dil')),
        const SizedBox(width: 12),
      ]),
      body: Column(children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Porositë', style: h1),
            const SizedBox(height: 16),
            StatusTabs(value: tab, orders: all, onChanged: (v) => setState(() => tab = v)),
          ]),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(padding: const EdgeInsets.fromLTRB(24, 16, 24, 34), children: [
              if (error != null) Text('$error', style: const TextStyle(color: accent)),
              if (orders == null && error == null) const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())),
              if (orders != null && rows.isEmpty)
                const Padding(padding: EdgeInsets.only(top: 40), child: Text('Nuk ka porosi këtu.', textAlign: TextAlign.center, style: TextStyle(color: muted))),
              for (final o in rows)
                Card(
                  color: Colors.white,
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    title: Text('Nr. ${o.nr}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: navy)),
                    subtitle: Text('${fotoCount(o.count)}, ${o.sizeText}\n${o.name}, ${o.city}', style: const TextStyle(fontSize: 15, color: muted, height: 1.45)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => OrderPage(nr: o.nr)));
                      await _load();
                    },
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class OrderPage extends StatefulWidget {
  const OrderPage({super.key, required this.nr});
  final int nr;
  @override
  State<OrderPage> createState() => _OrderPageState();
}

class _OrderPageState extends State<OrderPage> {
  Order? order;
  Object? error;
  String? busy;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final o = await Api.order(widget.nr);
      if (mounted) setState(() {
          order = o;
          error = null;
        });
    } on ApiError catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  Future<void> _status(String s) async {
    setState(() => busy = 'Po ruhet');
    try {
      await Api.setStatus(widget.nr, s);
      await _load();
    } on ApiError catch (e) {
      if (mounted) toast(context, e);
    }
    if (mounted) setState(() => busy = null);
  }

  Future<void> _download() async {
    final o = order!;
    try {
      if (!await Gal.requestAccess(toAlbum: true)) {
        if (mounted) toast(context, 'Lejo qasjen te fotot në Cilësimet e telefonit.');
        return;
      }
      for (final (i, p) in o.photos.indexed) {
        if (!mounted) return;
        setState(() => busy = 'Po shkarkohet ${i + 1} nga ${o.photos.length}');
        final bytes = Uint8List.fromList(await Api.download(p.url));
        await Gal.putImageBytes(bytes, album: 'FotoLab ${o.nr} ${p.size}', name: '${o.nr}-${i + 1}-${p.copies}kopje');
      }
      if (o.status == 'new') await _status('printing');
      if (mounted) toast(context, 'Fotot u ruajtën në galeri, në albume sipas madhësisë.');
    } on ApiError catch (e) {
      if (mounted) toast(context, e);
    } on GalException {
      if (mounted) toast(context, 'Fotot nuk u ruajtën. Kontrollo hapësirën në telefon.');
    } finally {
      if (mounted) setState(() => busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = order;
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.white, actions: [
        if (o != null && const ['new', 'printing', 'ready'].contains(o.status))
          TextButton(
            onPressed: busy != null
                ? null
                : () async {
                    if (await confirm(context, 'Ta anulojmë porosinë?', 'Fotot fshihen dhe nuk kthehen më.', 'Anuloje')) await _status('cancelled');
                  },
            child: const Text('Anulo porosinë'),
          ),
        const SizedBox(width: 12),
      ]),
      body: o == null
          ? Center(child: error == null ? const CircularProgressIndicator() : Text('$error'))
          : ListView(padding: const EdgeInsets.fromLTRB(24, 0, 24, 20), children: [
              Row(children: [
                Expanded(child: Text('Nr. ${o.nr}', style: h1)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(color: const Color(0xFFFFE39A), borderRadius: BorderRadius.circular(12)),
                  child: Text(statusText[o.status] ?? o.status, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFF4A3200))),
                ),
              ]),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: mist, borderRadius: BorderRadius.circular(16)),
                child: Row(children: [
                  Expanded(
                    child: SelectableText('${o.name}\n${o.address}, ${o.city}\n${o.phone}\n${money(o.total)}'),
                  ),
                  IconButton.filled(
                    tooltip: 'Telefono klientin',
                    onPressed: o.phone.isEmpty ? null : () => launchUrl(Uri(scheme: 'tel', path: o.phone)),
                    style: IconButton.styleFrom(backgroundColor: navy, fixedSize: const Size(48, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                    icon: const Icon(Icons.phone, color: Colors.white),
                  ),
                ]),
              ),
              if (o.photos.isEmpty) const Padding(padding: EdgeInsets.only(top: 24), child: Text('Fotot e kësaj porosie janë fshirë.', style: TextStyle(color: muted))),
              for (final s in sizes)
                if (o.photos.any((p) => p.size == s)) ...[
                  const SizedBox(height: 22),
                  Row(children: [
                    Expanded(child: Text(s == 'A4' ? s : '$s cm', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
                    Text(fotoCount(o.sizes[s] ?? 0), style: const TextStyle(fontSize: 15, color: muted)),
                  ]),
                  const SizedBox(height: 10),
                  GridView.count(
                    crossAxisCount: 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      for (final p in o.photos.where((p) => p.size == s))
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Stack(fit: StackFit.expand, children: [
                            Image.network(p.url,
                                fit: BoxFit.cover,
                                cacheWidth: 260,
                                errorBuilder: (_, __, ___) => const ColoredBox(color: soft, child: Icon(Icons.broken_image_outlined, color: muted))),
                            if (p.copies > 1)
                              Align(
                                alignment: Alignment.bottomRight,
                                child: Container(
                                  margin: const EdgeInsets.all(4),
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(color: navy, borderRadius: BorderRadius.circular(8)),
                                  child: Text('×${p.copies}', style: const TextStyle(fontSize: 13, color: Colors.white)),
                                ),
                              ),
                          ]),
                        ),
                    ],
                  ),
                ],
            ]),
      bottomNavigationBar: o == null || o.status == 'delivered' || o.status == 'cancelled'
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(24, 14, 24, 16),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (busy != null)
                  PrimaryButton(busy!, onTap: null)
                else if (o.status == 'new')
                  PrimaryButton('Shkarko ${o.photos.length == 1 ? 'foton' : 'të ${o.photos.length} fotot'}', icon: Icons.download, onTap: _download)
                else if (o.status == 'printing') ...[
                  PrimaryButton('Paketa është gati', color: navy, onTap: () => _status('ready')),
                  TextButton(onPressed: _download, child: const Text('Shkarko përsëri fotot')),
                ] else if (o.status == 'ready')
                  PrimaryButton('Shëno si të dërguar', color: navy, onTap: () => _status('shipped'))
                else
                  PrimaryButton('U dorëzua', color: navy, onTap: () async {
                    if (await confirm(context, 'A u dorëzua porosia?', 'Fotot fshihen nga serveri që të mos zënë vend.', 'Po, u dorëzua')) await _status('delivered');
                  }),
              ]),
            ),
    );
  }
}
