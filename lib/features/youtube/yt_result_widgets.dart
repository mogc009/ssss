import 'package:flutter/material.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'yt_api.dart';
import 'yt_channel_screen.dart';
import 'yt_channel_widgets.dart';
import 'yt_watch_screen.dart';

/// Thumbs-up (the icon set has none): drawn on the same 24 grid as the others.
const VIcon ytLikeIcon = VIcon('M7 11v9H4v-9zM7 11l4-8c2 0 3 1.5 2.5 3.5L13 9h6a2 2 0 0 1 2 2.4l-1.3 6.5A2 2 0 0 1 17.7 19H7');

/// Opens the in-app video page (plays the video, related videos below it).
void openYtVideo(BuildContext context, YtVideo v) {
  final startup = Stopwatch()..start();
  Navigator.push(context, MaterialPageRoute<void>(builder: (_) => YtWatchScreen(video: v, startup: startup)));
}

/// Opens a channel page from a video / search result. Does nothing when the channel is unknown.
void openYtChannel(BuildContext context, YtChannel c) {
  if (c.id.isEmpty) return;
  Navigator.push(context, MaterialPageRoute<void>(builder: (_) => YtChannelScreen(channel: c)));
}

/// "2.1 مليون مشاهدة · قبل 3 أشهر" and friends, skipping empty parts.
String ytMeta(YtVideo v) => [v.views, v.published].where((e) => e.isNotEmpty).join(' · ');

/// A search / related result in the YouTube layout: big picture with the length, then the channel
/// picture + title + "channel · views · when". Tapping the picture or title plays it; tapping the
/// channel opens the channel page.
class YtResultCard extends StatelessWidget {
  final YtVideo video;
  final VoidCallback onOpen;
  final VoidCallback? onChannel, onDownload, onListen;
  const YtResultCard({super.key, required this.video, required this.onOpen, this.onChannel, this.onDownload, this.onListen});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final v = video;
    final d = fmtDuration(v.duration > 0 ? v.duration : null);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Sp.lg, 0, Sp.lg, Sp.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          onTap: onOpen,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Rd.xl),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(fit: StackFit.expand, children: [
                MediaThumb(url: v.thumbnail, width: double.infinity, height: double.infinity),
                if (v.isShort)
                  PositionedDirectional(
                    top: 8,
                    start: 8,
                    child: _badge('Short', vk.primary, vk.onPrimary),
                  ),
                if (d.isNotEmpty) PositionedDirectional(end: 8, bottom: 8, child: _badge(d, const Color(0xB8000000), Colors.white)),
                PositionedDirectional(
                  start: 8,
                  bottom: 8,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: const BoxDecoration(color: Color(0xA6000000), shape: BoxShape.circle),
                    child: const Ico(VI.play_arrow_rounded, size: 16, color: Colors.white),
                  ),
                ),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          GestureDetector(onTap: onChannel, child: YtAvatar(v.avatar, radius: 17)),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpen,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.4)),
                const SizedBox(height: 3),
                Text.rich(
                  TextSpan(children: [
                    if (v.channel.isNotEmpty) TextSpan(text: v.channel, style: TextStyle(color: onChannel == null ? null : vk.accent)),
                    if (ytMeta(v).isNotEmpty) TextSpan(text: '${v.channel.isEmpty ? '' : ' · '}${ytMeta(v)}'),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.bodySmall?.copyWith(color: vk.textSecondary),
                ),
              ]),
            ),
          ),
          if (onListen != null) _tiny(context, VI.headphones_rounded, 'استماع صوت فقط', onListen!, vk.textSecondary),
          if (onDownload != null) _tiny(context, VI.download_rounded, 'تحميل', onDownload!, vk.accent),
        ]),
      ]),
    );
  }

  static Widget _badge(String t, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
        child: Text(t, style: TextStyle(color: fg, fontSize: 10.5, fontWeight: FontWeight.w700)),
      );

  static Widget _tiny(BuildContext context, VIcon icon, String tip, VoidCallback tap, Color color) => InkResponse(
        radius: 22,
        onTap: tap,
        child: Tooltip(message: tip, child: SizedBox(width: 34, height: 34, child: Center(child: Ico(icon, size: 18, color: color)))),
      );
}

/// A compact related-video row (picture on the side) for the watch page.
class YtRelatedRow extends StatelessWidget {
  final YtVideo video;
  final VoidCallback onOpen;
  final VoidCallback? onDownload;
  const YtRelatedRow({super.key, required this.video, required this.onOpen, this.onDownload});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final v = video;
    final d = fmtDuration(v.duration > 0 ? v.duration : null);
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 140,
            height: 79,
            child: Stack(children: [
              MediaThumb(url: v.thumbnail, width: 140, height: 79, badge: d.isEmpty ? null : d),
              if (v.isShort)
                PositionedDirectional(
                  top: 5,
                  start: 5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(color: vk.primary, borderRadius: BorderRadius.circular(5)),
                    child: Text('Short', style: TextStyle(color: vk.onPrimary, fontSize: 9.5, fontWeight: FontWeight.w700)),
                  ),
                ),
            ]),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(fontWeight: FontWeight.w700, height: 1.35)),
              const SizedBox(height: 3),
              Text([v.channel, ytMeta(v)].where((e) => e.isNotEmpty).join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(color: vk.textSecondary)),
            ]),
          ),
          if (onDownload != null)
            InkResponse(
              radius: 20,
              onTap: onDownload,
              child: const Tooltip(message: 'تحميل', child: SizedBox(width: 32, height: 32, child: Center(child: Ico(VI.download_rounded, size: 17)))),
            ),
        ]),
      ),
    );
  }
}

/// A vertical short in a horizontal row / grid.
class YtShortTile extends StatelessWidget {
  final YtVideo video;
  final VoidCallback onTap;
  final double width;
  const YtShortTile({super.key, required this.video, required this.onTap, this.width = 104});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Rd.lg),
            child: AspectRatio(aspectRatio: 9 / 16, child: MediaThumb(url: video.thumbnail, width: double.infinity, height: double.infinity)),
          ),
          const SizedBox(height: 5),
          Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.labelMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.3)),
          if (video.views.isNotEmpty) Text(video.views, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(color: vk.textSecondary)),
        ]),
      ),
    );
  }
}

/// A channel in a row of channels (round picture + name + subscribers).
class YtChannelChip extends StatelessWidget {
  final YtChannel channel;
  final VoidCallback onTap;
  const YtChannelChip({super.key, required this.channel, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 86,
        child: Column(children: [
          YtAvatar(channel.thumbnail, radius: 32),
          const SizedBox(height: 6),
          Text(channel.title, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: context.tt.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
          if (channel.subs.isNotEmpty) Text(channel.subs, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(color: vk.textSecondary, fontSize: 10)),
        ]),
      ),
    );
  }
}

/// A channel as a full row (the "Channels" tab).
class YtChannelRowTile extends StatelessWidget {
  final YtChannel channel;
  final VoidCallback onTap;
  const YtChannelRowTile({super.key, required this.channel, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: 10),
        child: Row(children: [
          YtAvatar(channel.thumbnail, radius: 30),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(channel.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
              if (channel.subs.isNotEmpty) Text(channel.subs, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
            ]),
          ),
          Ico(VI.chevron_left_rounded, size: 18, color: vk.textSecondary),
        ]),
      ),
    );
  }
}
