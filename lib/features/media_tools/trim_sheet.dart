import 'package:flutter/material.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'media_range.dart';

/// Cut part of a downloaded video or audio and save it as a NEW library item.
Future<void> showTrimSheet(BuildContext context, {required String path, required bool isVideo, required String title}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _TrimSheet(path: path, isVideo: isVideo, title: title),
  );
}

class _TrimSheet extends StatefulWidget {
  final String path, title;
  final bool isVideo;
  const _TrimSheet({required this.path, required this.isVideo, required this.title});
  @override
  State<_TrimSheet> createState() => _TrimSheetState();
}

class _TrimSheetState extends State<_TrimSheet> {
  late final TextEditingController _name = TextEditingController(text: '${widget.title} - قص');
  int _s = 0, _e = 0;
  bool _audioOnly = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'اكتب اسم للنسخة الجديدة');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await mediaTools<Object>('cut', {
        'uri': widget.path,
        'startMs': _s,
        'endMs': _e,
        'audioOnly': !widget.isVideo || _audioOnly,
        'fadeIn': 0,
        'fadeOut': 0,
        'name': name,
        'title': name,
      });
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(const SnackBar(content: Text('اتحفظ المقطع كنسخة جديدة في مكتبتك')));
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final bottom = MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).viewPadding.bottom;
    return Container(
      decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
      padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: Sp.lg),
          Row(children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.lg)),
              child: Center(child: Ico(kScissors, size: 20, color: vk.accent)),
            ),
            const SizedBox(width: Sp.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('قص المقطع', style: context.tt.titleMedium),
                Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
              ]),
            ),
          ]),
          const SizedBox(height: Sp.lg),
          TrimEditor(path: widget.path, isVideo: widget.isVideo, onChanged: (s, e) => setState(() {
                _s = s;
                _e = e;
              })),
          if (widget.isVideo) ...[
            const SizedBox(height: Sp.md),
            Row(children: [
              Expanded(child: _Pill(label: 'فيديو', icon: VI.play_arrow_rounded, selected: !_audioOnly, onTap: () => setState(() => _audioOnly = false))),
              const SizedBox(width: Sp.sm),
              Expanded(child: _Pill(label: 'صوت فقط', icon: VI.headphones_rounded, selected: _audioOnly, onTap: () => setState(() => _audioOnly = true))),
            ]),
          ],
          const SizedBox(height: Sp.md),
          TextField(
            controller: _name,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: 'اسم النسخة الجديدة',
              filled: true,
              fillColor: vk.surfaceAlt,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.lg), borderSide: BorderSide.none),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: Sp.sm),
            Text(_error!, style: context.tt.bodySmall?.copyWith(color: vk.danger)),
          ],
          const SizedBox(height: Sp.lg),
          VkButton(
            label: _busy ? 'جارٍ القص…' : 'احفظ كنسخة جديدة',
            icon: kScissors,
            onPressed: (_busy || _e - _s < 300) ? null : _save,
          ),
          if (_busy) const Padding(padding: EdgeInsets.only(top: Sp.sm), child: LinearProgressIndicator(minHeight: 2)),
        ]),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final VIcon icon;
  final bool selected;
  final VoidCallback onTap;
  const _Pill({required this.label, required this.icon, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Rd.lg),
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          color: selected ? vk.primaryTint : vk.surfaceAlt,
          borderRadius: BorderRadius.circular(Rd.lg),
          border: Border.all(color: selected ? vk.primary : Colors.transparent, width: 1.5),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Ico(icon, size: 18, color: selected ? vk.accent : vk.textSecondary),
          const SizedBox(width: Sp.sm),
          Text(label, style: context.tt.labelLarge?.copyWith(color: selected ? vk.accent : vk.text)),
        ]),
      ),
    );
  }
}
