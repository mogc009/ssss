import 'dart:math' as math;
import 'package:flutter/material.dart';

/// The app mark: same glyph as the launcher icon (download arrow over a base line on brand yellow).
class BrandMark extends StatelessWidget {
  final double size;
  const BrandMark({super.key, this.size = 40});

  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: CustomPaint(painter: _MarkPainter()));
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final r = RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(s.width * 0.26));
    c.drawRRect(r, Paint()..color = const Color(0xFFFCD535));
    // glyph is authored in a 108 viewport (identical to the launcher vector) and enlarged to fill the tile
    final k = s.width / 108 * 1.25;
    final o = s.width / 2 - 54 * k;
    Offset p(double x, double y) => Offset(o + x * k, o + y * k);
    final path = Path()
      ..moveTo(p(48, 28).dx, p(48, 28).dy)
      ..lineTo(p(60, 28).dx, p(60, 28).dy)
      ..lineTo(p(60, 52).dx, p(60, 52).dy)
      ..lineTo(p(72, 52).dx, p(72, 52).dy)
      ..lineTo(p(54, 71).dx, p(54, 71).dy)
      ..lineTo(p(36, 52).dx, p(36, 52).dy)
      ..lineTo(p(48, 52).dx, p(48, 52).dy)
      ..close();
    final ink = Paint()..color = const Color(0xFF181A20);
    c.drawPath(path, ink);
    c.drawRect(Rect.fromPoints(p(32, 73), p(76, 80)), ink);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Brand logos drawn as vectors (no image assets, so they cost no APK size and stay sharp on any screen).
class SiteLogo extends StatelessWidget {
  final String id;
  final double size;
  const SiteLogo(this.id, {super.key, this.size = 52});

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: size, height: size, child: RepaintBoundary(child: CustomPaint(painter: _LogoPainter(id))));
}

class _LogoPainter extends CustomPainter {
  final String id;
  _LogoPainter(this.id);

  static const _white = Color(0xFFFFFFFF);

  @override
  void paint(Canvas c, Size s) {
    final w = s.width;
    final tile = RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(w * 0.28));
    Paint fill(Color col) => Paint()..color = col..isAntiAlias = true;
    Paint stroke(Color col, double sw) => Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    Offset q(double x, double y) => Offset(x * w, y * w); // 0..1 coordinates

    switch (id) {
      case 'youtube':
        c.drawRRect(tile, fill(const Color(0xFFFFFFFF)));
        final pill = RRect.fromRectAndRadius(Rect.fromLTRB(w * .12, w * .27, w * .88, w * .73), Radius.circular(w * .17));
        c.drawRRect(pill, fill(const Color(0xFFFF0000)));
        c.drawPath(Path()..moveTo(q(.42, .38).dx, q(.42, .38).dy)..lineTo(q(.42, .62).dx, q(.42, .62).dy)..lineTo(q(.63, .5).dx, q(.63, .5).dy)..close(), fill(_white));
        break;
      case 'facebook':
        c.drawRRect(tile, fill(const Color(0xFF1877F2)));
        final f = Path()
          ..moveTo(q(.56, .86).dx, q(.56, .86).dy)
          ..lineTo(q(.56, .55).dx, q(.56, .55).dy)
          ..lineTo(q(.67, .55).dx, q(.67, .55).dy)
          ..lineTo(q(.69, .42).dx, q(.69, .42).dy)
          ..lineTo(q(.56, .42).dx, q(.56, .42).dy)
          ..lineTo(q(.56, .35).dx, q(.56, .35).dy)
          ..quadraticBezierTo(q(.56, .30).dx, q(.56, .30).dy, q(.62, .30).dx, q(.62, .30).dy)
          ..lineTo(q(.70, .30).dx, q(.70, .30).dy)
          ..lineTo(q(.70, .19).dx, q(.70, .19).dy)
          ..lineTo(q(.60, .19).dx, q(.60, .19).dy)
          ..quadraticBezierTo(q(.43, .19).dx, q(.43, .19).dy, q(.43, .35).dx, q(.43, .35).dy)
          ..lineTo(q(.43, .42).dx, q(.43, .42).dy)
          ..lineTo(q(.33, .42).dx, q(.33, .42).dy)
          ..lineTo(q(.33, .55).dx, q(.33, .55).dy)
          ..lineTo(q(.43, .55).dx, q(.43, .55).dy)
          ..lineTo(q(.43, .86).dx, q(.43, .86).dy)
          ..close();
        c.drawPath(f, fill(_white));
        break;
      case 'instagram':
        final shader = const RadialGradient(
          center: Alignment(-0.8, 1.0),
          radius: 1.6,
          colors: [Color(0xFFFEDA75), Color(0xFFFA7E1E), Color(0xFFD62976), Color(0xFF962FBF), Color(0xFF4F5BD5)],
          stops: [0.0, 0.25, 0.5, 0.75, 1.0],
        ).createShader(Offset.zero & s);
        c.drawRRect(tile, Paint()..shader = shader);
        final sw = w * .065;
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(w * .22, w * .22, w * .78, w * .78), Radius.circular(w * .17)), stroke(_white, sw));
        c.drawCircle(q(.5, .5), w * .12, stroke(_white, sw));
        c.drawCircle(q(.68, .32), w * .035, fill(_white));
        break;
      case 'tiktok':
        c.drawRRect(tile, fill(const Color(0xFF000000)));
        Path note(double dx, double dy) {
          final p = Path()
            ..moveTo(q(.54 + dx, .20 + dy).dx, q(.54 + dx, .20 + dy).dy)
            ..lineTo(q(.54 + dx, .60 + dy).dx, q(.54 + dx, .60 + dy).dy);
          return p;
        }
        for (final layer in [(-.018, .018, const Color(0xFF25F4EE)), (.018, -.018, const Color(0xFFFE2C55)), (0.0, 0.0, _white)]) {
          final p = stroke(layer.$3, w * .085);
          c.drawPath(note(layer.$1, layer.$2), p);
          c.drawCircle(q(.45 + layer.$1, .66 + layer.$2), w * .115, stroke(layer.$3, w * .085));
          c.drawArc(Rect.fromCenter(center: q(.66 + layer.$1, .21 + layer.$2), width: w * .24, height: w * .24), math.pi * 1.5, math.pi * .62, false, p);
        }
        break;
      case 'x':
        c.drawRRect(tile, fill(const Color(0xFF000000)));
        c.drawLine(q(.27, .25), q(.73, .75), stroke(_white, w * .085));
        c.drawLine(q(.73, .25), q(.27, .75), stroke(_white, w * .085));
        break;
      case 'soundcloud':
        c.drawRRect(tile, fill(const Color(0xFFFF5500)));
        final b = stroke(_white, w * .05);
        for (var i = 0; i < 5; i++) {
          final x = .18 + i * .055;
          final h = [.10, .16, .20, .15, .22][i];
          c.drawLine(q(x, .60 - h / 2 + .02), q(x, .60 + h / 2 + .02), b);
        }
        final cloud = Path()
          ..moveTo(q(.46, .66).dx, q(.46, .66).dy)
          ..lineTo(q(.46, .40).dx, q(.46, .40).dy)
          ..quadraticBezierTo(q(.58, .30).dx, q(.58, .30).dy, q(.66, .40).dx, q(.66, .40).dy)
          ..quadraticBezierTo(q(.70, .36).dx, q(.70, .36).dy, q(.76, .40).dx, q(.76, .40).dy)
          ..quadraticBezierTo(q(.86, .42).dx, q(.86, .42).dy, q(.84, .54).dx, q(.84, .54).dy)
          ..quadraticBezierTo(q(.84, .66).dx, q(.84, .66).dy, q(.74, .66).dx, q(.74, .66).dy)
          ..close();
        c.drawPath(cloud, fill(_white));
        break;
      case 'vimeo':
        c.drawRRect(tile, fill(const Color(0xFF1AB7EA)));
        final v = Path()
          ..moveTo(q(.20, .38).dx, q(.20, .38).dy)
          ..lineTo(q(.30, .33).dx, q(.30, .33).dy)
          ..lineTo(q(.38, .66).dx, q(.38, .66).dy)
          ..lineTo(q(.56, .38).dx, q(.56, .38).dy)
          ..quadraticBezierTo(q(.68, .24).dx, q(.68, .24).dy, q(.78, .32).dx, q(.78, .32).dy)
          ..quadraticBezierTo(q(.84, .42).dx, q(.84, .42).dy, q(.70, .62).dx, q(.70, .62).dy)
          ..quadraticBezierTo(q(.56, .80).dx, q(.56, .80).dy, q(.44, .78).dx, q(.44, .78).dy)
          ..quadraticBezierTo(q(.34, .76).dx, q(.34, .76).dy, q(.28, .52).dx, q(.28, .52).dy);
        c.drawPath(v, stroke(_white, w * .085));
        break;
      case 'dailymotion':
        c.drawRRect(tile, fill(const Color(0xFF0066DC)));
        c.drawCircle(q(.44, .58), w * .15, stroke(_white, w * .08));
        c.drawLine(q(.59, .26), q(.59, .72), stroke(_white, w * .08));
        break;
      case 'twitch':
        c.drawRRect(tile, fill(const Color(0xFF9146FF)));
        final t = Path()
          ..moveTo(q(.26, .20).dx, q(.26, .20).dy)
          ..lineTo(q(.80, .20).dx, q(.80, .20).dy)
          ..lineTo(q(.80, .58).dx, q(.80, .58).dy)
          ..lineTo(q(.64, .74).dx, q(.64, .74).dy)
          ..lineTo(q(.52, .74).dx, q(.52, .74).dy)
          ..lineTo(q(.42, .84).dx, q(.42, .84).dy)
          ..lineTo(q(.42, .74).dx, q(.42, .74).dy)
          ..lineTo(q(.26, .74).dx, q(.26, .74).dy)
          ..close();
        c.drawPath(t, fill(_white));
        c.drawLine(q(.62, .32), q(.62, .50), stroke(const Color(0xFF9146FF), w * .06));
        c.drawLine(q(.48, .32), q(.48, .50), stroke(const Color(0xFF9146FF), w * .06));
        break;
      case 'reddit':
        c.drawRRect(tile, fill(const Color(0xFFFF4500)));
        c.drawOval(Rect.fromCenter(center: q(.5, .58), width: w * .52, height: w * .38), fill(_white));
        c.drawCircle(q(.40, .57), w * .045, fill(const Color(0xFFFF4500)));
        c.drawCircle(q(.60, .57), w * .045, fill(const Color(0xFFFF4500)));
        c.drawArc(Rect.fromCenter(center: q(.5, .60), width: w * .24, height: w * .16), .2, math.pi - .4, false, stroke(const Color(0xFFFF4500), w * .035));
        c.drawLine(q(.5, .39), q(.57, .24), stroke(_white, w * .035));
        c.drawCircle(q(.62, .23), w * .05, fill(_white));
        break;
      default:
        c.drawRRect(tile, fill(const Color(0xFF5E6673)));
        c.drawCircle(q(.5, .5), w * .2, stroke(_white, w * .06));
    }
  }

  @override
  bool shouldRepaint(covariant _LogoPainter old) => old.id != id;
}
