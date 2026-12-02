import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'yt_api.dart';
import 'yt_channel_widgets.dart';
import 'yt_description.dart';
import 'yt_result_widgets.dart';

/// Everything about the video in one bottom sheet: numbers, the full description with its links
/// (addresses open in the browser tab, timestamps seek the player, hashtags search, other videos play),
/// the channel with its subscribe button, and the download / copy link / open in YouTube buttons.
Future<void> showYtMoreSheet(
  BuildContext context, {
  required YtVideo video,
  required YtWatchDetails details,
  required ValueChanged<YtDescPart> onPart,
  required VoidCallback onDownload,
  required VoidCallback onChannel,
  required VoidCallback onSubscribe,
  required bool subscribed,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _MoreSheet(
      video: video,
      details: details,
      onPart: (p) {
        Navigator.pop(ctx);
        onPart(p);
      },
      onDownload: () {
        Navigator.pop(ctx);
        onDownload();
      },
      onChannel: () {
        Navigator.pop(ctx);
        onChannel();
      },
      onSubscribe: onSubscribe,
      subscribed: subscribed,
    ),
  );
}

class _MoreSheet extends StatefulWidget {
  final YtVideo video;
  final YtWatchDetails details;
  final ValueChanged<YtDescPart> onPart;
  final VoidCallback onDownload, onChannel, onSubscribe;
  final bool subscribed;
  const _MoreSheet({required this.video, required this.details, required this.onPart, required this.onDownload, required this.onChannel, required this.onSubscribe, required this.subscribed});

  @override
  State<_MoreSheet> createState() => _MoreSheetState();
}

class _MoreSheetState extends State<_MoreSheet> {
  final _recognizers = <TapGestureRecognizer>[];
  late bool _sub = widget.subscribed;

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  Widget _stat(BuildContext context, String big, String small) {
    final vk = context.vk;
    return Expanded(
      child: Column(children: [
        Text(big.isEmpty ? '—' : big, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(small, style: context.tt.labelSmall?.copyWith(color: vk.textSecondary)),
      ]),
    );
  }

  /// "٢٫١ مليون مشاهدة" -> "٢٫١ مليون" (the unit goes under the number).
  static String _number(String s) => s.replaceAll(RegExp(r'\s*(مشاهدة|مشاهدات|views?)\s*', caseSensitive: false), '').trim();

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final d = widget.details;
    final parts = splitDescription(d.description);
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
    final spans = <InlineSpan>[
      for (final p in parts)
        if (!p.tappable)
          TextSpan(text: p.text)
        else
          TextSpan(
            text: p.text,
            style: TextStyle(color: vk.accent, fontWeight: FontWeight.w600, decoration: p.type == 'url' ? TextDecoration.underline : null, decorationColor: vk.accent),
            recognizer: (TapGestureRecognizer()..onTap = () => widget.onPart(p)).also(_recognizers.add),
          ),
    ];
    final title = d.title.isEmpty ? widget.video.title : d.title;
    final views = d.views.isEmpty ? widget.video.views : d.views;
    final date = d.date.isEmpty ? widget.video.published : d.date;
    return DraggableScrollableSheet(
      initialChildSize: 0.8,
      minChildSize: 0.45,
      maxChildSize: 0.96,
      expand: false,
      builder: (ctx, scroll) => Container(
        decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
        child: ListView(
          controller: scroll,
          padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(ctx).viewPadding.bottom),
          children: [
            Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: Sp.lg),
            Text('الوصف', style: context.tt.labelMedium?.copyWith(color: vk.textSecondary)),
            const SizedBox(height: 4),
            Text(title, style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800, height: 1.45)),
            const SizedBox(height: Sp.lg),
            Row(children: [
              _stat(context, _number(views), 'مشاهدة'),
              _stat(context, d.likes, 'إعجاب'),
              _stat(context, date, 'تاريخ النشر'),
            ]),
            const SizedBox(height: Sp.md),
            Divider(height: 1, color: vk.separator),
            const SizedBox(height: Sp.md),
            if (d.description.text.trim().isEmpty)
              Text('مفيش وصف للفيديو ده.', style: context.tt.bodyMedium?.copyWith(color: vk.textSecondary))
            else
              SelectionArea(child: Text.rich(TextSpan(children: spans), style: context.tt.bodyMedium?.copyWith(height: 1.85))),
            const SizedBox(height: Sp.lg),
            Divider(height: 1, color: vk.separator),
            const SizedBox(height: Sp.md),
            Row(children: [
              GestureDetector(onTap: widget.onChannel, child: YtAvatar(d.channelAvatar.isEmpty ? widget.video.avatar : d.channelAvatar, radius: 22)),
              const SizedBox(width: Sp.md),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onChannel,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(d.channel.isEmpty ? widget.video.channel : d.channel, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w800)),
                    if (d.subscribers.isNotEmpty) Text(d.subscribers, style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
                  ]),
                ),
              ),
              YtSubscribeButton(
                subscribed: _sub,
                onTap: () {
                  setState(() => _sub = !_sub);
                  widget.onSubscribe();
                },
              ),
            ]),
            const SizedBox(height: Sp.lg),
            Row(children: [
              Expanded(child: VkButton(label: 'تحميل', icon: VI.download_rounded, onPressed: widget.onDownload)),
              const SizedBox(width: Sp.sm),
              _round(context, VI.copy_rounded, 'نسخ الرابط', () async {
                await Clipboard.setData(ClipboardData(text: widget.video.url));
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم نسخ الرابط')));
              }),
              const SizedBox(width: Sp.sm),
              _round(context, VI.open_in_new_rounded, 'فتح في يوتيوب', () async {
                try {
                  await const MethodChannel('vidora/engine').invokeMethod('web', widget.video.url);
                } catch (_) {
                  await Clipboard.setData(ClipboardData(text: widget.video.url));
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم نسخ الرابط')));
                }
              }),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _round(BuildContext context, VIcon icon, String tip, VoidCallback tap) {
    final vk = context.vk;
    return Material(
      color: vk.surfaceAlt,
      borderRadius: BorderRadius.circular(Rd.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(Rd.lg),
        onTap: tap,
        child: Tooltip(message: tip, child: SizedBox(width: 48, height: 48, child: Center(child: Ico(icon, size: 20, color: vk.text)))),
      ),
    );
  }
}

extension _Also<T> on T {
  T also(void Function(T) f) {
    f(this);
    return this;
  }
}

/// The white (dark: light) "اشتراك" pill; turns into a quiet "مشترك" once subscribed.
class YtSubscribeButton extends StatelessWidget {
  final bool subscribed;
  final VoidCallback onTap;
  const YtSubscribeButton({super.key, required this.subscribed, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: subscribed ? vk.surfaceAlt : vk.text, borderRadius: BorderRadius.circular(17)),
        child: Text(subscribed ? 'مشترك ✓' : 'اشتراك', style: TextStyle(color: subscribed ? vk.text : vk.bg, fontWeight: FontWeight.w800, fontSize: 12.5)),
      ),
    );
  }
}
