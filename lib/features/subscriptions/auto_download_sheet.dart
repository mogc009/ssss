import 'package:flutter/material.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/safety/adult_guard.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'auto_download.dart';

/// Asks how a channel or playlist should be watched, then starts it.
/// Returns true when the subscription was created.
Future<bool> showAutoDownloadSheet(BuildContext context, {required String url, required String title, int initialQuality = 2}) async {
  if (AdultGuard.isAdultResult(title: title, url: url)) {
    AdultGuard.warn();
    return false;
  }
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _AutoSheet(url: url, title: title, quality: initialQuality),
  );
  return ok == true;
}

class _AutoSheet extends StatefulWidget {
  final String url, title;
  final int quality;
  const _AutoSheet({required this.url, required this.title, required this.quality});
  @override
  State<_AutoSheet> createState() => _AutoSheetState();
}

class _AutoSheetState extends State<_AutoSheet> {
  late int _q = widget.quality;
  bool _wifi = true;
  int _latest = 0;
  bool _busy = false;

  Future<void> _go() async {
    setState(() => _busy = true);
    try {
      await AutoDownloads.add(widget.url, kBatchOptions[_q], wifiOnly: _wifi, latest: _latest);
      if (!mounted) return;
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تشغيل التحميل التلقائي. أي جديد هيتحمّل لوحده')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Container(
      decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
      padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(context).viewPadding.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: Sp.lg),
          Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.lg)),
              child: Ico(VI.schedule_rounded, color: vk.accent, size: 22),
            ),
            const SizedBox(width: Sp.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('تحميل تلقائي للجديد', style: context.tt.titleMedium),
                Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
              ]),
            ),
          ]),
          const SizedBox(height: Sp.md),
          Text('بيتفحص كل حوالي 6 ساعات، وأي فيديو جديد بيتضاف للتحميلات لوحده.', style: context.tt.bodySmall),
          const SizedBox(height: Sp.lg),
          Text('الجودة', style: context.tt.labelLarge),
          const SizedBox(height: Sp.sm),
          Wrap(spacing: Sp.sm, runSpacing: Sp.sm, children: [
            for (var i = 0; i < kBatchOptions.length; i++)
              VkChip(
                label: kBatchOptions[i].label,
                icon: kBatchOptions[i].audio ? VI.music_note_rounded : VI.videocam_rounded,
                selected: i == _q,
                onTap: () => setState(() => _q = i),
              ),
          ]),
          const SizedBox(height: Sp.lg),
          Text('حمّل دلوقتي آخر', style: context.tt.labelLarge),
          const SizedBox(height: Sp.sm),
          Wrap(spacing: Sp.sm, runSpacing: Sp.sm, children: [
            for (final n in const [0, 1, 3, 5])
              VkChip(label: n == 0 ? 'ولا واحد' : '$n', selected: _latest == n, onTap: () => setState(() => _latest = n)),
          ]),
          const SizedBox(height: Sp.sm),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('واي فاي فقط'),
            subtitle: const Text('مايستهلكش باقة الموبايل'),
            value: _wifi,
            onChanged: (v) => setState(() => _wifi = v),
          ),
          const SizedBox(height: Sp.sm),
          VkButton(label: _busy ? 'جارٍ التفعيل…' : 'تفعيل', icon: VI.check_circle_outline_rounded, onPressed: _busy ? null : _go),
        ]),
      ),
    );
  }
}
