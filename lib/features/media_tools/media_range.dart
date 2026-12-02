import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../../core/diagnostics/logger.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';

/// Scissors, drawn on the same 24-grid as the rest of the icon set.
const kScissors = VIcon('M4 6.5a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0 -5 0zM4 17.5a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0 -5 0zM8 8l12 10M8 16L20 6');

const kMinus = VIcon('M5 12h14', w: 2);

const _channel = MethodChannel('vidora/engine');

/// One call into the native cutting / ringtone helper.
Future<T?> mediaTools<T>(String op, [Map<String, Object?> args = const {}]) =>
    _channel.invokeMethod<T>('mediaTools', {'op': op, ...args});

/// The real reason a native media operation failed. The native side already words its errors in Arabic
/// ("تعذر القص: ..."), so those are shown as they are instead of the generic "تعذر تنفيذ العملية".
String toolError(Object e) {
  final raw = rawError(e);
  DiagLog.add('media', raw);
  final first = raw.split(' <- ').first;
  final msg = first.replaceFirst(RegExp(r'^[A-Za-z_.]+(Exception|Error): '), '').trim();
  if (RegExp(r'[\u0600-\u06FF]').hasMatch(msg)) return msg;
  if (msg.toLowerCase().contains('recoverablesecurity') || msg.toLowerCase().contains('securityexception')) {
    return 'مفيش صلاحية على الملف ده';
  }
  return friendlyError(e);
}

/// m:ss.t (tenths of a second), always left-to-right.
String fmtMs(int ms) {
  final t = (ms / 100).round();
  final m = t ~/ 600;
  final s = (t % 600) ~/ 10;
  return '$m:${s.toString().padLeft(2, '0')}.${t % 10}';
}

/// Accepts "1:23.4", "83.4" or "83"; returns null if unreadable.
int? parseMs(String raw) {
  final text = raw.trim().replaceAll(',', '.');
  if (text.isEmpty) return null;
  final parts = text.split(':');
  if (parts.length > 2) return null;
  final seconds = double.tryParse(parts.last);
  if (seconds == null) return null;
  final minutes = parts.length == 2 ? int.tryParse(parts.first) : 0;
  if (minutes == null) return null;
  return ((minutes * 60 + seconds) * 1000).round();
}

/// Range selector with a preview player and exact time fields.
/// Reports the chosen range through [onChanged] (also once when the media is ready).
class TrimEditor extends StatefulWidget {
  final String path;
  final bool isVideo;
  final int maxMs; // 0 = no limit
  final void Function(int startMs, int endMs) onChanged;
  const TrimEditor({super.key, required this.path, required this.isVideo, required this.onChanged, this.maxMs = 0});

  @override
  State<TrimEditor> createState() => _TrimEditorState();
}

class _TrimEditorState extends State<TrimEditor> {
  VideoPlayerController? _c;
  int _dur = 0;
  int _s = 0;
  int _e = 0;
  bool _ready = false;
  bool _playing = false;
  int _pos = 0;
  Object? _err;
  static const _minGap = 300;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      final p = widget.path;
      final c = p.startsWith('content://') ? VideoPlayerController.contentUri(Uri.parse(p)) : VideoPlayerController.file(File(p.replaceFirst('file://', '')));
      _c = c;
      await c.initialize();
      var d = c.value.duration.inMilliseconds;
      if (d <= 0) d = (await mediaTools<num>('duration', {'uri': p}))?.toInt() ?? 0;
      if (!mounted) return;
      if (d <= 0) throw Exception('مش قادر أعرف مدة الملف');
      c.addListener(_tick);
      setState(() {
        _dur = d;
        _s = 0;
        _e = widget.maxMs > 0 ? d.clamp(0, widget.maxMs) : d;
        _ready = true;
      });
      widget.onChanged(_s, _e);
    } catch (e) {
      if (mounted) setState(() => _err = e);
    }
  }

  @override
  void didUpdateWidget(TrimEditor old) {
    super.didUpdateWidget(old);
    if (_ready && widget.maxMs != old.maxMs && widget.maxMs > 0 && _e - _s > widget.maxMs) {
      setState(() => _e = _s + widget.maxMs);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onChanged(_s, _e);
      });
    }
  }

  void _tick() {
    final c = _c;
    if (c == null || !mounted) return;
    final pos = c.value.position.inMilliseconds;
    final playing = c.value.isPlaying;
    if (playing && pos >= _e) {
      c.pause();
      c.seekTo(Duration(milliseconds: _s));
      setState(() {
        _playing = false;
        _pos = _s;
      });
      return;
    }
    if (playing != _playing || (playing && (pos - _pos).abs() > 80)) {
      setState(() {
        _playing = playing;
        _pos = pos;
      });
    }
  }

  @override
  void dispose() {
    _c?.removeListener(_tick);
    _c?.dispose();
    super.dispose();
  }

  void _set(int s, int e, {bool movedStart = true}) {
    s = s.clamp(0, _dur - _minGap);
    e = e.clamp(s + _minGap, _dur);
    final cap = widget.maxMs;
    if (cap > 0 && e - s > cap) {
      if (movedStart) {
        e = s + cap;
      } else {
        s = e - cap;
      }
    }
    setState(() {
      _s = s;
      _e = e;
    });
    widget.onChanged(_s, _e);
  }

  Future<void> _toggle() async {
    final c = _c;
    if (c == null) return;
    if (c.value.isPlaying) {
      await c.pause();
      return;
    }
    final pos = c.value.position.inMilliseconds;
    if (pos < _s || pos >= _e - 100) await c.seekTo(Duration(milliseconds: _s));
    await c.play();
  }

  Future<void> _typed(bool start) async {
    final ctl = TextEditingController(text: fmtMs(start ? _s : _e));
    final v = await showDialog<int?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(start ? 'بداية القص' : 'نهاية القص'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          textDirection: TextDirection.ltr,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(hintText: 'مثال 1:23.5'),
          onSubmitted: (t) => Navigator.pop(ctx, parseMs(t)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, parseMs(ctl.text)), child: const Text('تمام')),
        ],
      ),
    );
    if (v == null) return;
    if (start) {
      _set(v, _e, movedStart: true);
    } else {
      _set(_s, v, movedStart: false);
    }
    _c?.seekTo(Duration(milliseconds: _s));
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    if (_err != null) {
      return Padding(
        padding: const EdgeInsets.all(Sp.lg),
        child: Text(toolError(_err!), style: context.tt.bodyMedium?.copyWith(color: vk.danger)),
      );
    }
    if (!_ready) {
      return const SizedBox(height: 160, child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4))));
    }
    final c = _c!;
    final len = _e - _s;
    final progress = len <= 0 ? 0.0 : ((_pos - _s) / len).clamp(0.0, 1.0);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.isVideo && c.value.aspectRatio > 0)
        ClipRRect(
          borderRadius: BorderRadius.circular(Rd.lg),
          child: Container(
            color: Colors.black,
            height: 170,
            child: Center(child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c))),
          ),
        ),
      if (widget.isVideo) const SizedBox(height: Sp.md),
      Row(children: [
        InkResponse(
          onTap: _toggle,
          radius: 28,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: vk.primary, shape: BoxShape.circle),
            child: Center(child: Ico(_playing ? VI.pause_rounded : VI.play_arrow_rounded, size: 22, color: vk.onPrimary)),
          ),
        ),
        const SizedBox(width: Sp.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('المقطع المحدد', style: context.tt.labelMedium?.copyWith(color: vk.textSecondary)),
            const SizedBox(height: 2),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text('${fmtMs(len)}  من  ${fmtMs(_dur)}', style: context.tt.titleSmall),
            ),
          ]),
        ),
      ]),
      const SizedBox(height: Sp.sm),
      Directionality(
        textDirection: TextDirection.ltr,
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            activeTrackColor: vk.primary,
            inactiveTrackColor: vk.borderStrong,
            thumbColor: vk.primary,
            overlayColor: vk.primary.withOpacity(.12),
            rangeThumbShape: const RoundRangeSliderThumbShape(enabledThumbRadius: 9),
            rangeTrackShape: const RoundedRectRangeSliderTrackShape(),
          ),
          child: RangeSlider(
            min: 0,
            max: _dur.toDouble(),
            values: RangeValues(_s.toDouble(), _e.toDouble()),
            onChanged: (v) {
              final movedStart = (v.start - _s).abs() > (v.end - _e).abs();
              _set(v.start.round(), v.end.round(), movedStart: movedStart);
            },
            onChangeEnd: (_) => c.seekTo(Duration(milliseconds: _s)),
          ),
        ),
      ),
      ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(value: progress, minHeight: 2, color: vk.accent, backgroundColor: vk.separator),
      ),
      const SizedBox(height: Sp.md),
      Row(children: [
        Expanded(child: _Stepper(label: 'من', ms: _s, onTap: () => _typed(true), onStep: (d) => _set(_s + d, _e, movedStart: true))),
        const SizedBox(width: Sp.sm),
        Expanded(child: _Stepper(label: 'إلى', ms: _e, onTap: () => _typed(false), onStep: (d) => _set(_s, _e + d, movedStart: false))),
      ]),
    ]);
  }
}

class _Stepper extends StatelessWidget {
  final String label;
  final int ms;
  final VoidCallback onTap;
  final void Function(int delta) onStep;
  const _Stepper({required this.label, required this.ms, required this.onTap, required this.onStep});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    Widget btn(VIcon i, int d) => InkResponse(
          onTap: () {
            HapticFeedback.selectionClick();
            onStep(d);
          },
          radius: 22,
          child: SizedBox(width: 36, height: 40, child: Center(child: Ico(i, size: 18, color: vk.textSecondary))),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Sp.xs),
      decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
      child: Row(children: [
        btn(VI.add_rounded, 500),
        Expanded(
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(Rd.md),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(label, style: context.tt.labelSmall?.copyWith(color: vk.textTertiary)),
                Directionality(textDirection: TextDirection.ltr, child: Text(fmtMs(ms), style: context.tt.titleSmall)),
              ]),
            ),
          ),
        ),
        btn(kMinus, -500),
      ]),
    );
  }
}
