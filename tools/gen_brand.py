"""Generates the ibetoo brand assets: the merged 'ib' glyph (i-stem + b-bowl with a hole) on a purple tile.
Outputs (committed): android_overrides/icons/** (launcher PNGs + vector drawables), assets/brand/app_icon.png,
lib/core/widgets/brand_mark.dart.  Run: python3 tools/gen_brand.py

Geometry is defined on a 120 tile (approved mockup): glyph = rounded stem + ring (evenodd hole), scaled 1.45 about the
tile centre. Everything below is expressed in those tile coordinates."""
import pathlib
import numpy as np
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
C0, C1 = (0x7B, 0x6B, 0xFF), (0x4A, 0x39, 0xE6)   # tile gradient (top-left -> bottom-right)
MID = "#5B4BFF"

# glyph in 120-tile coordinates (already transformed: translate(60 60) scale(1.45) translate(-63.6 -74.4))
_k = lambda v, c: 60 + 1.45 * (v - c)
STEM = (_k(37.1, 63.6), _k(50.4, 74.4), 13.8 * 1.45, 48 * 1.45, 6.9 * 1.45)       # x, y, w, h, r
RING = (_k(68.7, 63.6), _k(74.1, 74.4), 21.4 * 1.45, 8.0 * 1.45)                  # cx, cy, R, r
BBOX = (STEM[0], STEM[1], RING[0] + RING[2], STEM[1] + STEM[3])                    # x0,y0,x1,y1

def rr_path(x, y, w, h, r):
    return (f"M{x+r:.2f},{y:.2f}h{w-2*r:.2f}a{r:.2f},{r:.2f} 0 0 1 {r:.2f},{r:.2f}v{h-2*r:.2f}a{r:.2f},{r:.2f} 0 0 1 -{r:.2f},{r:.2f}"
            f"h-{w-2*r:.2f}a{r:.2f},{r:.2f} 0 0 1 -{r:.2f},-{r:.2f}v-{h-2*r:.2f}a{r:.2f},{r:.2f} 0 0 1 {r:.2f},-{r:.2f}z")

def ring_path(cx, cy, R, r):
    return (f"M{cx-R:.2f},{cy:.2f}a{R:.2f},{R:.2f} 0 1 0 {2*R:.2f},0a{R:.2f},{R:.2f} 0 1 0 -{2*R:.2f},0z"
            f"M{cx-r:.2f},{cy:.2f}a{r:.2f},{r:.2f} 0 1 0 {2*r:.2f},0a{r:.2f},{r:.2f} 0 1 0 -{2*r:.2f},0z")

def vector_paths(color, scale=1.0, cx=60.0, cy=60.0, tx=60.0, ty=60.0):
    """android <path>s for the glyph: tile coords mapped about (cx,cy) -> (tx,ty) with [scale]."""
    f = lambda v, c, t: (v - c) * scale + t
    sx, sy, w, h, r = STEM
    stem = rr_path(f(sx, cx, tx), f(sy, cy, ty), w * scale, h * scale, r * scale)
    gx, gy, R, rr = RING
    ring = ring_path(f(gx, cx, tx), f(gy, cy, ty), R * scale, rr * scale)
    return (f'<path android:fillColor="{color}" android:pathData="{stem}"/>'
            f'<path android:fillColor="{color}" android:fillType="evenOdd" android:pathData="{ring}"/>')

def vec(w, h, vw, vh, body):
    return (f'<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="{w}dp" android:height="{h}dp" '
            f'android:viewportWidth="{vw}" android:viewportHeight="{vh}">{body}</vector>')

def gradient(n, circle=False, rounded=0.25):
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    t = ((xx + yy) / (2 * (n - 1)))[..., None]
    rgb = np.array(C0, np.float32) * (1 - t) + np.array(C1, np.float32) * t
    img = Image.fromarray(np.dstack([rgb, np.full((n, n, 1), 255, np.float32)]).astype(np.uint8), "RGBA")
    mask = Image.new("L", (n, n), 0)
    d = ImageDraw.Draw(mask)
    if circle:
        d.ellipse([0, 0, n - 1, n - 1], fill=255)
    else:
        d.rounded_rectangle([0, 0, n - 1, n - 1], radius=int(n * rounded), fill=255)
    img.putalpha(mask)
    return img

def glyph_mask(n, scale):
    """Antialiased L mask of the glyph on an n-px tile, scaled about the tile centre."""
    S = 4
    m = n * S
    k = m / 120 * scale
    P = lambda x, y: ((x - 60) * k + m / 2, (y - 60) * k + m / 2)
    img = Image.new("L", (m, m), 0)
    d = ImageDraw.Draw(img)
    sx, sy, w, h, r = STEM
    d.rounded_rectangle([*P(sx, sy), *P(sx + w, sy + h)], radius=r * k, fill=255)
    gx, gy, R, rr = RING
    c = P(gx, gy)
    d.ellipse([c[0] - R * k, c[1] - R * k, c[0] + R * k, c[1] + R * k], fill=255)
    d.ellipse([c[0] - rr * k, c[1] - rr * k, c[0] + rr * k, c[1] + rr * k], fill=0)
    return img.resize((n, n), Image.LANCZOS)

def render(size, scale, circle=False, rounded=0.25):
    img = gradient(size, circle, rounded)
    white = Image.new("RGBA", (size, size), (255, 255, 255, 255))
    img.alpha_composite(Image.composite(white, Image.new("RGBA", (size, size), (0, 0, 0, 0)), glyph_mask(size, scale)))
    return img

def write(path, text):
    p = ROOT / path
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(text, encoding="utf-8")

# --- launcher PNGs (fallback; minSdk 28 uses the adaptive xml)
for dens, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
    folder = ROOT / f"android_overrides/icons/mipmap-{dens}"
    folder.mkdir(parents=True, exist_ok=True)
    render(px, 1.0, rounded=0.25).save(folder / "ic_launcher.png")
    render(px, 0.9, circle=True).save(folder / "ic_launcher_round.png")
(ROOT / "assets/brand").mkdir(parents=True, exist_ok=True)
render(1024, 1.0, rounded=0.25).save(ROOT / "assets/brand/app_icon.png")

# --- vector drawables
# adaptive foreground: 108 viewport, glyph (77 x 70 tile units) scaled to ~55 x 50 -> inside the 66dp safe zone
FG_SCALE = 0.72
bx = (BBOX[0] + BBOX[2]) / 2
by = (BBOX[1] + BBOX[3]) / 2
write("android_overrides/icons/drawable/ibetoo_mark.xml", vec(108, 108, 108, 108, vector_paths("#FFFFFF", FG_SCALE, bx, by, 54, 54)))
write("android_overrides/icons/drawable/ibetoo_mono.xml", vec(108, 108, 108, 108, vector_paths("#FFFFFF", FG_SCALE, bx, by, 54, 54)))
# full tile glyph (120 viewport) used inside the splash tile
write("android_overrides/icons/drawable/ibetoo_glyph.xml", vec(96, 96, 120, 120, vector_paths("#FFFFFF")))
# purple gradient used by the adaptive background and the splash tile
write("android_overrides/icons/drawable/ibetoo_bg_grad.xml",
      '<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">'
      '<gradient android:type="linear" android:angle="315" android:startColor="#7B6BFF" android:endColor="#4A39E6"/></shape>')
write("android_overrides/icons/drawable/ibetoo_splash_tile.xml",
      '<layer-list xmlns:android="http://schemas.android.com/apk/res/android"><item><shape android:shape="rectangle">'
      '<gradient android:type="linear" android:angle="315" android:startColor="#7B6BFF" android:endColor="#4A39E6"/>'
      '<corners android:radius="24dp"/></shape></item><item android:drawable="@drawable/ibetoo_glyph"/></layer-list>')
# notification glyph: white silhouette in a 80 viewport, glyph centred (bbox 77 x 70)
write("android_overrides/icons/drawable/ic_stat_ibetoo.xml",
      vec(24, 24, 80, 80, vector_paths("#FFFFFF", 1.0, bx, by, 40, 40)))

# --- Flutter header mark
dart = f"""// GENERATED by tools/gen_brand.py - the ibetoo monogram: one merged 'i'+'b' glyph (stem + bowl with a hole).
import 'package:flutter/material.dart';
import '../theme/vk_tokens.dart';

/// Brand logo, drawn on the 120-unit tile of the approved design. Colours follow the active palette and brightness:
/// purple/light = white glyph on the purple gradient tile, purple/dark = soft purple glyph on a near-black tile,
/// gold = gold glyph on the dark tile. [tile] false draws the bare glyph in [color] (default: the theme accent).
class IbMark extends StatelessWidget {{
  final double size;
  final bool tile;
  final Color? color;
  const IbMark({{super.key, this.size = 28, this.tile = false, this.color}});

  @override
  Widget build(BuildContext context) {{
    final vk = context.vk;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final purple = vk.primary.toARGB32() != 0xFFFCD535;
    final Color glyph;
    if (!tile) {{
      glyph = color ?? vk.accent;
    }} else if (!purple) {{
      glyph = color ?? const Color(0xFFFCD535);
    }} else {{
      glyph = color ?? (dark ? const Color(0xFF8F83FF) : Colors.white);
    }}
    final Color? flat = !tile ? null : (!purple ? const Color(0xFF181A20) : (dark ? const Color(0xFF14131F) : null));
    return SizedBox(width: size, height: size, child: CustomPaint(painter: _IbPainter(tile, glyph, flat)));
  }}
}}

class _IbPainter extends CustomPainter {{
  final bool tile;
  final Color color;
  final Color? flat; // null + tile => purple gradient
  _IbPainter(this.tile, this.color, this.flat);

  @override
  void paint(Canvas c, Size s) {{
    final u = s.width / 120;
    if (tile) {{
      final rect = RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(30 * u));
      final paint = Paint();
      if (flat != null) {{
        paint.color = flat!;
      }} else {{
        paint.shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7B6BFF), Color(0xFF4A39E6)]).createShader(Offset.zero & s);
      }}
      c.drawRRect(rect, paint);
    }}
    final fill = Paint()..color = color..isAntiAlias = true;
    // bare glyph: centred on its own bounds and enlarged to fill the box; on a tile it keeps the approved proportions
    c.save();
    c.translate(s.width / 2, s.height / 2);
    c.scale(tile ? u : u * 1.4);
    c.translate(-60, -60);
"""
sx, sy, w, h, r = STEM
gx, gy, R, rr = RING
dart += f"""    c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH({sx:.3f}, {sy:.3f}, {w:.3f}, {h:.3f}), const Radius.circular({r:.3f})), fill);
    c.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addOval(Rect.fromCircle(center: const Offset({gx:.3f}, {gy:.3f}), radius: {R:.3f}))
        ..addOval(Rect.fromCircle(center: const Offset({gx:.3f}, {gy:.3f}), radius: {rr:.3f})),
      fill,
    );
    c.restore();
  }}

  @override
  bool shouldRepaint(_IbPainter old) => old.tile != tile || old.color != color || old.flat != flat;
}}
"""
write("lib/core/widgets/brand_mark.dart", dart)
print("ok")
