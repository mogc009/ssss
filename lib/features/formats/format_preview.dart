import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';

/// Inline media is created only after a tap and is never handed off to a
/// background player. Closing or hiding this sheet stops the preview.
class FormatPreview extends StatefulWidget {
  final String? thumbnail;
  final String duration;
  final bool loading;
  final Future<Preview> Function()? source;
  final VideoPlayerController Function(Preview)? controllerFactory;

  const FormatPreview({
    super.key,
    this.thumbnail,
    this.duration = '',
    this.loading = false,
    this.source,
    this.controllerFactory,
  });

  @override
  State<FormatPreview> createState() => FormatPreviewState();
}

class FormatPreviewState extends State<FormatPreview>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  int _generation = 0;
  bool _pending = false, _visibleVideo = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) stop();
  }

  static VideoPlayerController _network(Preview value) {
    final uri = Uri.parse(value.url);
    if (!const {'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) {
      throw const FormatException('Preview requires an HTTP media source');
    }
    return VideoPlayerController.networkUrl(
      uri,
      httpHeaders: value.headers,
      formatHint: value.hls ? VideoFormat.hls : null,
    );
  }

  void _release() {
    ++_generation;
    final controller = _controller;
    _controller = null;
    if (controller != null)
      unawaited(controller.dispose().catchError((Object _) {}));
  }

  void stop() {
    if (!_pending && !_visibleVideo) return;
    _release();
    if (mounted)
      setState(() {
        _pending = false;
        _visibleVideo = false;
      });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _release();
    super.dispose();
  }

  Future<void> _start() async {
    final resolve = widget.source;
    if (resolve == null || _pending || _visibleVideo) return;
    final generation = ++_generation;
    setState(() {
      _pending = true;
      _error = null;
    });
    bool active() => mounted && generation == _generation;
    try {
      // Both stages share one deadline, so absent media cannot spin forever.
      await (() async {
        final source = await resolve();
        if (!active()) return;
        final controller = (widget.controllerFactory ?? _network)(source);
        _controller = controller;
        await controller.initialize();
        if (!active()) return;
        await controller.play();
        if (!active()) return;
        setState(() {
          _pending = false;
          _visibleVideo = true;
        });
      })().timeout(const Duration(seconds: 12));
    } catch (_) {
      if (!active()) return;
      _release();
      setState(() {
        _pending = false;
        _visibleVideo = false;
        _error = 'المعاينة مش متاحة دلوقتي. جرّب تاني أو كمّل التحميل.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final vk = context.vk;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final height = (constraints.maxWidth * .55)
                .clamp(110.0, 186.0)
                .toDouble();
            return ClipRRect(
              borderRadius: BorderRadius.circular(Rd.xl),
              child: SizedBox(
                width: double.infinity,
                height: height,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_visibleVideo && controller != null)
                      ColoredBox(
                        color: Colors.black,
                        child: Center(
                          child: AspectRatio(
                            aspectRatio: controller.value.aspectRatio,
                            child: VideoPlayer(controller),
                          ),
                        ),
                      )
                    else
                      MediaThumb(
                        url: widget.thumbnail,
                        width: constraints.maxWidth,
                        height: height,
                        badge: widget.duration.isEmpty ? null : widget.duration,
                      ),
                    if (_pending)
                      const ColoredBox(
                        color: Colors.black45,
                        child: Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        ),
                      )
                    else if (!_visibleVideo)
                      Center(
                        child: widget.source != null
                            ? FilledButton.tonalIcon(
                                key: const ValueKey('format-play-preview'),
                                onPressed: _start,
                                icon: const Ico(VI.play_arrow_rounded),
                                label: Text(
                                  _error == null
                                      ? 'معاينة الفيديو'
                                      : 'جرّب المعاينة تاني',
                                ),
                              )
                            : DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Colors.black54,
                                  borderRadius: BorderRadius.circular(Rd.lg),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: Sp.md,
                                    vertical: Sp.sm,
                                  ),
                                  child: Text(
                                    widget.loading
                                        ? 'بنجهّز الخيارات'
                                        : 'المعاينة غير متاحة',
                                    style: context.tt.labelMedium?.copyWith(
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    if (_pending || _visibleVideo)
                      PositionedDirectional(
                        top: Sp.xs,
                        end: Sp.xs,
                        child: IconButton.filled(
                          key: const ValueKey('format-stop-preview'),
                          tooltip: _pending
                              ? 'إلغاء تجهيز المعاينة'
                              : 'إغلاق المعاينة',
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black54,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: stop,
                          icon: const Ico(VI.close_rounded),
                        ),
                      ),
                    if (_visibleVideo && controller != null)
                      Positioned(
                        left: Sp.xs,
                        right: Sp.xs,
                        bottom: Sp.xs,
                        child: ColoredBox(
                          color: Colors.black54,
                          child: Row(
                            children: [
                              ValueListenableBuilder(
                                valueListenable: controller,
                                builder: (context, state, _) => IconButton(
                                  tooltip: state.isPlaying
                                      ? 'إيقاف مؤقت'
                                      : 'تشغيل المعاينة',
                                  color: Colors.white,
                                  onPressed: () {
                                    if (state.isPlaying) {
                                      unawaited(
                                        controller.pause().catchError(
                                          (Object _) {},
                                        ),
                                      );
                                    } else {
                                      unawaited(
                                        controller.play().catchError(
                                          (Object _) {},
                                        ),
                                      );
                                    }
                                  },
                                  icon: Ico(
                                    state.isPlaying
                                        ? VI.pause_rounded
                                        : VI.play_arrow_rounded,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: VideoProgressIndicator(
                                  controller,
                                  allowScrubbing: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: Sp.xs),
            child: Text(
              _error!,
              style: context.tt.bodySmall?.copyWith(color: vk.danger),
            ),
          ),
      ],
    );
  }
}
