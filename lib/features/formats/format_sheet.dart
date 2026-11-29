import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../downloads/downloads_provider.dart';

Future<void> showFormatSheet(BuildContext context, String url) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => FormatSheet(url: url),
  );
}

class FormatSheet extends ConsumerStatefulWidget {
  final String url;
  const FormatSheet({super.key, required this.url});
  @override
  ConsumerState<FormatSheet> createState() => _FormatSheetState();
}

class _FormatSheetState extends ConsumerState<FormatSheet> {
  late Future<MediaInfo> _future = Engine.info(widget.url);
  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Container(
      decoration: BoxDecoration(
        color: vk.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(context).viewPadding.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.separator, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: Sp.lg),
        FutureBuilder<MediaInfo>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return _loading();
            if (snap.hasError) return _error(snap.error.toString());
            final info = snap.data!;
            final sel = info.options[_selected.clamp(0, info.options.length - 1)];
            final dur = fmtDuration(info.duration);
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                MediaThumb(url: info.thumbnail, width: 128, height: 72, badge: dur.isEmpty ? null : dur),
                const SizedBox(width: Sp.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(info.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    if (info.uploader != null) ...[
                      const SizedBox(height: 4),
                      Text(info.uploader!, style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
                    ],
                  ]),
                ),
              ]),
              const SizedBox(height: Sp.lg),
              Text('اختر الجودة', style: context.tt.labelLarge?.copyWith(color: vk.textSecondary)),
              const SizedBox(height: Sp.sm),
              Wrap(spacing: Sp.sm, runSpacing: Sp.sm, children: [
                for (var i = 0; i < info.options.length; i++)
                  VkChip(
                    label: info.options[i].bytes == null
                        ? info.options[i].label
                        : '${info.options[i].label} · ${fmtBytes(info.options[i].bytes)}',
                    icon: info.options[i].audio ? Icons.music_note_rounded : Icons.videocam_rounded,
                    selected: i == _selected,
                    onTap: () => setState(() => _selected = i),
                  ),
              ]),
              const SizedBox(height: Sp.xl),
              VkButton(
                label: 'تحميل',
                icon: Icons.download_rounded,
                onPressed: () {
                  ref.read(downloadsProvider.notifier).start(info, sel);
                  final messenger = ScaffoldMessenger.of(context);
                  Navigator.pop(context);
                  messenger.showSnackBar(const SnackBar(content: Text('بدأ التحميل - تابعه من تبويب التحميلات')));
                },
              ),
            ]);
          },
        ),
      ]),
    );
  }

  Widget _loading() => const Column(children: [
        Row(children: [
          VkSkeleton(width: 128, height: 72, radius: Rd.md),
          SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              VkSkeleton(height: 14),
              SizedBox(height: 8),
              VkSkeleton(width: 120, height: 14),
            ]),
          ),
        ]),
        SizedBox(height: Sp.xl),
        Row(children: [
          VkSkeleton(width: 70, height: 34, radius: Rd.pill),
          SizedBox(width: 8),
          VkSkeleton(width: 70, height: 34, radius: Rd.pill),
          SizedBox(width: 8),
          VkSkeleton(width: 90, height: 34, radius: Rd.pill),
        ]),
        SizedBox(height: Sp.xl),
        VkSkeleton(height: 48, radius: Rd.md),
      ]);

  Widget _error(String msg) => Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.error_outline_rounded, size: 40, color: context.vk.danger),
        const SizedBox(height: Sp.sm),
        Text('تعذر تحليل الرابط', style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(msg, maxLines: 4, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: context.tt.bodySmall?.copyWith(color: context.vk.textSecondary)),
        const SizedBox(height: Sp.lg),
        VkButton(label: 'إعادة المحاولة', tonal: true, onPressed: () => setState(() => _future = Engine.info(widget.url))),
      ]);
}
