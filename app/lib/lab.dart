import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import 'core.dart';
import 'orders_table.dart';
import 'render.dart';
import 'shop.dart';

/// Fotot e porosisë së hapur ruhen përkohësisht në disk, jo në memorie.
final cacheDir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}fotolab_ks');

Future<void> clearCache() async {
  try {
    if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
  } on FileSystemException {
    // Skedar në përdorim; fshihet herën tjetër.
  }
}

Future<Uint8List> photoBytes(RemotePhoto p) async {
  final f = File('${cacheDir.path}${Platform.pathSeparator}${p.id}.${p.ext}');
  if (await f.exists()) return f.readAsBytes();
  final bytes = Uint8List.fromList(await Api.download(p.url));
  await cacheDir.create(recursive: true);
  final part = File('${f.path}.${DateTime.now().microsecondsSinceEpoch}');
  await part.writeAsBytes(bytes);
  await part.rename(f.path);
  return bytes;
}

String orderFolder(int nr) {
  final s = Platform.pathSeparator;
  final home = Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'] ?? Directory.systemTemp.path;
  return '$home${s}Pictures${s}FotoLab$s$nr';
}

/// p.sh. 02_3kopje.jpg, që numri i kopjeve të shihet në dosje.
String photoFileName(int index, int copies, String ext) =>
    '${'${index + 1}'.padLeft(2, '0')}${copies > 1 ? '_${copies}kopje' : ''}.$ext';

class LabGate extends StatefulWidget {
  const LabGate({super.key});
  @override
  State<LabGate> createState() => _LabGateState();
}

class _LabGateState extends State<LabGate> {
  @override
  void initState() {
    super.initState();
    clearCache();
  }

  @override
  Widget build(BuildContext context) => Api.adminToken == null
      ? LoginPage(onDone: () => setState(() {}))
      : LabPage(onLogout: () => setState(() {}));
}

class LabPage extends StatefulWidget {
  const LabPage({super.key, required this.onLogout});
  final VoidCallback onLogout;
  @override
  State<LabPage> createState() => _LabPageState();
}

class _LabPageState extends State<LabPage> {
  List<Order> orders = [];
  String tab = 'new';
  Order? order;
  final edits = <String, Edit>{};
  final thumbs = <String, ui.Image>{};
  int index = 0;
  ui.Image? preview;
  int previewJob = 0;
  String? error;
  bool busy = false, table = true, loaded = false;
  final downloading = <int, String>{};
  Timer? timer;

  RemotePhoto? get photo => order == null || order!.photos.isEmpty ? null : order!.photos[index];

  @override
  void initState() {
    super.initState();
    _load();
    timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void dispose() {
    timer?.cancel();
    _dropImages();
    super.dispose();
  }

  void _dropImages() {
    for (final t in thumbs.values) {
      t.dispose();
    }
    thumbs.clear();
    preview?.dispose();
    preview = null;
  }

  Future<void> _load() async {
    try {
      final o = await Api.orders();
      if (mounted) setState(() {
          orders = o;
          loaded = true;
          error = null;
        });
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.status == 401) return widget.onLogout();
      setState(() => error = e.message);
    }
  }

  Future<void> _open(int nr) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final o = await Api.order(nr);
      if (!mounted) return;
      if (order?.nr != nr) {
        await clearCache();
        edits.clear();
      }
      if (!mounted) return;
      setState(() {
        _dropImages();
        order = o;
        index = 0;
        for (final p in o.photos) {
          edits.putIfAbsent(p.id, () => Edit(size: p.size, copies: p.copies));
        }
      });
      unawaited(_showPreview());
      unawaited(_loadThumbs(o));
    } on ApiError catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _loadThumbs(Order o) async {
    for (final p in o.photos) {
      try {
        final img = await decode(await photoBytes(p), maxSide: 240);
        if (!mounted || !identical(order, o)) return img.dispose();
        setState(() => thumbs[p.id] = img);
      } on Exception {
        continue; // Paraqitja e madhe e tregon gabimin kur hapet fotoja.
      }
    }
  }

  Future<void> _showPreview() async {
    final p = photo, job = ++previewJob;
    if (p == null) return;
    try {
      final img = await decode(await photoBytes(p), maxSide: 1600);
      if (!mounted || job != previewJob) return img.dispose();
      setState(() {
        preview?.dispose();
        preview = img;
      });
    } on Exception catch (e) {
      if (mounted && job == previewJob) toast(context, e is ApiError ? e : 'Kjo foto nuk hapet.');
    }
  }

  void _pick(int i) {
    setState(() {
      index = i;
      preview?.dispose();
      preview = null;
    });
    _showPreview();
  }

  Future<void> _print(List<RemotePhoto> photos) async {
    final o = order!;
    final done = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PrintDialog(
        photos: photos,
        edits: edits,
        onStart: () async {
          if (o.status != 'new') return;
          await Api.setStatus(o.nr, 'printing');
          o.status = 'printing';
        },
      ),
    );
    if (!mounted) return;
    setState(() {});
    if (done == true && o.photos.every((p) => edits[p.id]!.printed)) {
      if (await confirm(context, 'Porosia ${o.nr} u printua', 'Kontrollo fotot. A është gati paketa?', 'Paketa është gati')) {
        await _status('ready');
        return;
      }
    }
    await _load();
  }

  Future<void> _status(String s) async {
    try {
      await Api.setStatus(order!.nr, s);
      if (!mounted) return;
      setState(() {
        _dropImages();
        order = null;
      });
      await clearCache();
      await _load();
    } on ApiError catch (e) {
      if (mounted) toast(context, e);
    }
  }

  /// Ndërron statusin nga tabela. Klienti e sheh në telefon brenda pak sekondash.
  Future<void> _change(Order o, String s) async {
    if (s == o.status) return;
    if (s == 'delivered' &&
        !await confirm(context, 'A e pranoi klienti porosinë ${o.nr}?', 'Fotot fshihen nga serveri që të mos zënë vend.', 'Po, e pranoi')) {
      return;
    }
    if (!mounted) return;
    if (s == 'cancelled' && !await confirm(context, 'Ta anulojmë porosinë ${o.nr}?', 'Fotot fshihen dhe nuk kthehen më.', 'Anuloje')) return;
    final before = o.status;
    setState(() => o.status = s);
    try {
      await Api.setStatus(o.nr, s);
      if (!mounted) return;
      if (order?.nr == o.nr) {
        final gone = s == 'delivered' || s == 'cancelled';
        setState(() {
          order!.status = s;
          if (gone) {
            _dropImages();
            order = null;
          }
        });
        if (gone) await clearCache();
      }
      await _load();
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => o.status = before);
      toast(context, e);
    }
  }

  /// Shkarkon fotot te Pictures/FotoLab/<porosia>/<madhësia> dhe e hap dosjen.
  Future<void> _download(Order row) async {
    if (downloading.containsKey(row.nr)) return;
    setState(() => downloading[row.nr] = 'Po shkarkohet');
    try {
      final o = await Api.order(row.nr);
      final dir = Directory(orderFolder(row.nr));
      for (final (i, p) in o.photos.indexed) {
        if (!mounted) return;
        setState(() => downloading[row.nr] = '${i + 1} nga ${o.photos.length}');
        final sub = Directory('${dir.path}${Platform.pathSeparator}${p.size}');
        await sub.create(recursive: true);
        await File('${sub.path}${Platform.pathSeparator}${photoFileName(i, p.copies, p.ext)}').writeAsBytes(await Api.download(p.url));
      }
      if (!mounted) return;
      toast(context, 'Fotot janë te ${dir.path}');
      await Process.start(Platform.isWindows ? 'explorer.exe' : 'open', [dir.path], mode: ProcessStartMode.detached);
    } on ApiError catch (e) {
      if (mounted) toast(context, e);
    } on IOException {
      if (mounted) toast(context, 'Fotot nuk u ruajtën. Kontrollo hapësirën në disk.');
    } finally {
      if (mounted) setState(() => downloading.remove(row.nr));
    }
  }

  Widget _tab(String label, bool isTable) => Semantics(
        selected: table == isTable,
        child: TextButton(
          onPressed: () => setState(() => table = isTable),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            backgroundColor: table == isTable ? Colors.white : Colors.transparent,
            foregroundColor: table == isTable ? navy : Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: Text(label, style: const TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w600)),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(children: [
          Container(
            height: 64,
            color: navy,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(children: [
              Image.asset('assets/logo_light.png', width: 34, excludeFromSemantics: true),
              const SizedBox(width: 10),
              Text('FotoLab KS', style: h1.copyWith(fontSize: 21, color: Colors.white)),
              const SizedBox(width: 32),
              _tab('Porositë', true),
              const SizedBox(width: 6),
              _tab('Laboratori', false),
              const Spacer(),
              for (final (label, icon, tap) in [
                ('Çmimet', Icons.sell_outlined, () => showDialog<void>(context: context, builder: (_) => const PricesDialog())),
                ('Printeri', Icons.print_outlined, () => showDialog<void>(context: context, builder: (_) => const PrintersDialog())),
                ('Dil', Icons.logout, () async {
                  await Api.logout();
                  await clearCache();
                  widget.onLogout();
                }),
              ])
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: TextButton.icon(
                    onPressed: tap,
                    icon: Icon(icon, size: 20),
                    label: Text(label),
                    style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(0, 44)),
                  ),
                ),
            ]),
          ),
          Expanded(
            child: table
                ? OrdersTable(
                    orders: orders,
                    loading: !loaded && error == null,
                    error: error,
                    downloading: downloading,
                    onStatus: _change,
                    onDownload: _download,
                    onOpen: (o) {
                      setState(() {
                        table = false;
                        tab = o.status;
                      });
                      _open(o.nr);
                    },
                  )
                : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _orderList(),
                    Expanded(child: _center()),
                    if (order != null) _panel(),
                  ]),
          ),
        ]),
      );

  Widget _orderList() {
    final rows = orders.where((o) => o.status == tab).toList();
    return Container(
      width: 340,
      decoration: const BoxDecoration(border: Border(right: BorderSide(color: line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.all(12), child: StatusTabs(value: tab, orders: orders, onChanged: (v) => setState(() => tab = v))),
        if (error != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(error!, style: const TextStyle(color: accent))),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('Nuk ka porosi këtu.', style: TextStyle(color: muted)))
              : ListView(padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                  for (final o in rows)
                    Material(
                      color: Colors.transparent,
                      child: ListTile(
                        selected: o.nr == order?.nr,
                        selectedTileColor: const Color(0xFFE3E8F3),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        title: Text('Nr. ${o.nr}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: navy)),
                        subtitle: Text('${o.city}, ${fotoCount(o.count)}', style: const TextStyle(fontSize: 15, color: muted)),
                        onTap: () => _open(o.nr),
                      ),
                    ),
                ]),
        ),
      ]),
    );
  }

  Widget _center() {
    final p = photo;
    if (p == null) {
      return const ColoredBox(
          color: Color(0xFFE6EAF2), child: Center(child: Text('Zgjidh një porosi majtas.', style: TextStyle(fontSize: 18, color: muted))));
    }
    final e = edits[p.id]!, img = preview;
    return Column(children: [
      Expanded(
        child: Container(
          color: const Color(0xFFE6EAF2),
          padding: const EdgeInsets.fromLTRB(32, 32, 32, 16),
          child: Column(children: [
            Expanded(
              child: img == null
                  ? const Center(child: CircularProgressIndicator())
                  : Center(
                      child: AspectRatio(
                        aspectRatio: e.aspect(img),
                        child: LayoutBuilder(
                          builder: (_, box) => MouseRegion(
                            cursor: SystemMouseCursors.move,
                            child: GestureDetector(
                              onPanUpdate: (d) => setState(() {
                                final r = placePhoto(box.biggest, img.width.toDouble(), img.height.toDouble(), e);
                                final sx = (r.width - box.maxWidth) / 2, sy = (r.height - box.maxHeight) / 2;
                                if (sx > 0.5) e.dx = (e.dx + d.delta.dx / sx).clamp(-1, 1).toDouble();
                                if (sy > 0.5) e.dy = (e.dy + d.delta.dy / sy).clamp(-1, 1).toDouble();
                              }),
                              child: DecoratedBox(
                                decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x3814213D), blurRadius: 28, offset: Offset(0, 10))]),
                                child: CustomPaint(size: box.biggest, painter: PhotoPainter(img, e)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 16),
            Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
              SoftButton('Rrotullo letrën', height: 44, color: Colors.white, onTap: img == null ? null : () => setState(() => e.landscape = !e.isLandscape(img))),
              SoftButton(e.whole ? 'Mbush letrën' : 'Shfaq foton e plotë', height: 44, color: Colors.white, onTap: () => setState(() => e.whole = !e.whole)),
              Container(
                height: 44,
                width: 270,
                padding: const EdgeInsets.only(left: 18),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  const Text('Zmadho', style: TextStyle(fontWeight: FontWeight.w600)),
                  Expanded(child: Slider(value: e.zoom, min: 1, max: 3, onChanged: (v) => setState(() => e.zoom = v))),
                ]),
              ),
            ]),
          ]),
        ),
      ),
      SizedBox(
        height: 128,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          itemCount: order!.photos.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (_, i) {
            final x = order!.photos[i], ed = edits[x.id]!, t = thumbs[x.id];
            return Semantics(
              button: true,
              selected: i == index,
              label: 'Fotoja ${i + 1}',
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _pick(i),
                child: Container(
                  width: 104,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(border: Border.all(color: i == index ? accent : Colors.transparent, width: 3), borderRadius: BorderRadius.circular(14)),
                  child: Column(children: [
                    Expanded(
                      child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: t == null ? const ColoredBox(color: soft, child: SizedBox.expand()) : SizedBox.expand(child: RawImage(image: t, fit: BoxFit.cover))),
                    ),
                    const SizedBox(height: 4),
                    Text(ed.printed ? 'Printuar' : ed.copies > 1 ? '${ed.size} ×${ed.copies}' : ed.size, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                  ]),
                ),
              ),
            );
          },
        ),
      ),
    ]);
  }

  Widget _slider(String label, double value, ValueChanged<double> set) {
    final v = ((value - 1) * 100).round();
    return Column(children: [
      Row(children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
        Text(v > 0 ? '+$v' : '$v', style: const TextStyle(fontSize: 15, color: muted)),
      ]),
      Slider(value: value, min: 0.5, max: 1.5, label: label, onChanged: (x) => setState(() => set(x)), padding: const EdgeInsets.symmetric(vertical: 10)),
    ]);
  }

  Widget _panel() {
    final o = order!, p = photo, e = p == null ? null : edits[p.id]!;
    return Container(
      width: 320,
      decoration: const BoxDecoration(border: Border(left: BorderSide(color: line))),
      child: Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 20, 24, 12), children: [
            Text('Nr. ${o.nr}', style: h1.copyWith(fontSize: 28)),
            const SizedBox(height: 6),
            SelectableText('${o.name}, ${o.phone}\n${o.address}, ${o.city}\n${money(o.total)}', style: const TextStyle(fontSize: 15, color: muted, height: 1.45)),
            if (e != null) ...[
              const SizedBox(height: 18),
              const Text('Madhësia', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              SizeDropdown(value: e.size, onChanged: (v) => setState(() {
                e.size = v;
                e.printed = false;
              })),
              const SizedBox(height: 14),
              const Text('Kopje', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Stepper99(value: e.copies, onChanged: (v) => setState(() => e.copies = v)),
              const SizedBox(height: 18),
              _slider('Ndriçimi', e.brightness, (v) => e.brightness = v),
              _slider('Kontrasti', e.contrast, (v) => e.contrast = v),
              _slider('Ngjyrat', e.saturation, (v) => e.saturation = v),
              const SizedBox(height: 6),
              SoftButton('Kthe origjinalin', height: 44, onTap: () => setState(e.reset)),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (p != null && o.status != 'shipped') PrimaryButton('Printo porosinë', onTap: () => _print(o.photos)),
            if (p != null) ...[const SizedBox(height: 10), SoftButton('Vetëm këtë foto', onTap: () => _print([p]))],
            if (o.status == 'printing') TextButton(onPressed: () => _status('ready'), child: const Text('Paketa është gati')),
            if (o.status == 'ready') TextButton(onPressed: () => _status('shipped'), child: const Text('Shëno si të dërguar')),
            if (o.status == 'shipped') ...[
              const SizedBox(height: 10),
              PrimaryButton('U dorëzua', color: navy, onTap: () async {
                if (await confirm(context, 'A u dorëzua porosia?', 'Fotot fshihen nga serveri që të mos zënë vend.', 'Po, u dorëzua')) await _status('delivered');
              }),
            ],
          ]),
        ),
      ]),
    );
  }
}

// ---------- Printimi ----------
class PrintDialog extends StatefulWidget {
  const PrintDialog({super.key, required this.photos, required this.edits, required this.onStart});
  final List<RemotePhoto> photos;
  final Map<String, Edit> edits;
  final Future<void> Function() onStart;
  @override
  State<PrintDialog> createState() => _PrintDialogState();
}

enum _Stage { paper, sending, done }

class _PrintDialogState extends State<PrintDialog> {
  late final groups = [
    for (final s in sizes)
      if (widget.photos.any((p) => widget.edits[p.id]!.size == s)) (s, widget.photos.where((p) => widget.edits[p.id]!.size == s).toList())
  ];
  int g = 0, at = 0;
  _Stage stage = _Stage.paper;
  bool stop = false;
  String? error;

  Future<void> _run() async {
    final (size, photos) = groups[g];
    setState(() {
      stage = _Stage.sending;
      stop = false;
      error = null;
    });
    try {
      final printer = await printerFor(size);
      if (printer == null) throw ApiError(0, 'Nuk u gjet asnjë printer. Lidhe dhe provo përsëri.');
      await widget.onStart();
      // Pas një gabimi vazhdon nga fotoja që mbeti, pa i printuar dy herë të tjerat.
      while (at < photos.length) {
        if (stop) break;
        final p = photos[at], e = widget.edits[p.id]!;
        final pdf = await printPdf(await photoBytes(p), e);
        if (stop) break;
        final (s, l) = paperMm[size]!;
        final ok = await Printing.directPrintPdf(
          printer: printer,
          name: 'FotoLab $size ${p.id.substring(0, 6)}',
          format: PdfPageFormat(s * PdfPageFormat.mm, l * PdfPageFormat.mm),
          // Letra glossy dhe "pa korniza" merren nga cilësimet e printerit në Windows.
          usePrinterSettings: true,
          onLayout: (_) => pdf,
        );
        if (!ok) throw ApiError(0, 'Printeri nuk e pranoi foton. Kontrolloje dhe provo përsëri.');
        e.printed = true;
        if (mounted) setState(() => at++);
      }
      if (!mounted) return;
      setState(() {
        if (stop) {
          stage = _Stage.paper;
        } else if (g + 1 < groups.length) {
          g++;
          at = 0;
          stage = _Stage.paper;
        } else {
          stage = _Stage.done;
        }
      });
    } on Exception catch (e) {
      if (mounted) setState(() {
          stage = _Stage.paper;
          error = e is ApiError ? e.message : 'Printimi dështoi. Provo përsëri.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final (size, photos) = groups[g];
    final sheets = photos.skip(at).fold(0, (a, p) => a + widget.edits[p.id]!.copies);
    final (title, text) = switch (stage) {
      _Stage.paper => (
          'Fut letrën $size',
          '${g > 0 && at == 0 ? 'Prit derisa printeri ta mbarojë ${groups[g - 1].$1}. Pastaj fut ' : 'Duhen '}$sheets fletë glossy, me anën e shndritshme përpara.'
        ),
      _Stage.sending => ('Po dërgohet ${at + 1 > photos.length ? photos.length : at + 1} nga ${photos.length}', 'Madhësia $size.'),
      _Stage.done => ('U dërguan te printeri', 'Kontrollo fotot kur të dalin. Nëse njëra doli keq, zgjidhe dhe printo vetëm atë.'),
    };
    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Container(
          width: 480,
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, children: [
              for (final (i, (s, _)) in groups.indexed)
                Builder(builder: (_) {
                  final past = i < g || stage == _Stage.done, now = i == g && !past;
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(color: now ? navy : past ? const Color(0xFFD3EFE0) : soft, borderRadius: BorderRadius.circular(10)),
                    child: Text(past ? '$s u krye' : s,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: now ? Colors.white : past ? const Color(0xFF11492F) : muted)),
                  );
                }),
            ]),
            const SizedBox(height: 22),
            Text(title, style: h1.copyWith(fontSize: 30)),
            const SizedBox(height: 10),
            Text(text, style: const TextStyle(color: muted, height: 1.5)),
            if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: accent, fontWeight: FontWeight.w600))),
            if (stage == _Stage.sending)
              Padding(
                  padding: const EdgeInsets.only(top: 22),
                  child: LinearProgressIndicator(value: at / photos.length, minHeight: 12, borderRadius: BorderRadius.circular(6), backgroundColor: soft)),
            const SizedBox(height: 22),
            switch (stage) {
              _Stage.paper => Row(children: [
                  Expanded(child: PrimaryButton('Printo', onTap: _run)),
                  const SizedBox(width: 10),
                  SoftButton('Anulo', height: 60, onTap: () => Navigator.pop(context, false)),
                ]),
              _Stage.sending => SoftButton(stop ? 'Po ndalet' : 'Ndalo', height: 56, onTap: stop ? null : () => setState(() => stop = true)),
              _Stage.done => PrimaryButton('Në rregull', onTap: () => Navigator.pop(context, true)),
            },
          ]),
        ),
      ),
    );
  }
}

/// Printeri i zgjedhur për këtë madhësi, përndryshe ai i parazgjedhur.
Future<Printer?> printerFor(String size) async {
  final all = await Printing.listPrinters();
  if (all.isEmpty) return null;
  final saved = Api.prefs.getString('printer_$size');
  if (saved != null) {
    for (final p in all) {
      if (p.url == saved) return p;
    }
    throw ApiError(0, 'Printeri i zgjedhur për $size nuk u gjet. Zgjidhe përsëri te "Printeri".');
  }
  return all.firstWhere((p) => p.isDefault, orElse: () => all.first);
}

class PrintersDialog extends StatefulWidget {
  const PrintersDialog({super.key});
  @override
  State<PrintersDialog> createState() => _PrintersDialogState();
}

class _PrintersDialogState extends State<PrintersDialog> {
  List<Printer>? all;

  @override
  void initState() {
    super.initState();
    Printing.listPrinters().then((p) {
      if (mounted) setState(() => all = p);
    }, onError: (_) {
      if (mounted) setState(() => all = []);
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Printeri për secilën madhësi'),
        content: SizedBox(
          width: 520,
          child: all == null
              ? const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()))
              : all!.isEmpty
                  ? const Text('Nuk u gjet asnjë printer në këtë kompjuter.')
                  : Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text('Në Windows shtoje printerin nga një herë për secilën madhësi dhe te secili cakto letrën, "Glossy" dhe "Borderless". Pastaj lidhi këtu.'),
                      const SizedBox(height: 16),
                      for (final s in sizes)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(children: [
                            SizedBox(width: 70, child: Text(s, style: const TextStyle(fontWeight: FontWeight.w600))),
                            Expanded(
                              child: DropdownButton<String>(
                                isExpanded: true,
                                value: all!.any((p) => p.url == Api.prefs.getString('printer_$s')) ? Api.prefs.getString('printer_$s') : '',
                                items: [
                                  const DropdownMenuItem(value: '', child: Text('Printeri i parazgjedhur')),
                                  for (final p in all!) DropdownMenuItem(value: p.url, child: Text(p.name, overflow: TextOverflow.ellipsis)),
                                ],
                                onChanged: (v) async {
                                  if (v == null || v.isEmpty) {
                                    await Api.prefs.remove('printer_$s');
                                  } else {
                                    await Api.prefs.setString('printer_$s', v);
                                  }
                                  if (mounted) setState(() {});
                                },
                              ),
                            ),
                          ]),
                        ),
                    ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Mbyll'))],
      );
}

// ---------- Çmimet ----------
class PricesDialog extends StatefulWidget {
  const PricesDialog({super.key});
  @override
  State<PricesDialog> createState() => _PricesDialogState();
}

int? parseCents(String t) {
  final v = double.tryParse(t.trim().replaceAll(',', '.'));
  return v == null || v < 0 || v > 1000 ? null : (v * 100).round();
}

class _PricesDialogState extends State<PricesDialog> {
  final fields = {for (final k in [...sizes, 'delivery']) k: TextEditingController()};
  bool ready = false;
  String? error;

  @override
  void initState() {
    super.initState();
    Api.prices().then((p) {
      if (!mounted) return;
      for (final e in fields.entries) {
        final v = e.key == 'delivery' ? p.delivery : p.sizes[e.key];
        e.value.text = v == null ? '' : (v / 100).toStringAsFixed(2);
      }
      setState(() => ready = true);
    }, onError: (Object e) {
      if (mounted) setState(() => error = '$e');
    });
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    for (final c in fields.values) {
      if (c.text.trim().isNotEmpty && parseCents(c.text) == null) return setState(() => error = 'Shkruaj çmimin si 0,50.');
    }
    try {
      await Api.send('PUT', '/admin/prices', admin: true, body: {
        'sizes': {for (final s in sizes) s: parseCents(fields[s]!.text)},
        'delivery': parseCents(fields['delivery']!.text),
      });
      if (mounted) Navigator.pop(context);
    } on ApiError catch (e) {
      if (mounted) setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Çmimet'),
        content: SizedBox(
          width: 360,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final e in fields.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(children: [
                  Expanded(child: Text(e.key == 'delivery' ? 'Dërgesa' : e.key, style: const TextStyle(fontWeight: FontWeight.w600))),
                  SizedBox(
                      width: 150,
                      child: TextField(controller: e.value, enabled: ready, textAlign: TextAlign.right, decoration: const InputDecoration(suffixText: ' €', isDense: true))),
                ]),
              ),
            const Text('Nëse e lë bosh, klientit i shkruan "Çmimi me telefon".', style: TextStyle(fontSize: 14, color: muted)),
            if (error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error!, style: const TextStyle(color: accent))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Anulo')),
          FilledButton(onPressed: ready ? _save : null, child: const Text('Ruaj')),
        ],
      );
}
