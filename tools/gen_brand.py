"""Generates the ibetoo brand assets: an 'ib' monogram whose i-dot is a download arrow.
Outputs (committed): android_overrides/icons/** (launcher PNGs + vector drawables), assets/brand/app_icon.png,
lib/core/widgets/brand_mark.dart.  Run: python3 tools/gen_brand.py"""
import pathlib
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
YEL, INK = "#FCD535", "#181A20"
# Shapes in a 108 viewport, centred on (54,54). The whole mark spans ~50 x 52 (inside the 66% adaptive safe zone):
#  - "i": stem + a down-arrow as its dot (short shaft with a chevron head)
#  - "b": stem + round bowl
DY = 1.0
R = lambda x, y, w, h, r: ("rr", x, y + DY, w, h, r)
L = lambda pts, w: ("line", [(x, y + DY) for x, y in pts], w)
SHAPES = [
    R(29, 48, 9, 31, 4.5),                                   # i stem
    L([(33.5, 30), (33.5, 40.5)], 5.5),                      # arrow shaft (the dot)
    L([(27.8, 35), (33.5, 41), (39.2, 35)], 5.5),            # arrow head
    R(48, 28, 9, 41, 4.5),                                   # b stem (ends inside the bowl so the join is smooth)
    ("ring", 63.5, 63.5 + DY, 11, 9),                        # b bowl (stroked circle, touches the stem)
]

def rr_path(x, y, w, h, r):
    return (f"M{x+r:.2f},{y:.2f}h{w-2*r:.2f}a{r},{r} 0 0 1 {r},{r}v{h-2*r:.2f}a{r},{r} 0 0 1 -{r},{r}h-{w-2*r:.2f}"
            f"a{r},{r} 0 0 1 -{r},-{r}v-{h-2*r:.2f}a{r},{r} 0 0 1 {r},-{r}z")

def vector_paths(color, shift=(0, 0), scale=1.0):
    """android <path> elements for the mark."""
    sx, sy = shift
    k = scale
    out = []
    for s in SHAPES:
        if s[0] == "rr":
            _, x, y, w, h, r = s
            out.append(f'<path android:fillColor="{color}" android:pathData="{rr_path((x+sx)*k,(y+sy)*k,w*k,h*k,r*k)}"/>')
        elif s[0] == "line":
            d = "M" + " L".join(f"{(x+sx)*k:.2f},{(y+sy)*k:.2f}" for x, y in s[1])
            out.append(f'<path android:strokeColor="{color}" android:strokeWidth="{s[2]*k:.2f}" android:strokeLineCap="round" android:strokeLineJoin="round" android:fillColor="#00000000" android:pathData="{d}"/>')
        else:
            _, cx, cy, r, w = s
            cx, cy = (cx+sx)*k, (cy+sy)*k
            d = f"M{cx-r*k:.2f},{cy:.2f}a{r*k:.2f},{r*k:.2f} 0 1 0 {2*r*k:.2f},0a{r*k:.2f},{r*k:.2f} 0 1 0 -{2*r*k:.2f},0z"
            out.append(f'<path android:strokeColor="{color}" android:strokeWidth="{w*k:.2f}" android:fillColor="#00000000" android:pathData="{d}"/>')
    return "".join(out)

def vec(w, h, vw, vh, body):
    return (f'<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="{w}dp" android:height="{h}dp" '
            f'android:viewportWidth="{vw}" android:viewportHeight="{vh}">{body}</vector>')

def render(size, scale, bg=None, rounded=0.0, circle=False, fg=YEL):
    S = 4
    n = size * S
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if bg:
        if circle:
            d.ellipse([0, 0, n - 1, n - 1], fill=bg)
        else:
            d.rounded_rectangle([0, 0, n - 1, n - 1], radius=int(n * rounded), fill=bg)
    k = n / 108 * scale
    off = n / 2 - 54 * k
    P = lambda x, y: (off + x * k, off + y * k)
    for s in SHAPES:
        if s[0] == "rr":
            _, x, y, w, h, r = s
            d.rounded_rectangle([*P(x, y), *P(x + w, y + h)], radius=r * k, fill=fg)
        elif s[0] == "line":
            import math
            pts = [P(x, y) for x, y in s[1]]
            wd = s[2] * k
            for a, b in zip(pts, pts[1:]):
                dx, dy = b[0] - a[0], b[1] - a[1]
                ln = math.hypot(dx, dy) or 1
                nx, ny = -dy / ln * wd / 2, dx / ln * wd / 2
                d.polygon([(a[0] + nx, a[1] + ny), (b[0] + nx, b[1] + ny), (b[0] - nx, b[1] - ny), (a[0] - nx, a[1] - ny)], fill=fg)
            for p in pts:
                d.ellipse([p[0] - wd / 2, p[1] - wd / 2, p[0] + wd / 2, p[1] + wd / 2], fill=fg)
        else:
            _, cx, cy, r, w = s
            c = P(cx, cy)
            ro, ri = (r + w / 2) * k, (r - w / 2) * k
            d.ellipse([c[0] - ro, c[1] - ro, c[0] + ro, c[1] + ro], fill=fg)
            d.ellipse([c[0] - ri, c[1] - ri, c[0] + ri, c[1] + ri], fill=(0, 0, 0, 0) if not bg else bg)
    return img.resize((size, size), Image.LANCZOS)

def write(path, text):
    p = ROOT / path
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(text, encoding="utf-8")

# --- launcher PNGs (fallback; minSdk 28 uses the adaptive xml)
for dens, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
    folder = ROOT / f"android_overrides/icons/mipmap-{dens}"
    folder.mkdir(parents=True, exist_ok=True)
    render(px, 1.2, INK, rounded=0.22).save(folder / "ic_launcher.png")
    render(px, 1.12, INK, circle=True).save(folder / "ic_launcher_round.png")
(ROOT / "assets/brand").mkdir(parents=True, exist_ok=True)
render(1024, 1.2, INK, rounded=0.22).save(ROOT / "assets/brand/app_icon.png")

# --- vector drawables
write("android_overrides/icons/drawable/ibetoo_mark.xml", vec(108, 108, 108, 108, vector_paths(YEL)))
write("android_overrides/icons/drawable/ibetoo_mono.xml", vec(108, 108, 108, 108, vector_paths("#FFFFFF")))
# notification glyph: white silhouette, cropped tight (mark spans ~24..84 -> 62 square viewport)
write("android_overrides/icons/drawable/ic_stat_ibetoo.xml",
      vec(24, 24, 62, 62, vector_paths("#FFFFFF", shift=(-23, -23))))

# --- Flutter header mark
dart = """// GENERATED by tools/gen_brand.py - the ibetoo monogram: an 'i' whose dot is a download arrow, and a 'b'.
import 'package:flutter/material.dart';

/// Brand logo. [tile] draws it on a rounded dark tile (like the launcher icon); otherwise just the glyph in [color].
class IbMark extends StatelessWidget {
  final double size;
  final bool tile;
  final Color color;
  const IbMark({super.key, this.size = 28, this.tile = false, this.color = const Color(0xFFFCD535)});

  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: CustomPaint(painter: _IbPainter(tile, color)));
}

class _IbPainter extends CustomPainter {
  final bool tile;
  final Color color;
  _IbPainter(this.tile, this.color);

  @override
  void paint(Canvas c, Size s) {
    if (tile) {
      c.drawRRect(RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(s.width * 0.26)), Paint()..color = const Color(0xFF181A20));
    }
    final k = s.width / 108 * (tile ? 1.2 : 1.8);
    final o = s.width / 2 - 54 * k;
    Offset p(double x, double y) => Offset(o + x * k, o + y * k);
    final fill = Paint()..color = color;
"""
for sh in SHAPES:
    if sh[0] == "rr":
        _, x, y, w, h, r = sh
        dart += f"    c.drawRRect(RRect.fromRectAndRadius(Rect.fromPoints(p({x:.2f}, {y:.2f}), p({x+w:.2f}, {y+h:.2f})), Radius.circular({r} * k)), fill);\n"
    elif sh[0] == "line":
        pts = sh[1]
        dart += "    c.drawPath(Path()" + "".join(f"..{'moveTo' if i==0 else 'lineTo'}(p({x:.2f}, {y:.2f}).dx, p({x:.2f}, {y:.2f}).dy)" for i, (x, y) in enumerate(pts)) + f", Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = {sh[2]} * k..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);\n"
    else:
        _, cx, cy, r, w = sh
        dart += f"    c.drawCircle(p({cx:.2f}, {cy:.2f}), {r} * k, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = {w} * k);\n"
dart += """  }

  @override
  bool shouldRepaint(_IbPainter old) => old.tile != tile || old.color != color;
}
"""
write("lib/core/widgets/brand_mark.dart", dart)
print("ok")
