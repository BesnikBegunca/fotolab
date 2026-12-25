// Nxjerr pamjet për App Store nga aplikacioni i vërtetë.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotolab/client.dart';
import 'package:fotolab/core.dart';
import 'package:fotolab/main.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Foto të vizatuara, që pamjet të mos përmbajnë foto njerëzish.
Future<DraftPhoto> scene(int i, Color sky, Color sun, Color back, Color front) async {
  const w = 1800.0, h = 1350.0;
  final r = ui.PictureRecorder();
  final c = Canvas(r)..drawColor(sky, BlendMode.src);
  c.drawCircle(Offset(420 + i * 240, 420), 170, Paint()..color = sun);
  c.drawPath(
      Path()
        ..moveTo(0, 950)
        ..lineTo(500 + i * 60, 480)
        ..lineTo(900, 830)
        ..lineTo(1250, 600 + i * 30)
        ..lineTo(w, 1000)
        ..lineTo(w, h)
        ..lineTo(0, h),
      Paint()..color = back);
  c.drawPath(
      Path()
        ..moveTo(0, 1120)
        ..quadraticBezierTo(800, 860, w, 1130)
        ..lineTo(w, h)
        ..lineTo(0, h),
      Paint()..color = front);
  final img = await r.endRecording().toImage(w.toInt(), h.toInt());
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  final f = File('${Directory.systemTemp.path}/pamje_$i.png');
  await f.writeAsBytes(png!.buffer.asUint8List());
  return DraftPhoto(f.path, w.toInt(), h.toInt());
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('pamjet', (t) async {
    SharedPreferences.setMockInitialValues({});
    Api.prefs = await SharedPreferences.getInstance();
    Future<void> shot(String name) async {
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 250));
      }
      await binding.takeScreenshot(name);
    }

    await t.pumpWidget(const FotoLabApp(home: HomePage()));
    await t.runAsync(() => precacheImage(const AssetImage('assets/hero.png'), t.element(find.byType(HomePage))));
    await shot('1-fillimi');

    final photos = await t.runAsync(() async => [
          await scene(0, const Color(0xFFBFE0EE), const Color(0xFFFFF3D6), const Color(0xFF4C7A8C), const Color(0xFF234B57)),
          await scene(1, const Color(0xFFFBD9C6), const Color(0xFFE4572E), const Color(0xFF8A5A83), const Color(0xFF27517E)),
          await scene(2, const Color(0xFFF6E3B0), const Color(0xFFFFFFFF), const Color(0xFF7FA650), const Color(0xFF2F6B4F)),
          await scene(3, const Color(0xFF1F2C52), const Color(0xFFF6E7B4), const Color(0xFF41558C), const Color(0xFF14213D)),
        ]);
    photos![1].size = '13x18';
    photos[2].copies = 2;
    draft.change(() => draft.photos.addAll(photos));
    await t.tap(find.text('Zgjidh fotot'));
    await shot('2-fotot');

    await t.tap(find.text('Vazhdo'));
    await shot('3-adresa');
  });
}
