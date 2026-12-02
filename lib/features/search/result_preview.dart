import 'dart:async';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';

/// Only one search result plays at a time: starting another one stops the previous.
class PreviewHub {
  PreviewHub._();
  static final ValueNotifier<String?> active = ValueNotifier<String?>(null);
}

/// A small inline player for a search result: play / pause on the picture and a thin seek bar,
/// so a video can be checked before it is downloaded. The stream is resolved only on tap and the
/// player is released when another preview starts, when the row scrolls away or the page closes.
class ResultPreview extends StatefulWidget {
  final String url;
  final String? thumbnail;
  final String? badge;
  final double width, height;

  /// Called when the preview stops so the row can shrink back.
  final ValueChanged<bool>? onActive;
  const ResultPreview({super.key, required this.url, this.thumbnail, this.badge, this.width = 116, this.height = 66, this.onActive});

  @override
  State<ResultPreview> createState() => _ResultPreviewState();
}

class _ResultPreviewState extends State<ResultPreview> {
  VideoPlayerController? _vc;
  bool _loading = false;
  bool _failed = false;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    PreviewHub.active.addListener(_onHub);
  }

  void _onHub() {
    if (PreviewHub.active.value != widget.url && (_vc != null || _loading)) _stop();
  }

  @override
  void dispose() {
    PreviewHub.active.removeListener(_onHub);
    _token++;
    final c = _vc;
    _vc = null;
    c?.removeListener(_tick);
    c?.dispose();
    if (PreviewHub.active.value == widget.url) PreviewHub.active.value = null;
    super.dispose();
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  void _stop() {
    _token++;
    final c = _vc;
    _vc = null;
    c?.removeListener(_tick);
    c?.dispose();
    if (mounted) {
      setState(() {
        _loading = false;
        _failed = false;
      });
      widget.onActive?.call(false);
    }
  }

  Future<void> _start() async {
    PreviewHub.active.value = widget.url;
    final token = ++_token;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final s = await Engine.previewStream(widget.url).timeout(const Duration(seconds: 40));
      if (!mounted || token != _token) return;
      final c = VideoPlayerController.networkUrl(Uri.parse(s.url), httpHeaders: s.headers);
      await c.initialize();
      if (!mounted || token != _token) {
        await c.dispose();
        return;
      }
      c.addListener(_tick);
      await c.setLooping(false);
      await c.play();
      setState(() {
        _vc = c;
        _loading = false;
      });
      widget.onActive?.call(true);
    } catch (_) {
      if (!mounted || token != _token) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('مقدرتش أشغّل المعاينة، جرّب التحميل مباشرة')));
    }
  }

  void _toggle() {
    final c = _vc;
    if (c == null) return;
    c.value.isPlaying ? c.pause() : c.play();
  }

  @override
  Widget build(BuildContext context) {
    final c = _vc;
    if (c == null) return _thumb(context);
    return _player(context, c);
  }

  /// Collapsed state: the picture with a small play button.
  Widget _thumb(BuildContext context) {
    final vk = context.vk;
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Stack(children: [
        MediaThumb(url: widget.thumbnail, width: widget.width, height: widget.height, badge: widget.badge),
        Positioned.fill(
          child: Center(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _loading ? null : _start,
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: 0.85), width: 1)),
                child: _loading
                    ? const Padding(padding: EdgeInsets.all(7), child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Ico(_failed ? VI.refresh_rounded : VI.play_arrow_rounded, size: 16, color: Colors.white),
              ),
            ),
          ),
        ),
        if (_failed) Positioned(top: 0, left: 0, right: 0, child: Container(height: 2, color: vk.danger)),
      ]),
    );
  }

  /// Expanded state: a 16:9 player with play / pause, a thin seek bar and a close button.
  Widget _player(BuildContext context, VideoPlayerController c) {
    final vk = context.vk;
    final v = c.value;
    final playing = v.isPlaying;
    return ClipRRect(
      borderRadius: BorderRadius.circular(Rd.lg),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: Colors.black),
          Center(child: AspectRatio(aspectRatio: v.aspectRatio <= 0 ? 16 / 9 : v.aspectRatio, child: VideoPlayer(c))),
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggle,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 150),
                opacity: playing ? 0 : 1,
                child: Center(
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), shape: BoxShape.circle),
                    child: Ico(VI.play_arrow_rounded, size: 24, color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            top: 6,
            end: 6,
            child: GestureDetector(
              onTap: () {
                if (PreviewHub.active.value == widget.url) PreviewHub.active.value = null;
                _stop();
              },
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), shape: BoxShape.circle),
                child: const Ico(VI.close_rounded, size: 16, color: Colors.white),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 14, 10, 0),
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xAA000000)])),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Text(_fmt(v.position), style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Text(_fmt(v.duration), style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
                ]),
                VideoProgressIndicator(
                  c,
                  allowScrubbing: true,
                  padding: const EdgeInsets.only(top: 4, bottom: 6),
                  colors: VideoProgressColors(playedColor: vk.primary, bufferedColor: Colors.white38, backgroundColor: Colors.white24),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  static String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(d.inHours > 0 ? 2 : 1, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }
}
