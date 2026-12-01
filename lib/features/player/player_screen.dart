import '../../core/icons/vk_icons.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../../core/widgets/components.dart';

/// Built-in player: double-tap to seek, speed control, loop, landscape toggle.
class PlayerScreen extends StatefulWidget {
  final String title;
  final String source; // content:// uri or a file path
  final bool isFile;
  final bool audio;
  final String? thumbnail;
  final Duration? startAt; // resume position (collections: "continue from last minute")
  final void Function(int positionMs, int durationMs)? onProgress;
  const PlayerScreen({
    super.key,
    required this.title,
    required this.source,
    this.isFile = false,
    this.audio = false,
    this.thumbnail,
    this.startAt,
    this.onProgress,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final VideoPlayerController _c;
  bool _ready = false;
  String? _err;
  bool _controls = true;
  Timer? _hide;
  double _speed = 1;
  bool _landscape = false;
  bool _loop = false;
  Timer? _report;

  void _emitProgress() {
    final cb = widget.onProgress;
    if (cb == null || !_ready) return;
    cb(_c.value.position.inMilliseconds, _c.value.duration.inMilliseconds);
  }

  @override
  void initState() {
    super.initState();
    _c = widget.isFile
        ? VideoPlayerController.file(File(widget.source))
        : VideoPlayerController.contentUri(Uri.parse(widget.source));
    _c.initialize().then((_) async {
      if (!mounted) return;
      final start = widget.startAt;
      if (start != null && start > Duration.zero && start < _c.value.duration) {
        await _c.seekTo(start);
      }
      if (!mounted) return;
      setState(() => _ready = true);
      _c.play();
      _scheduleHide();
      if (widget.onProgress != null) {
        _report = Timer.periodic(const Duration(seconds: 5), (_) => _emitProgress());
      }
    }).catchError((Object e) {
      if (mounted) setState(() => _err = e.toString());
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    _report?.cancel();
    _emitProgress();
    _c.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && _c.value.isPlaying) setState(() => _controls = false);
    });
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    if (_controls) _scheduleHide();
  }

  void _seek(int seconds) {
    final pos = _c.value.position + Duration(seconds: seconds);
    final max = _c.value.duration;
    _c.seekTo(pos < Duration.zero ? Duration.zero : (pos > max ? max : pos));
    _scheduleHide();
  }

  void _togglePlay() {
    _c.value.isPlaying ? _c.pause() : _c.play();
    _scheduleHide();
    setState(() {});
  }

  String _fmt(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          onDoubleTapDown: (d) {
            final w = MediaQuery.of(context).size.width;
            _seek(d.localPosition.dx < w / 2 ? -10 : 10);
          },
          onDoubleTap: () {},
          child: Stack(children: [
            Center(child: _body()),
            if (_controls) _overlay(),
          ]),
        ),
      ),
    );
  }

  Widget _body() {
    if (_err != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text('تعذر تشغيل الملف\n$_err', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
      );
    }
    if (!_ready) return const CircularProgressIndicator(color: Colors.white);
    if (widget.audio) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        MediaThumb(url: widget.thumbnail, width: 240, height: 240, audio: true),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(widget.title,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
        ),
      ]);
    }
    return AspectRatio(aspectRatio: _c.value.aspectRatio, child: VideoPlayer(_c));
  }

  Widget _overlay() {
    return Positioned.fill(
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black.withAlpha(170), Colors.transparent, Colors.transparent, Colors.black.withAlpha(190)],
            stops: const [0, 0.25, 0.7, 1],
          ),
        ),
        child: SafeArea(
          child: Column(children: [
            Row(children: [
              IconButton(icon: const Ico(VI.arrow_back_rounded, size: 22, color: Colors.white), onPressed: () => Navigator.pop(context)),
              Expanded(
                child: Text(widget.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ]),
            const Spacer(),
            if (_ready)
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(iconSize: 24, color: Colors.white, icon: const Ico(VI.replay_10_rounded), onPressed: () => _seek(-10)),
                const SizedBox(width: 12),
                IconButton(
                  iconSize: 44,
                  color: Colors.white,
                  icon: Ico(_c.value.isPlaying ? VI.pause_circle_filled_rounded : VI.play_circle_fill_rounded),
                  onPressed: _togglePlay,
                ),
                const SizedBox(width: 12),
                IconButton(iconSize: 24, color: Colors.white, icon: const Ico(VI.forward_10_rounded), onPressed: () => _seek(10)),
              ]),
            const Spacer(),
            if (_ready) _bottomBar(),
          ]),
        ),
      ),
    );
  }

  Widget _bottomBar() {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: _c,
      builder: (context, v, _) {
        final dur = v.duration.inMilliseconds;
        final pos = v.position.inMilliseconds.clamp(0, dur > 0 ? dur : 1);
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Column(children: [
            Row(children: [
              Text(_fmt(v.position), style: const TextStyle(color: Colors.white, fontSize: 12)),
              Expanded(
                child: Slider(
                  value: pos.toDouble(),
                  max: dur > 0 ? dur.toDouble() : 1,
                  activeColor: const Color(0xFFFCD535),
                  inactiveColor: Colors.white24,
                  onChanged: (x) => _c.seekTo(Duration(milliseconds: x.toInt())),
                  onChangeEnd: (_) => _scheduleHide(),
                ),
              ),
              Text(_fmt(v.duration), style: const TextStyle(color: Colors.white, fontSize: 12)),
            ]),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              PopupMenuButton<double>(
                initialValue: _speed,
                onSelected: (s) {
                  setState(() => _speed = s);
                  _c.setPlaybackSpeed(s);
                  _scheduleHide();
                },
                itemBuilder: (_) => [
                  for (final s in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]) PopupMenuItem<double>(value: s, child: Text('${s}x')),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(children: [
                    const Ico(VI.speed_rounded, color: Colors.white, size: 18),
                    const SizedBox(width: 6),
                    Text('${_speed}x', style: const TextStyle(color: Colors.white, fontSize: 13)),
                  ]),
                ),
              ),
              Row(children: [
                IconButton(
                  icon: Ico(VI.repeat_rounded, size: 22, color: _loop ? const Color(0xFF4A90E8) : Colors.white),
                  onPressed: () {
                    setState(() => _loop = !_loop);
                    _c.setLooping(_loop);
                  },
                ),
                if (!widget.audio)
                  IconButton(
                    icon: const Ico(VI.screen_rotation_rounded, size: 22, color: Colors.white),
                    onPressed: () {
                      setState(() => _landscape = !_landscape);
                      SystemChrome.setPreferredOrientations(
                        _landscape
                            ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
                            : [DeviceOrientation.portraitUp],
                      );
                    },
                  ),
              ]),
            ]),
          ]),
        );
      },
    );
  }
}
