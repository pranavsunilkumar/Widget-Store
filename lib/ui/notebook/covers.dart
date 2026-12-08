import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Built-in notebook covers: 20 original illustrations drawn in code, so they
/// have no licence to track, add nothing to the app size, and work offline.
///
/// Each motif is drawn in a unit square (0..1) and scaled into the cover.
typedef _Motif = void Function(Canvas c, Paint line, Paint fill, Paint thin);

class CoverArt {
  const CoverArt(this.id, this.label, this.top, this.bottom, this._motif);

  final String id;
  final String label;
  final Color top;
  final Color bottom;
  final _Motif _motif;

  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [top, bottom])
            .createShader(rect),
    );
    final m = math.min(size.height * 0.82, size.width * 0.6);
    final center = Offset(size.width * 0.68, size.height * 0.46);
    Paint stroke(double w, double alpha) => Paint()
      ..color = Colors.white.withValues(alpha: alpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    canvas.translate(center.dx - m / 2, center.dy - m / 2);
    canvas.scale(m);
    _motif(canvas, stroke(0.035, 0.9), Paint()..color = Colors.white.withValues(alpha: 0.2), stroke(0.018, 0.7));
    canvas.restore();
  }
}

class CoverPainter extends CustomPainter {
  const CoverPainter(this.art);

  final CoverArt art;

  @override
  void paint(Canvas canvas, Size size) => art.paint(canvas, size);

  @override
  bool shouldRepaint(CoverPainter old) => old.art.id != art.id;
}

final _solid = Paint()..color = Colors.white;
Offset _o(double x, double y) => Offset(x, y);

void _line(Canvas c, Paint p, double x1, double y1, double x2, double y2) => c.drawLine(_o(x1, y1), _o(x2, y2), p);

void _disc(Canvas c, Paint fill, Paint line, Offset at, double r) {
  c.drawCircle(at, r, fill);
  c.drawCircle(at, r, line);
}

void _box(Canvas c, Paint fill, Paint line, Rect r, double radius) {
  final rr = RRect.fromRectAndRadius(r, Radius.circular(radius));
  c.drawRRect(rr, fill);
  c.drawRRect(rr, line);
}

void _math(Canvas c, Paint line, Paint fill, Paint thin) {
  c.drawCircle(_o(.5, .5), .46, fill);
  _line(c, line, .22, .30, .38, .30);
  _line(c, line, .30, .22, .30, .38);
  _line(c, line, .62, .30, .78, .30);
  _line(c, line, .22, .62, .38, .78);
  _line(c, line, .38, .62, .22, .78);
  _line(c, line, .62, .66, .78, .66);
  _line(c, line, .62, .76, .78, .76);
}

void _physics(Canvas c, Paint line, Paint fill, Paint thin) {
  c.save();
  c.translate(.5, .5);
  for (final a in [0.0, math.pi / 3, 2 * math.pi / 3]) {
    c.save();
    c.rotate(a);
    c.drawOval(Rect.fromCenter(center: Offset.zero, width: .92, height: .34), line);
    c.restore();
  }
  c.drawCircle(Offset.zero, .07, _solid);
  c.restore();
}

void _chemistry(Canvas c, Paint line, Paint fill, Paint thin) {
  final pts = [
    for (var i = 0; i < 6; i++)
      _o(.5 + .22 * math.cos(math.pi / 3 * i - math.pi / 2), .5 + .22 * math.sin(math.pi / 3 * i - math.pi / 2)),
  ];
  c.drawPath(Path()..addPolygon(pts, true), line);
  for (final p in pts) {
    c.drawCircle(p, .04, _solid);
  }
  for (var i = 0; i < 6; i += 2) {
    final end = pts[i] + (pts[i] - _o(.5, .5)) * .8;
    c.drawLine(pts[i], end, line);
    _disc(c, fill, line, end, .07);
  }
}

void _biology(Canvas c, Paint line, Paint fill, Paint thin) {
  final a = Path(), b = Path();
  for (var i = 0; i <= 40; i++) {
    final t = i / 40, y = .06 + .88 * t, dx = .22 * math.sin(t * math.pi * 3);
    if (i == 0) {
      a.moveTo(.5 + dx, y);
      b.moveTo(.5 - dx, y);
    } else {
      a.lineTo(.5 + dx, y);
      b.lineTo(.5 - dx, y);
    }
  }
  c.drawPath(a, line);
  c.drawPath(b, line);
  for (var i = 1; i < 12; i++) {
    final t = i / 12, y = .06 + .88 * t, dx = .22 * math.sin(t * math.pi * 3);
    _line(c, thin, .5 - dx, y, .5 + dx, y);
  }
}

void _history(Canvas c, Paint line, Paint fill, Paint thin) {
  c.drawPath(Path()..addPolygon([_o(.08, .3), _o(.5, .08), _o(.92, .3)], true), line);
  for (final x in [.22, .5, .78]) {
    _box(c, fill, line, Rect.fromLTRB(x - .06, .36, x + .06, .76), .01);
  }
  _line(c, line, .08, .82, .92, .82);
  _line(c, line, .14, .9, .86, .9);
}

void _geography(Canvas c, Paint line, Paint fill, Paint thin) {
  c.drawCircle(_o(.5, .5), .4, fill);
  c.drawCircle(_o(.5, .5), .4, line);
  c.drawOval(Rect.fromCenter(center: _o(.5, .5), width: .42, height: .8), thin);
  _line(c, thin, .1, .5, .9, .5);
  _line(c, thin, .16, .3, .84, .3);
  _line(c, thin, .16, .7, .84, .7);
  _line(c, thin, .5, .1, .5, .9);
}

void _literature(Canvas c, Paint line, Paint fill, Paint thin) {
  final left = Path()..addPolygon([_o(.5, .25), _o(.1, .17), _o(.1, .78), _o(.5, .86)], true);
  final right = Path()..addPolygon([_o(.5, .25), _o(.9, .17), _o(.9, .78), _o(.5, .86)], true);
  c.drawPath(left, fill);
  c.drawPath(right, fill);
  c.drawPath(left, line);
  c.drawPath(right, line);
  for (final y in [.34, .44, .54, .64]) {
    _line(c, thin, .18, y - .02, .42, y + .01);
    _line(c, thin, .58, y + .01, .82, y - .02);
  }
}

void _economics(Canvas c, Paint line, Paint fill, Paint thin) {
  const heights = [.22, .36, .5, .68];
  for (var i = 0; i < 4; i++) {
    final x = .12 + i * .21;
    _box(c, fill, line, Rect.fromLTRB(x, .88 - heights[i], x + .14, .88), .01);
  }
  c.drawPath(Path()..addPolygon([_o(.1, .5), _o(.34, .36), _o(.55, .42), _o(.88, .12)], false), line);
  c.drawPath(Path()..addPolygon([_o(.74, .1), _o(.88, .12), _o(.84, .26)], false), line);
}

void _dsa(Canvas c, Paint line, Paint fill, Paint thin) {
  const nodes = {
    'r': Offset(.5, .14), 'l': Offset(.26, .46), 'q': Offset(.74, .46),
    'a': Offset(.14, .8), 'b': Offset(.38, .8), 'c': Offset(.62, .8), 'd': Offset(.86, .8),
  };
  const edges = [['r', 'l'], ['r', 'q'], ['l', 'a'], ['l', 'b'], ['q', 'c'], ['q', 'd']];
  for (final e in edges) {
    c.drawLine(nodes[e[0]]!, nodes[e[1]]!, line);
  }
  for (final p in nodes.values) {
    _disc(c, fill, line, p, .075);
  }
}

void _dbms(Canvas c, Paint line, Paint fill, Paint thin) {
  for (var i = 0; i < 3; i++) {
    final y = .22 + .23 * i;
    _line(c, line, .2, y, .2, y + .23);
    _line(c, line, .8, y, .8, y + .23);
    c.drawArc(Rect.fromCenter(center: _o(.5, y + .23), width: .6, height: .18), 0, math.pi, false, line);
  }
  final top = Rect.fromCenter(center: _o(.5, .22), width: .6, height: .18);
  c.drawOval(top, fill);
  c.drawOval(top, line);
  for (var i = 1; i < 3; i++) {
    c.drawArc(Rect.fromCenter(center: _o(.5, .22 + .23 * i), width: .6, height: .18), 0, math.pi, false, thin);
  }
}

void _oops(Canvas c, Paint line, Paint fill, Paint thin) {
  _box(c, fill, line, const Rect.fromLTRB(.3, .08, .7, .3), .03);
  _box(c, fill, line, const Rect.fromLTRB(.06, .64, .44, .9), .03);
  _box(c, fill, line, const Rect.fromLTRB(.56, .64, .94, .9), .03);
  _line(c, line, .5, .3, .5, .47);
  _line(c, line, .25, .47, .75, .47);
  _line(c, line, .25, .47, .25, .64);
  _line(c, line, .75, .47, .75, .64);
  for (final r in const [Rect.fromLTRB(.3, .08, .7, .3), Rect.fromLTRB(.06, .64, .44, .9), Rect.fromLTRB(.56, .64, .94, .9)]) {
    _line(c, thin, r.left + .05, r.top + r.height * .45, r.right - .05, r.top + r.height * .45);
  }
}

void _os(Canvas c, Paint line, Paint fill, Paint thin) {
  _box(c, fill, line, const Rect.fromLTRB(.06, .16, .94, .84), .07);
  _line(c, thin, .06, .32, .94, .32);
  for (final x in [.15, .23, .31]) {
    c.drawCircle(_o(x, .24), .02, _solid);
  }
  c.drawPath(Path()..addPolygon([_o(.22, .46), _o(.38, .58), _o(.22, .7)], false), line);
  _line(c, line, .46, .72, .68, .72);
}

void _networks(Canvas c, Paint line, Paint fill, Paint thin) {
  final pts = [
    for (var i = 0; i < 5; i++) _o(.5 + .36 * math.cos(2 * math.pi * i / 5 - math.pi / 2), .5 + .36 * math.sin(2 * math.pi * i / 5 - math.pi / 2)),
  ];
  for (var i = 0; i < 5; i++) {
    c.drawLine(_o(.5, .5), pts[i], line);
    c.drawLine(pts[i], pts[(i + 1) % 5], thin);
  }
  for (final p in pts) {
    _disc(c, fill, line, p, .07);
  }
  c.drawCircle(_o(.5, .5), .09, _solid);
}

void _mobile(Canvas c, Paint line, Paint fill, Paint thin) {
  _box(c, fill, line, const Rect.fromLTRB(.28, .06, .72, .94), .08);
  _line(c, line, .44, .13, .56, .13);
  for (var r = 0; r < 3; r++) {
    for (var col = 0; col < 2; col++) {
      _box(c, fill, thin, Rect.fromLTWH(.34 + .17 * col, .24 + .17 * r, .12, .12), .025);
    }
  }
  _line(c, line, .44, .86, .56, .86);
}

void _web(Canvas c, Paint line, Paint fill, Paint thin) {
  _box(c, fill, line, const Rect.fromLTRB(.06, .18, .94, .82), .05);
  _line(c, thin, .06, .34, .94, .34);
  for (final x in [.14, .21, .28]) {
    c.drawCircle(_o(x, .26), .018, _solid);
  }
  c.drawPath(Path()..addPolygon([_o(.38, .46), _o(.26, .58), _o(.38, .70)], false), line);
  c.drawPath(Path()..addPolygon([_o(.62, .46), _o(.74, .58), _o(.62, .70)], false), line);
  _line(c, line, .54, .45, .46, .71);
}

void _ai(Canvas c, Paint line, Paint fill, Paint thin) {
  const layers = [
    [.25, .5, .75],
    [.15, .38, .62, .85],
    [.35, .65],
  ];
  const xs = [.14, .5, .86];
  for (var l = 0; l < 2; l++) {
    for (final a in layers[l]) {
      for (final b in layers[l + 1]) {
        _line(c, thin, xs[l], a, xs[l + 1], b);
      }
    }
  }
  for (var l = 0; l < 3; l++) {
    for (final y in layers[l]) {
      _disc(c, fill, line, _o(xs[l], y), .055);
    }
  }
}

void _security(Canvas c, Paint line, Paint fill, Paint thin) {
  final shield = Path()
    ..moveTo(.5, .06)
    ..lineTo(.88, .2)
    ..lineTo(.88, .5)
    ..quadraticBezierTo(.88, .8, .5, .95)
    ..quadraticBezierTo(.12, .8, .12, .5)
    ..lineTo(.12, .2)
    ..close();
  c.drawPath(shield, fill);
  c.drawPath(shield, line);
  _box(c, fill, line, const Rect.fromLTRB(.36, .46, .64, .70), .03);
  c.drawArc(const Rect.fromLTWH(.41, .28, .18, .24), math.pi, math.pi, false, line);
  c.drawCircle(_o(.5, .57), .025, _solid);
}

void _cloud(Canvas c, Paint line, Paint fill, Paint thin) {
  Path circle(double x, double y, double r) => Path()..addOval(Rect.fromCircle(center: _o(x, y), radius: r));
  var p = Path.combine(PathOperation.union, circle(.34, .5, .17), circle(.54, .38, .22));
  p = Path.combine(PathOperation.union, p, circle(.72, .52, .16));
  p = Path.combine(PathOperation.union, p, Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(.3, .5, .78, .68), const Radius.circular(.09))));
  c.drawPath(p, fill);
  c.drawPath(p, line);
  _line(c, line, .5, .92, .5, .76);
  c.drawPath(Path()..addPolygon([_o(.4, .84), _o(.5, .74), _o(.6, .84)], false), line);
}

void _dataScience(Canvas c, Paint line, Paint fill, Paint thin) {
  c.drawPath(Path()..addPolygon([_o(.1, .1), _o(.1, .88), _o(.92, .88)], false), line);
  const pts = [Offset(.2, .74), Offset(.3, .6), Offset(.38, .68), Offset(.5, .5), Offset(.58, .56), Offset(.68, .36), Offset(.78, .42), Offset(.86, .22)];
  for (final p in pts) {
    c.drawCircle(p, .03, _solid);
  }
  _line(c, thin, .16, .78, .9, .2);
}

void _design(Canvas c, Paint line, Paint fill, Paint thin) {
  const a = Offset(.1, .78), b = Offset(.9, .22), h1 = Offset(.3, .12), h2 = Offset(.7, .9);
  c.drawPath(Path()..moveTo(a.dx, a.dy)..cubicTo(h1.dx, h1.dy, h2.dx, h2.dy, b.dx, b.dy), line);
  c.drawLine(a, h1, thin);
  c.drawLine(b, h2, thin);
  for (final p in const [a, b]) {
    _box(c, _solid, line, Rect.fromCenter(center: p, width: .09, height: .09), .01);
  }
  for (final p in const [h1, h2]) {
    _disc(c, fill, line, p, .04);
  }
}

class NotebookCovers {
  NotebookCovers._();

  static const _nav = Color(0xFF1E3A8A);

  static final List<CoverArt> all = [
    CoverArt('math', 'Math', const Color(0xFF5E35B1), const Color(0xFF3949AB), _math),
    CoverArt('physics', 'Physics', const Color(0xFF1565C0), _nav, _physics),
    CoverArt('chemistry', 'Chemistry', const Color(0xFF00897B), const Color(0xFF00695C), _chemistry),
    CoverArt('biology', 'Biology', const Color(0xFF43A047), const Color(0xFF1B5E20), _biology),
    CoverArt('history', 'History', const Color(0xFF8D6E63), const Color(0xFF4E342E), _history),
    CoverArt('geography', 'Geography', const Color(0xFF039BE5), const Color(0xFF01579B), _geography),
    CoverArt('literature', 'Literature', const Color(0xFFD81B60), const Color(0xFF880E4F), _literature),
    CoverArt('economics', 'Economics', const Color(0xFFF9A825), const Color(0xFFE65100), _economics),
    CoverArt('dsa', 'DSA', const Color(0xFF6A1B9A), const Color(0xFF311B92), _dsa),
    CoverArt('dbms', 'DBMS', const Color(0xFF00838F), const Color(0xFF004D40), _dbms),
    CoverArt('oops', 'OOP', const Color(0xFFEF6C00), const Color(0xFFBF360C), _oops),
    CoverArt('os', 'OS', const Color(0xFF37474F), const Color(0xFF102027), _os),
    CoverArt('networks', 'Networks', const Color(0xFF3949AB), const Color(0xFF1A237E), _networks),
    CoverArt('mobile_dev', 'Mobile dev', const Color(0xFF00ACC1), const Color(0xFF006064), _mobile),
    CoverArt('web_dev', 'Web dev', const Color(0xFFE53935), const Color(0xFF8E24AA), _web),
    CoverArt('ai', 'AI', const Color(0xFF7C4DFF), const Color(0xFF00B8D4), _ai),
    CoverArt('cybersecurity', 'Security', const Color(0xFF2E7D32), const Color(0xFF1B3B20), _security),
    CoverArt('cloud', 'Cloud', const Color(0xFF29B6F6), const Color(0xFF5C6BC0), _cloud),
    CoverArt('data_science', 'Data science', const Color(0xFFFF7043), const Color(0xFFAD1457), _dataScience),
    CoverArt('design', 'Design', const Color(0xFFEC407A), const Color(0xFFFF8F00), _design),
  ];

  static final Map<String, CoverArt> _byId = {for (final c in all) c.id: c};

  static CoverArt? byId(String? id) => _byId[id];
}
