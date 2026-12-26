import 'dart:math';

import 'package:flutter/material.dart';

import 'core.dart';

/// Animacioni që e sheh klienti për çdo status.
class StatusScene extends StatefulWidget {
  const StatusScene(this.status, {super.key, this.frame});
  final String status;

  /// Për pamje të palëvizshme në teste, nga 0 deri në 1.
  final double? frame;
  @override
  State<StatusScene> createState() => _StatusSceneState();
}

class _StatusSceneState extends State<StatusScene> with SingleTickerProviderStateMixin {
  static const _ms = {'new': 3600, 'printing': 3400, 'ready': 4200, 'shipped': 2400, 'delivered': 4200};
  static const _label = {
    'new': 'Fotot po vijnë te ne',
    'printing': 'Printeri po i printon fotot',
    'ready': 'Paketa po mbyllet',
    'shipped': 'Makina po e sjell paketën',
    'delivered': 'Paketa e hapur me fotot e tua',
  };
  late final c = AnimationController(vsync: this, duration: Duration(milliseconds: _ms[widget.status] ?? 3000));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Kush e ka ndalur lëvizjen në telefon sheh vizatimin e përfunduar.
    if (widget.frame != null || MediaQuery.disableAnimationsOf(context) || !_ms.containsKey(widget.status)) {
      c
        ..stop()
        ..value = widget.frame ?? 0.88;
    } else if (!c.isAnimating) {
      c.repeat();
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        image: true,
        label: _label[widget.status] ?? 'Porosia u mbyll',
        child: CustomPaint(size: Size.infinite, painter: ScenePainter(widget.status, c)),
      );
}

double _in(double t, double start, double len) => ((t - start) / len).clamp(0.0, 1.0);
double _out(double x) => 1 - pow(1 - x, 3).toDouble();
double _io(double x) => x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2;
double _back(double x) => 1 + 2.7 * pow(x - 1, 3) + 1.7 * pow(x - 1, 2);
double _mix(double a, double b, double k) => a + (b - a) * k;

class ScenePainter extends CustomPainter {
  ScenePainter(this.status, this.anim) : super(repaint: anim);
  final String status;
  final Animation<double> anim;

  static const _bg = {
    'new': Color(0xFFFBD9C6),
    'printing': Color(0xFFBFE0EE),
    'ready': Color(0xFFF6C65B),
    'shipped': Color(0xFFCDEBE3),
    'delivered': Color(0xFFFBD9C6),
  };
  static const _box = Color(0xFFD69A5C), _boxDark = Color(0xFFB87B40), _tape = Color(0xFFF3E3C8);

  Paint _p(Color c) => Paint()..color = c;
  Paint _s(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  RRect _r(double x, double y, double w, double h, double r) => RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r));

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, _p(_bg[status] ?? const Color(0xFFE3E6EC)));
    final k = max(size.width / 320, size.height / 220);
    canvas
      ..translate((size.width - 320 * k) / 2, (size.height - 220 * k) / 2)
      ..scale(k);
    final t = anim.value;
    switch (status) {
      case 'new':
        _arrive(canvas, t);
      case 'printing':
        _print(canvas, t);
      case 'ready':
        _pack(canvas, t);
      case 'shipped':
        _drive(canvas, t);
      case 'delivered':
        _open(canvas, t);
      default:
        canvas.drawCircle(const Offset(160, 110), 46, _p(const Color(0xFF7C869B)));
        canvas.drawLine(const Offset(143, 93), const Offset(177, 127), _s(Colors.white, 9));
        canvas.drawLine(const Offset(177, 93), const Offset(143, 127), _s(Colors.white, 9));
    }
  }

  /// Foto e vogël me kornizë të bardhë; [kind] zgjedh vizatimin.
  void _photo(Canvas c, double cx, double cy, double w, double h, double angle, int kind) {
    c
      ..save()
      ..translate(cx, cy)
      ..rotate(angle);
    c.drawRRect(_r(-w / 2 + 1, -h / 2 + 3, w, h, 3), _p(const Color(0x33000000)));
    c.drawRRect(_r(-w / 2, -h / 2, w, h, 3), _p(Colors.white));
    final r = Rect.fromLTWH(-w / 2 + 4, -h / 2 + 4, w - 8, h - 8);
    c
      ..clipRect(r)
      ..translate(r.left, r.top)
      ..scale(r.width / 100, r.height / 100);
    final (sky, sun, back, front) = const [
      (Color(0xFFBFE0EE), Color(0xFFFFF3D6), Color(0xFF4C7A8C), Color(0xFF234B57)),
      (Color(0xFFFFE9DC), orange, Color(0xFF8A5A83), Color(0xFF27517E)),
      (Color(0xFFF6E3B0), Color(0xFFFFFFFF), Color(0xFF7FA650), Color(0xFF2F6B4F)),
    ][kind % 3];
    c.drawRect(const Rect.fromLTWH(0, 0, 100, 100), _p(sky));
    // Dielli mbetet i rrumbullakët edhe kur fotoja është më e gjatë se e gjerë.
    final sr = min(r.width, r.height) * 0.12;
    c.drawOval(Rect.fromCenter(center: Offset(kind == 1 ? 40 : 72, 30), width: sr * 200 / r.width, height: sr * 200 / r.height), _p(sun));
    c.drawPath(Path()..addPolygon(const [Offset(0, 72), Offset(30, 34), Offset(52, 62), Offset(70, 46), Offset(100, 76), Offset(100, 100), Offset(0, 100)], true), _p(back));
    c.drawPath(
        Path()
          ..moveTo(0, 84)
          ..quadraticBezierTo(45, 62, 100, 86)
          ..lineTo(100, 100)
          ..lineTo(0, 100)
          ..close(),
        _p(front));
    c.restore();
  }

  void _logo(Canvas c, double cx, double cy, double w) {
    c
      ..save()
      ..translate(cx - w / 2, cy - w / 2)
      ..scale(w / 120);
    c.drawRRect(_r(4, 10, 112, 100, 26), _p(navy));
    c.drawRRect(_r(80, 20, 22, 10, 5), _p(orange));
    c.drawCircle(const Offset(60, 63), 30, _s(Colors.white, 8));
    c.drawCircle(const Offset(60, 63), 14, _p(orange));
    c.restore();
  }

  // 1. Fotot bien njëra mbi tjetrën dhe konfirmohen.
  void _arrive(Canvas c, double t) {
    final leave = _io(_in(t, 0.9, 0.1));
    c
      ..save()
      ..translate(0, -leave * 230);
    const at = [(118.0, 116.0, -0.2), (202.0, 114.0, 0.18), (160.0, 108.0, -0.03)];
    for (var i = 0; i < 3; i++) {
      final a = _back(_in(t, 0.04 + i * 0.13, 0.22));
      final (x, y, r) = at[i];
      _photo(c, x, _mix(-90, y, a), 88, 116, _mix(r + 0.7, r, a), i);
    }
    final k = _back(_in(t, 0.52, 0.14));
    if (k > 0) {
      c
        ..save()
        ..translate(212, 166)
        ..scale(max(0, k));
      c.drawCircle(Offset.zero, 25, _p(Colors.white));
      c.drawCircle(Offset.zero, 21, _p(accent));
      c.drawPath(
          Path()
            ..moveTo(-9, 1)
            ..lineTo(-3, 7)
            ..lineTo(9, -6),
          _s(Colors.white, 5));
      c.restore();
    }
    c.restore();
  }

  // 2. Printeri nxjerr një foto pas tjetrës.
  void _print(Canvas c, double t) {
    final busy = t < 0.72, shake = busy ? sin(t * 2 * pi * 22) * 0.7 : 0.0;
    final feed = _in(t, 0.02, 0.7), fall = _io(_in(t, 0.78, 0.2));
    c.drawOval(const Rect.fromLTWH(52, 184, 216, 16), _p(const Color(0x22000000)));
    // Letra që hyn nga lart.
    c.save();
    c.clipRect(const Rect.fromLTWH(0, 0, 320, 70));
    c.drawRRect(_r(112, 22 + feed * 44, 96, 80, 3), _p(Colors.white));
    c.drawRRect(_r(118, 14, 84, 80, 3), _s(const Color(0x33234B57), 2));
    c.restore();
    c
      ..save()
      ..translate(shake, 0);
    c.drawRRect(_r(62, 62, 196, 78, 18), _p(navy));
    c.drawRRect(_r(62, 62, 196, 22, 11), _p(const Color(0xFF24345C)));
    c.drawRRect(_r(82, 116, 156, 12, 6), _p(const Color(0xFF0A1226)));
    c.drawCircle(const Offset(236, 100), 5, _p(busy && (t * 12).floor().isEven ? orange : const Color(0xFF7FD8A4)));
    _logo(c, 88, 100, 22);
    c.restore();
    // Fotoja del nga çarja, pastaj bie poshtë.
    c.save();
    c.clipRect(const Rect.fromLTWH(0, 123, 320, 200));
    final step = (feed * 14).floor() / 14, y = _mix(74, 162, _mix(step, feed, 0.5));
    c.save();
    if (fall > 0) c.translate(0, fall * 110);
    _photo(c, 160, y, 116, 82, fall * 0.12, 0);
    c.restore();
    c.restore();
    if (busy) {
      final x = 160 + sin(t * 2 * pi * 5) * 52;
      c.drawRRect(_r(x - 13, 118, 26, 8, 4), _p(orange));
    }
  }

  void _boxFront(Canvas c, {double y = 104}) {
    c.drawOval(Rect.fromLTWH(78, y + 84, 164, 14), _p(const Color(0x26000000)));
    c.drawRRect(_r(90, y, 140, 90, 5), _p(_box));
    c.drawRect(Rect.fromLTWH(90, y, 140, 8), _p(_boxDark));
  }

  // 3. Fotot futen në kuti, kapakët mbyllen, vihet shiriti dhe vula.
  void _pack(Canvas c, double t) {
    final leave = _io(_in(t, 0.93, 0.07));
    c
      ..save()
      ..translate(leave * 330, 0);
    const y = 104.0;
    c.drawRect(const Rect.fromLTWH(94, y - 2, 132, 20), _p(const Color(0xFF8A5A2C)));
    for (var i = 0; i < 3; i++) {
      final d = _in(t, 0.03 + i * 0.1, 0.16);
      if (d > 0 && d < 1) _photo(c, 132 + i * 28, _mix(-60, 152, d * d), 62, 80, _mix(0.35 - i * 0.3, 0, d), i);
    }
    _boxFront(c, y: y);
    final close = _io(_in(t, 0.42, 0.18));
    for (final left in [true, false]) {
      final hinge = Offset(left ? 93 : 227, y + 1);
      final a = left ? _mix(-2.2, 0, close) : _mix(-pi + 2.2, -pi, close);
      c.drawLine(hinge, hinge + Offset(cos(a), sin(a)) * 66, _s(_boxDark, 9)..strokeCap = StrokeCap.butt);
    }
    final tape = _io(_in(t, 0.62, 0.12));
    if (tape > 0) {
      c.drawRect(Rect.fromLTWH(90, y - 5, 140 * tape, 10), _p(_tape));
      if (tape == 1) c.drawRect(const Rect.fromLTWH(212, y + 4, 18, 16), _p(_tape));
    }
    final s = _in(t, 0.77, 0.1);
    if (s > 0) {
      c
        ..save()
        ..translate(160, 154)
        ..scale(_mix(2.2, 1, _out(s)));
      _logo(c, 0, 0, 46);
      c.restore();
    }
    c.restore();
  }

  // 4. Pickup-i e sjell paketën.
  void _drive(Canvas c, double t) {
    // Kodrat dhe rruga lëvizin; cikli mbyllet pa kërcim.
    c.drawCircle(const Offset(258, 44), 17, _p(const Color(0xFFFFF3D6)));
    for (var i = -1; i < 3; i++) {
      final x = i * 160.0 - t * 160;
      c.drawOval(Rect.fromLTWH(x, 112, 190, 120), _p(const Color(0xFF8CC9B4)));
    }
    for (var i = -1; i < 5; i++) {
      final x = i * 80.0 - (t * 160) % 80;
      c.drawRect(Rect.fromLTWH(x + 38, 132, 5, 26), _p(const Color(0xFF5B3A22)));
      c.drawCircle(Offset(x + 40, 124), 15, _p(const Color(0xFF3E8864)));
    }
    c.drawRect(const Rect.fromLTWH(0, 156, 320, 80), _p(const Color(0xFF3B4663)));
    for (var i = -1; i < 7; i++) {
      c.drawRRect(_r(i * 64.0 - (t * 640) % 64, 190, 34, 6, 3), _p(const Color(0xFFF6C65B)));
    }
    final bump = sin(t * 2 * pi * 4) * 1.6;
    c.drawOval(const Rect.fromLTWH(62, 170, 200, 12), _p(const Color(0x44000000)));
    for (var i = 0; i < 3; i++) {
      final a = (t * 3 + i / 3) % 1;
      c.drawCircle(Offset(56 - a * 46, 162 - a * 16), 4 + a * 8, _p(Color.fromRGBO(255, 255, 255, 0.75 * (1 - a))));
    }
    c
      ..save()
      ..translate(0, bump);
    // Paketa në karroceri, me kërcim të vogël.
    c
      ..save()
      ..translate(0, -max(0.0, sin(t * 2 * pi * 4 + 0.9)) * 2.5);
    c.drawRRect(_r(84, 74, 66, 52, 4), _p(_box));
    c.drawRect(const Rect.fromLTWH(84, 74, 66, 7), _p(_tape));
    _logo(c, 117, 103, 26);
    c.restore();
    // Karroceria, kabina dhe hunda.
    c.drawPath(
        Path()
          ..moveTo(166, 120)
          ..lineTo(172, 88)
          ..quadraticBezierTo(174, 80, 183, 80)
          ..lineTo(208, 80)
          ..quadraticBezierTo(214, 80, 218, 87)
          ..lineTo(234, 116)
          ..lineTo(256, 120)
          ..quadraticBezierTo(265, 122, 265, 132)
          ..lineTo(265, 160)
          ..lineTo(64, 160)
          ..lineTo(64, 120)
          ..close(),
        _p(accent));
    c.drawRect(const Rect.fromLTWH(64, 116, 102, 8), _p(const Color(0xFF93290B)));
    c.drawPath(
        Path()..addPolygon(const [Offset(181, 90), Offset(207, 90), Offset(221, 116), Offset(177, 116)], true), _p(const Color(0xFFDDF1F8)));
    c.drawLine(const Offset(198, 90), const Offset(198, 116), _s(accent, 4));
    c.drawRRect(_r(184, 126, 14, 4, 2), _p(const Color(0xFF93290B)));
    c.drawRRect(_r(257, 130, 9, 11, 3), _p(const Color(0xFFFFE39A)));
    c.drawRRect(_r(60, 152, 210, 9, 4), _p(navy));
    c.restore();
    for (final x in [104.0, 228.0]) {
      c.drawCircle(Offset(x, 161), 19, _p(const Color(0xFF0A1226)));
      c.drawCircle(Offset(x, 161), 9, _p(const Color(0xFFC9D0DE)));
      c
        ..save()
        ..translate(x, 161)
        ..rotate(t * 2 * pi * 4);
      for (var i = 0; i < 4; i++) {
        c.rotate(pi / 2);
        c.drawLine(const Offset(2, 0), const Offset(8, 0), _s(const Color(0xFF4A5163), 2.4));
      }
      c.restore();
    }
  }

  // 5. Kutia hapet, dalin fotot dhe konfeti.
  void _open(Canvas c, double t) {
    final end = 1 - _io(_in(t, 0.92, 0.08));
    final rise = _back(_in(t, 0.16, 0.24)) * end, lid = _io(_in(t, 0.04, 0.14)) * end;
    const y = 124.0;
    const colors = [accent, navy, Color(0xFF2E8C86), Color(0xFFF6C65B)];
    for (var i = 0; i < 26; i++) {
      final a = _in(t, 0.22 + (i % 5) * 0.012, 0.62);
      if (a <= 0 || a >= 1) continue;
      final dx = sin(i * 12.9898) * 150, up = 90 + (i * 37 % 60);
      c
        ..save()
        ..translate(160 + dx * _out(a), y - up * 4 * a * (1 - a) + a * a * 70)
        ..rotate(a * 9 + i);
      c.drawRect(const Rect.fromLTWH(-4, -2.5, 8, 5), _p(colors[i % 4].withAlpha((255 * (1 - a * a)).round())));
      c.restore();
    }
    c.drawRect(const Rect.fromLTWH(94, y - 2, 132, 20), _p(const Color(0xFF8A5A2C)));
    const spread = [(-44.0, -0.28, 0), (44.0, 0.28, 1), (0.0, 0.0, 2)];
    final bob = sin(t * 2 * pi * 2) * 2 * end;
    if (rise > 0) {
      for (final (dx, r, i) in spread) {
        _photo(c, 160 + dx * rise, _mix(y + 46, y - 38 + dx.abs() * 0.18, rise) + bob, 66, 86, r * rise, i);
      }
    }
    _boxFront(c, y: y);
    for (final left in [true, false]) {
      final hinge = Offset(left ? 93 : 227, y + 1);
      final a = left ? _mix(0, -2.6, lid) : _mix(-pi, -pi + 2.6, lid);
      c.drawLine(hinge, hinge + Offset(cos(a), sin(a)) * _mix(66, 42, lid), _s(_boxDark, 9)..strokeCap = StrokeCap.butt);
    }
    _logo(c, 160, y + 50, 40);
  }

  @override
  bool shouldRepaint(ScenePainter old) => old.status != status;
}
