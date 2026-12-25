import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as im;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'core.dart';

/// Rregullimet e një fotoje në laborator.
class Edit {
  Edit({required this.size, required this.copies});
  String size;
  int copies;
  double brightness = 1, contrast = 1, saturation = 1, zoom = 1;

  /// Pozicioni i fotos në letër, nga -1 deri në 1.
  double dx = 0, dy = 0;

  /// null = sipas formës së fotos.
  bool? landscape;
  bool whole = false, printed = false;

  void reset() {
    brightness = contrast = saturation = zoom = 1;
    dx = dy = 0;
    landscape = null;
    whole = false;
  }

  bool isLandscape(ui.Image img) => landscape ?? img.width > img.height;

  /// Raporti gjerësi/lartësi i letrës siç shihet në ekran.
  double aspect(ui.Image img) {
    final (s, l) = paperMm[size]!;
    return isLandscape(img) ? l / s : s / l;
  }

  List<double> get matrix {
    final k = brightness * contrast, o = 127.5 * (1 - contrast), s = saturation;
    const r = 0.213, g = 0.715, b = 0.072;
    return [
      (r + (1 - r) * s) * k, (g - g * s) * k, (b - b * s) * k, 0, o, //
      (r - r * s) * k, (g + (1 - g) * s) * k, (b - b * s) * k, 0, o, //
      (r - r * s) * k, (g - g * s) * k, (b + (1 - b) * s) * k, 0, o, //
      0, 0, 0, 1, 0,
    ];
  }
}

/// Ku bie fotoja në letër. E njëjta llogari për ekranin dhe për printerin.
Rect placePhoto(Size paper, double w, double h, Edit e) {
  final sx = paper.width / w, sy = paper.height / h;
  final scale = (e.whole ? min(sx, sy) : max(sx, sy)) * e.zoom;
  final fw = w * scale, fh = h * scale;
  final spareX = max(0.0, fw - paper.width) / 2, spareY = max(0.0, fh - paper.height) / 2;
  return Rect.fromLTWH((paper.width - fw) / 2 + e.dx * spareX, (paper.height - fh) / 2 + e.dy * spareY, fw, fh);
}

void paintPhoto(Canvas c, Size paper, ui.Image img, Edit e) {
  final w = img.width.toDouble(), h = img.height.toDouble();
  final dst = placePhoto(paper, w, h, e);
  c.save();
  c.clipRect(Offset.zero & paper);
  c.drawRect(Offset.zero & paper, Paint()..color = Colors.white);
  c.drawImageRect(
    img,
    Rect.fromLTWH(0, 0, w, h),
    dst,
    Paint()
      ..filterQuality = dst.width > w ? FilterQuality.high : FilterQuality.medium
      ..colorFilter = ColorFilter.matrix(e.matrix),
  );
  c.restore();
}

class PhotoPainter extends CustomPainter {
  PhotoPainter(this.img, this.edit);
  final ui.Image img;
  final Edit edit;
  @override
  void paint(Canvas canvas, Size size) => paintPhoto(canvas, size, img, edit);
  @override
  bool shouldRepaint(PhotoPainter old) => true;
}

Future<ui.Image> decode(Uint8List bytes, {int? maxSide}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) {
    if (maxSide == null || max(w, h) <= maxSide) return const ui.TargetImageSize();
    return w >= h ? ui.TargetImageSize(width: maxSide) : ui.TargetImageSize(height: maxSide);
  });
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

const printDpi = 300;

/// Përgatit PDF-në për printer. Letra hyn gjithmonë në këmbë,
/// prandaj fotot horizontale rrotullohen 90 gradë.
Future<Uint8List> printPdf(Uint8List bytes, Edit e) async {
  final img = await decode(bytes);
  final (sMm, lMm) = paperMm[e.size]!;
  final w = (sMm / 25.4 * printDpi).round(), h = (lMm / 25.4 * printDpi).round();
  final recorder = ui.PictureRecorder();
  final c = Canvas(recorder);
  if (e.isLandscape(img)) {
    c.translate(w.toDouble(), 0);
    c.rotate(pi / 2);
    paintPhoto(c, Size(h.toDouble(), w.toDouble()), img, e);
  } else {
    paintPhoto(c, Size(w.toDouble(), h.toDouble()), img, e);
  }
  final picture = recorder.endRecording();
  final out = await picture.toImage(w, h);
  final data = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
  img.dispose();
  out.dispose();
  picture.dispose();
  return compute(_buildPdf, (data!.buffer.asUint8List(), w, h, sMm, lMm, e.copies));
}

Future<Uint8List> _buildPdf((Uint8List, int, int, double, double, int) a) async {
  final (rgba, w, h, sMm, lMm, copies) = a;
  final jpg = im.encodeJpg(im.Image.fromBytes(width: w, height: h, bytes: rgba.buffer, numChannels: 4), quality: 97);
  final doc = pw.Document();
  final image = pw.MemoryImage(jpg);
  final format = PdfPageFormat(sMm * PdfPageFormat.mm, lMm * PdfPageFormat.mm);
  for (var i = 0; i < copies; i++) {
    doc.addPage(pw.Page(pageFormat: format, margin: pw.EdgeInsets.zero, build: (_) => pw.Image(image, fit: pw.BoxFit.fill, width: format.width, height: format.height)));
  }
  return doc.save();
}
