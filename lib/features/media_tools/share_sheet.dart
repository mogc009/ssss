import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/engine/engine.dart';
import 'media_range.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/effects.dart';

const _ch = MethodChannel('vidora/engine');

class _ShareApp {
  final String pkg, cls, label;
  final Uint8List? icon;
  final bool pinned;
  const _ShareApp(this.pkg, this.cls, this.label, this.icon, this.pinned);
}

/// Branded share sheet: the file on top, then the apps that accept it. Works for one or many files.
Future<void> showShareSheet(
  BuildContext context, {
  required List<String> paths,
  required String title,
  bool audio = false,
  String? thumbnail,
  int bytes = 0,
}) {
  if (paths.isEmpty) return Future.value();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ShareSheet(paths: paths, title: title, audio: audio, thumbnail: thumbnail, bytes: bytes),
  );
}

class _ShareSheet extends StatefulWidget {
  final List<String> paths;
  final String title;
  final bool audio;
  final String? thumbnail;
  final int bytes;
  const _ShareSheet({required this.paths, required this.title, required this.audio, this.thumbnail, required this.bytes});
  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  List<_ShareApp>? _apps;
  bool _failed = false;
  String? _busy; // package being sent to

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await _ch.invokeListMethod<dynamic>('shareApps', {'path': widget.paths.first, 'audio': widget.audio}) ?? const [];
      final apps = [
        for (final m in raw.whereType<Map>())
          _ShareApp(m['pkg'].toString(), m['cls'].toString(), m['label'].toString(), m['icon'] as Uint8List?, m['pinned'] == true),
      ];
      if (mounted) setState(() => _apps = apps);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _toast(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _send(_ShareApp? app) async {
    setState(() => _busy = app?.pkg ?? '');
    try {
      await _ch.invokeMethod('shareSend', {
        'paths': widget.paths,
        'audio': widget.audio,
        'pkg': app?.pkg,
        'cls': app?.cls,
        'title': widget.title,
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _busy = null);
      _toast(toolError(e));
    }
  }

  Future<void> _save() async {
    setState(() => _busy = '_save');
    try {
      for (final p in widget.paths) {
        await _ch.invokeMethod('saveCopy', {'uri': p, 'audio': widget.audio});
      }
      if (mounted) Navigator.pop(context);
      _toast('اتحفظت نسخة في مجلد التنزيلات/ibetoo');
    } catch (e) {
      if (mounted) setState(() => _busy = null);
      _toast(toolError(e));
    }
  }

  Future<void> _copyName() async {
    await Clipboard.setData(ClipboardData(text: widget.title));
    if (mounted) Navigator.pop(context);
    _toast('اتنسخ الاسم');
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final many = widget.paths.length > 1;
    final apps = _apps;
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.78),
      decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
      padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(context).viewPadding.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2)))),
        const SizedBox(height: Sp.lg),
        Row(children: [
          if (many)
            Container(
              width: 76,
              height: 44,
              decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
              child: Center(child: Text('${widget.paths.length}', style: context.tt.titleMedium)),
            )
          else
            MediaThumb(url: widget.thumbnail, width: 76, height: 44, audio: widget.audio),
          const SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(many ? '${widget.paths.length} ملف' : widget.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall),
              const SizedBox(height: 2),
              Text(
                [if (!many) (widget.audio ? 'صوت' : 'فيديو'), if (widget.bytes > 0) fmtBytes(widget.bytes)].join('  ·  '),
                style: context.tt.bodySmall?.copyWith(color: vk.textSecondary),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: Sp.lg),
        Text('ابعت عن طريق', style: context.tt.labelLarge?.copyWith(color: vk.textSecondary)),
        const SizedBox(height: Sp.md),
        Flexible(
          child: apps == null && !_failed
              ? const SizedBox(height: 96, child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))))
              : GridView.builder(
                  shrinkWrap: true,
                  itemCount: (apps?.length ?? 0) + 1,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: Sp.md, crossAxisSpacing: Sp.xs, mainAxisExtent: 88),
                  itemBuilder: (_, i) {
                    if (i == (apps?.length ?? 0)) {
                      return _tile(vk, label: 'المزيد', glyph: VI.share_rounded, busy: _busy == '', onTap: () => _send(null));
                    }
                    final a = apps![i];
                    return _tile(vk, label: a.label, icon: a.icon, busy: _busy == a.pkg, onTap: () => _send(a));
                  },
                ),
        ),
        const SizedBox(height: Sp.md),
        Row(children: [
          Expanded(child: _action(vk, VI.download_rounded, 'حفظ في التنزيلات', _busy == '_save' ? null : _save)),
          const SizedBox(width: Sp.sm),
          Expanded(child: _action(vk, VI.copy_rounded, 'نسخ الاسم', _copyName)),
        ]),
      ]),
    );
  }

  Widget _tile(VkTokens vk, {required String label, Uint8List? icon, VIcon? glyph, required bool busy, required VoidCallback onTap}) {
    return Pressable(
      onTap: _busy == null ? onTap : null,
      child: Column(children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.xl)),
          alignment: Alignment.center,
          child: busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : icon != null
                  ? Padding(padding: const EdgeInsets.all(6), child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(icon, width: 40, height: 40, gaplessPlayback: true)))
                  : Ico(glyph ?? VI.share_rounded, size: 22, color: vk.accent),
        ),
        const SizedBox(height: 6),
        Text(label, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(height: 1.2)),
      ]),
    );
  }

  Widget _action(VkTokens vk, VIcon icon, String label, VoidCallback? onTap) {
    return Pressable(
      onTap: onTap,
      child: Container(
        height: 44,
        decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Ico(icon, size: 18, color: vk.text),
          const SizedBox(width: Sp.sm),
          Text(label, style: context.tt.labelLarge),
        ]),
      ),
    );
  }
}
