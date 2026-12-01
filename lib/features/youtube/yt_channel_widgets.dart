import 'package:flutter/material.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'yt_api.dart';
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
