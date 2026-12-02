import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'yt_api.dart';
import 'yt_channel_api.dart';
import 'yt_time.dart';

String _fix(String u) => u.startsWith('//') ? 'https:$u' : u;

class YtAvatar extends StatelessWidget {
  final String url;
  final double radius;
  const YtAvatar(this.url, {super.key, this.radius = 18});
  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return CircleAvatar(radius: radius, backgroundColor: vk.surfaceAlt, backgroundImage: url.isEmpty ? null : NetworkImage(_fix(url)));
  }
}

/// A compact upload row: thumbnail with duration, title, relative + approximate publish date.
class YtCompactRow extends StatelessWidget {
  final YtVideo video;
  final VoidCallback onTap;
  final VoidCallback? onDownload, onListen;
  const YtCompactRow({super.key, required this.video, required this.onTap, this.onDownload, this.onListen});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final d = fmtDuration(video.duration > 0 ? video.duration : null);
    final when = publishedLabel(video.published, parsePublished(video.published));
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Rd.lg),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Rd.lg),
            child: SizedBox(
              width: 120,
              height: 68,
              child: Stack(fit: StackFit.expand, children: [
                Image.network(video.thumbnail, fit: BoxFit.cover, cacheWidth: 360, errorBuilder: (_, __, ___) => Container(color: vk.surfaceAlt)),
                if (d.isNotEmpty)
                  Positioned(
                    left: 5,
                    bottom: 5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.72), borderRadius: BorderRadius.circular(5)),
                      child: Text(d, style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600)),
                    ),
                  ),
              ]),
            ),
          ),
          const SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.35)),
              const SizedBox(height: 3),
              if (when.isNotEmpty) Text(when, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(color: vk.textSecondary)),
              if (video.views.isNotEmpty) Text(video.views, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(color: vk.textTertiary)),
            ]),
          ),
          if (onDownload != null)
            IconButton(visualDensity: VisualDensity.compact, tooltip: 'تحميل', icon: Ico(VI.download_rounded, size: 18, color: vk.accent), onPressed: onDownload),
          if (onListen != null)
            IconButton(visualDensity: VisualDensity.compact, tooltip: 'استماع', icon: Ico(VI.headphones_rounded, size: 18, color: vk.textSecondary), onPressed: onListen),
        ]),
      ),
    );
  }
}

class YtCompactSkeleton extends StatelessWidget {
  const YtCompactSkeleton({super.key});
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          VkSkeleton(width: 120, height: 68, radius: Rd.lg),
          SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              VkSkeleton(height: 13),
              SizedBox(height: 7),
              VkSkeleton(width: 140, height: 11),
              SizedBox(height: 7),
              VkSkeleton(width: 80, height: 11),
            ]),
          ),
        ]),
      );
}

/// Shown when the saved Google session was rejected.
class YtReauthCard extends StatelessWidget {
  final VoidCallback onSignIn;
  const YtReauthCard({super.key, required this.onSignIn});
  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Container(
      padding: const EdgeInsets.all(Sp.lg),
      decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.xl)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Ico(VI.person_rounded, size: 22, color: vk.accent),
          const SizedBox(width: Sp.sm),
          Expanded(child: Text('انتهت جلسة حساب Google', style: context.tt.titleSmall)),
        ]),
        const SizedBox(height: Sp.xs),
        Text('سجّل الدخول تاني عشان قنواتك واشتراكاتك تظهر.', style: context.tt.bodySmall),
        const SizedBox(height: Sp.md),
        VkButton(label: 'تسجيل الدخول', expand: false, onPressed: onSignIn),
      ]),
    );
  }
}

// ====================================================================== channel page pieces

/// A horizontal card of a channel shelf: 16:9 cover with duration, a small download button, title and meta.
class YtHCard extends StatelessWidget {
  final YtVideo video;
  final VoidCallback onTap;
  final VoidCallback? onDownload;
  const YtHCard({super.key, required this.video, required this.onTap, this.onDownload});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final d = fmtDuration(video.duration > 0 ? video.duration : null);
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 190,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Rd.lg),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(fit: StackFit.expand, children: [
                Image.network(video.thumbnail, fit: BoxFit.cover, cacheWidth: 400, errorBuilder: (_, __, ___) => Container(color: vk.surfaceAlt)),
                if (d.isNotEmpty)
                  Positioned(
                    left: 5,
                    bottom: 5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.72), borderRadius: BorderRadius.circular(5)),
                      child: Text(d, style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600)),
                    ),
                  ),
                if (onDownload != null)
                  PositionedDirectional(
                    top: 5,
                    end: 5,
                    child: GestureDetector(
                      onTap: onDownload,
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), shape: BoxShape.circle),
                        child: const Ico(VI.download_rounded, size: 13, color: Colors.white),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(fontWeight: FontWeight.w700, height: 1.3)),
          if (video.meta.isNotEmpty) Text(video.meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(color: vk.textSecondary)),
        ]),
      ),
    );
  }
}

/// A vertical (9:16) short card with its title and views.
class YtShortCard extends StatelessWidget {
  final YtVideo video;
  final VoidCallback onTap;
  final double? width;
  const YtShortCard({super.key, required this.video, required this.onTap, this.width});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Rd.lg),
            child: AspectRatio(
              aspectRatio: 9 / 15,
              child: Image.network(video.thumbnail, fit: BoxFit.cover, cacheWidth: 300, errorBuilder: (_, __, ___) => Container(color: vk.surfaceAlt)),
            ),
          ),
          const SizedBox(height: 5),
          Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.labelMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.3)),
          if (video.views.isNotEmpty) Text(video.views, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(color: vk.textSecondary)),
        ]),
      ),
    );
  }
}

/// The underlined tab strip of the channel page (pinned under the header).
class YtTabsDelegate extends SliverPersistentHeaderDelegate {
  final List<(String, String)> tabs; // (kind, label)
  final String selected;
  final ValueChanged<String> onSelect;
  const YtTabsDelegate({required this.tabs, required this.selected, required this.onSelect});

  @override
  double get minExtent => 44;
  @override
  double get maxExtent => 44;
  @override
  bool shouldRebuild(covariant YtTabsDelegate old) => old.selected != selected || old.tabs.length != tabs.length;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final vk = context.vk;
    return Container(
      decoration: BoxDecoration(color: vk.bg, border: Border(bottom: BorderSide(color: vk.separator))),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Sp.md),
        child: Row(children: [
          for (final t in tabs)
            GestureDetector(
              onTap: () => onSelect(t.$1),
              behavior: HitTestBehavior.opaque,
              child: Container(
                height: 44,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: Sp.md),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: selected == t.$1 ? vk.accent : Colors.transparent, width: 2))),
                child: Text(t.$2,
                    style: context.tt.labelLarge?.copyWith(
                      color: selected == t.$1 ? vk.accent : vk.textSecondary,
                      fontWeight: selected == t.$1 ? FontWeight.w800 : FontWeight.w500,
                    )),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Text whose http(s) links can be tapped (opens the phone's browser).
class YtLinkedText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  const YtLinkedText(this.text, {super.key, this.style});
  @override
  State<YtLinkedText> createState() => _YtLinkedTextState();
}

class _YtLinkedTextState extends State<YtLinkedText> {
  final _rec = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final r in _rec) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _rec) {
      r.dispose();
    }
    _rec.clear();
    final vk = context.vk;
    final spans = <InlineSpan>[];
    var last = 0;
    final t = widget.text;
    for (final m in RegExp(r'https?://[^\s<>"]+').allMatches(t)) {
      final raw = m.group(0)!;
      final trimmed = raw.replaceAll(RegExp(r'[\)\]\}\.,;:!؟،]+$'), '');
      final end = m.start + trimmed.length;
      if (m.start > last) spans.add(TextSpan(text: t.substring(last, m.start)));
      final url = ytUnwrapRedirect(trimmed);
      final rec = TapGestureRecognizer()..onTap = () => YtChannelApi.openLink(url);
      _rec.add(rec);
      spans.add(TextSpan(text: trimmed, style: TextStyle(color: vk.accent, decoration: TextDecoration.underline), recognizer: rec));
      last = end;
    }
    if (last < t.length) spans.add(TextSpan(text: t.substring(last)));
    return Text.rich(TextSpan(children: spans), style: widget.style);
  }
}

/// Everything the About panel shows: description, stats and external links.
class YtChannelAbout extends StatelessWidget {
  final YtChannelInfo info;
  final bool loading;
  const YtChannelAbout({super.key, required this.info, this.loading = false});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    Widget stat(VIcon icon, String label, String value) => value.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Ico(icon, size: 18, color: vk.textSecondary),
              const SizedBox(width: Sp.md),
              Text('$label: ', style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
              Expanded(child: Text(value, style: context.tt.bodySmall?.copyWith(fontWeight: FontWeight.w600))),
            ]),
          );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (info.description.isNotEmpty) ...[
        Text('الوصف', style: context.tt.titleSmall),
        const SizedBox(height: Sp.sm),
        YtLinkedText(info.description, style: context.tt.bodyMedium?.copyWith(height: 1.6)),
        const SizedBox(height: Sp.lg),
      ],
      if (info.links.isNotEmpty) ...[
        Text('الروابط', style: context.tt.titleSmall),
        const SizedBox(height: Sp.xs),
        for (final l in info.links)
          InkWell(
            onTap: () => YtChannelApi.openLink(l.url),
            borderRadius: BorderRadius.circular(Rd.md),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                Ico(VI.link_rounded, size: 18, color: vk.accent),
                const SizedBox(width: Sp.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(l.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
                    Text(l.url, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(color: vk.accent)),
                  ]),
                ),
              ]),
            ),
          ),
        const SizedBox(height: Sp.md),
      ],
      Text('معلومات', style: context.tt.titleSmall),
      const SizedBox(height: Sp.xs),
      stat(VI.person_rounded, 'المشتركون', info.subs),
      stat(VI.video_library_rounded, 'الفيديوهات', info.videoCount),
      stat(VI.ondemand_video_rounded, 'المشاهدات', info.views),
      stat(VI.calendar_rounded, 'انضم', info.joined),
      stat(VI.public_rounded, 'الدولة', info.country),
      if (loading) const Padding(padding: EdgeInsets.only(top: Sp.md), child: LinearProgressIndicator(minHeight: 2)),
    ]);
  }
}
