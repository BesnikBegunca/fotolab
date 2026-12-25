import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotolab/client.dart';
import 'package:fotolab/core.dart';
import 'package:fotolab/lab.dart';
import 'package:fotolab/main.dart';
import 'package:fotolab/render.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Api.prefs = await SharedPreferences.getInstance();
  });

  test('fotoja mbush letrën dhe zhvendoset brenda kufijve', () {
    final e = Edit(size: '10x15', copies: 1);
    const paper = Size(300, 200);
    expect(placePhoto(paper, 400, 400, e), const Rect.fromLTWH(0, -50, 300, 300));
    e.dy = 1;
    expect(placePhoto(paper, 400, 400, e).top, 0);
    e
      ..reset()
      ..whole = true;
    expect(placePhoto(paper, 400, 400, e), const Rect.fromLTWH(50, 0, 200, 200));
  });

  test('pa rregullime ngjyrat nuk ndryshojnë', () {
    final m = Edit(size: 'A4', copies: 1).matrix;
    const id = [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0];
    for (var i = 0; i < 20; i++) {
      expect(m[i], closeTo(id[i], 1e-9));
    }
  });

  test('paralajmërimi për foto të vogla', () {
    final p = DraftPhoto('x', 1200, 900);
    expect(p.low, isFalse);
    p.size = 'A4';
    expect(p.low, isTrue);
  });

  test('çmimet', () {
    final p = Prices({'10x15': 50, '13x18': null, '20x25': 200, 'A4': 250}, 200);
    expect(p.photos([('10x15', 3), ('A4', 1)]), 400);
    expect(p.photos([('13x18', 1)]), isNull);
    expect(parseCents('0,50'), 50);
    expect(parseCents('abc'), isNull);
    expect(money(null), 'Çmimi me telefon');
  });

  test('lloji i skedarit', () {
    expect(mimeOf(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47])), 'image/png');
    expect(mimeOf(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0])), 'image/jpeg');
  });

  testWidgets('fillimi hapet në ekran të vogël', (t) async {
    t.view.physicalSize = const Size(375, 667);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const FotoLabApp(home: HomePage()));
    expect(find.text('Zgjidh fotot'), findsOneWidget);
    await t.tap(find.text('Porositë e mia'));
    await t.pumpAndSettle();
    expect(find.text('Hyrja e dyqanit'), findsOneWidget);
    await t.tap(find.text('Hyrja e dyqanit'));
    await t.pumpAndSettle();
    expect(find.text('Hyr'), findsOneWidget);
    expect(find.textContaining('Face ID'), findsNothing);
  });
}
