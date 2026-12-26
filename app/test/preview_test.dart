// Vizaton ekranet me shkronjat e vërteta dhe i ruan te build/pamje, për kontroll me sy.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotolab/client.dart';
import 'package:fotolab/core.dart';
import 'package:fotolab/lab.dart';
import 'package:fotolab/orders_table.dart';
import 'package:fotolab/scenes.dart';

Order order(int nr, String status, Map<String, int> s, {int? total, bool purged = false}) => Order.fromJson({
      'nr': nr, 'status': status, 'name': 'Klient Prove', 'phone': '04X XXX XXX', 'city': 'Prishtinë', 'address': 'Rruga dhe numri',
      'total': total, 'sizes': s, 'created': 1798200000 + nr, 'purged': purged, //
    });

void main() {
  setUpAll(() async {
    for (final (family, files) in [
      ('Inter', ['Inter-400', 'Inter-500', 'Inter-600']),
      ('SpaceGrotesk', ['SpaceGrotesk-700']),
    ]) {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(File('fonts/$f.ttf').readAsBytes().then((b) => ByteData.sublistView(b)));
      }
      await l.load();
    }
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(icons.readAsBytes().then((b) => ByteData.sublistView(b)))).load();
    }
  });

  final key = GlobalKey();
  Future<void> shot(WidgetTester t, String name, Size size, Widget child) async {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(debugShowCheckedModeBanner: false, theme: theme(), home: child)));
    await t.pump(const Duration(milliseconds: 900));
    await t.runAsync(() async {
      final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      final f = File('build/pamje/$name.png');
      await f.create(recursive: true);
      await f.writeAsBytes(png!.buffer.asUint8List());
    });
    expect(t.takeException(), isNull);
  }

  final orders = [
    order(1006, 'new', {'10x15': 4, '13x18': 1, 'A4': 1}, total: 850),
    order(1005, 'printing', {'10x15': 24}, total: 1400),
    order(1004, 'ready', {'A4': 2}),
    order(1003, 'shipped', {'13x18': 12}, total: 1160),
    order(1002, 'delivered', {'10x15': 8}, total: 600, purged: true),
  ];
  String? changed;
  OrdersTable table() => OrdersTable(orders: orders, onStatus: (o, s) => changed = '${o.nr} $s', onDownload: (_) {}, onOpen: (_) {});

  testWidgets('tabela e porosive', (t) async {
    await shot(t, 'tabela', const Size(1440, 800), Scaffold(body: table()));
    expect(find.text('1002'), findsNothing);
    await t.tap(find.text('E re'));
    await t.pumpAndSettle();
    await t.tap(find.text('Po printohet').last);
    await t.pumpAndSettle();
    expect(changed, '1006 printing');
    await t.enterText(find.byType(TextField), '1002');
    await t.pump();
    expect(find.text('1002'), findsWidgets);
    expect(find.text('Fotot u fshinë'), findsOneWidget);
  });

  testWidgets('tabela në dritare të vogël', (t) async => shot(t, 'tabela-e-vogel', const Size(1120, 700), Scaffold(body: table())));

  testWidgets('statusi te klienti', (t) async {
    for (final s in ['new', 'printing', 'ready', 'shipped', 'delivered', 'cancelled']) {
      await shot(t, 'klienti-$s', const Size(390, 844), StatusView(nr: 1006, status: s, count: 6, total: 850, onHome: () {}, onReceived: () {}));
    }
    await shot(t, 'klienti-i-vogel', const Size(375, 667), StatusView(nr: 1006, status: 'shipped', count: 6, total: 850, onHome: () {}, onReceived: () {}));
    expect(find.text('E mora porosinë'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('kuadrot e animacioneve', (t) async {
    const all = ['new', 'printing', 'ready', 'shipped', 'delivered'], frames = [0.02, 0.2, 0.36, 0.5, 0.68, 0.86, 0.97];
    await shot(
        t,
        'animacionet',
        Size(frames.length * 330, all.length * 230),
        Column(children: [
          for (final s in all)
            Row(children: [for (final f in frames) Padding(padding: const EdgeInsets.all(5), child: SizedBox(width: 320, height: 220, child: StatusScene(s, frame: f)))]),
        ]));
  });

  test('emrat e skedarëve', () {
    expect(photoFileName(0, 1, 'jpg'), '01.jpg');
    expect(photoFileName(11, 3, 'png'), '12_3kopje.png');
    expect(orderFolder(1006), endsWith('1006'));
  });
}
