import 'package:flutter/material.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'media_range.dart';

/// Turn any audio (or a video's sound) into a ringtone, notification tone or alarm, with full control.
Future<void> showRingtoneSheet(BuildContext context, {required String path, required String title}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _RingtoneSheet(path: path, title: title),
  );
}

class _Kind {
  final String id, label;
  final VIcon icon;
  final int maxMs;
  const _Kind(this.id, this.label, this.icon, this.maxMs);
}

const _kinds = [
  _Kind('ringtone', 'رنين المكالمات', VI.smartphone_rounded, 40000),
  _Kind('notification', 'نغمة إشعار', VI.notifications_active_rounded, 15000),
  _Kind('alarm', 'منبّه', VI.schedule_rounded, 60000),
];

class _RingtoneSheet extends StatefulWidget {
  final String path, title;
  const _RingtoneSheet({required this.path, required this.title});
  @override
  State<_RingtoneSheet> createState() => _RingtoneSheetState();
}

class _RingtoneSheetState extends State<_RingtoneSheet> {
  late final TextEditingController _name = TextEditingController(text: widget.title);
  _Kind _kind = _kinds.first;
  int _s = 0, _e = 0;
  bool _fade = true;
  bool _busy = false;
  String? _error;
  String? _info;
  bool _needsPermission = false;
  String? _lastUri;
  String? _lastKey;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String get _key => '${_kind.id}|$_s|$_e|$_fade|${_name.text.trim()}';

  /// Saves the chosen range as a ringtone file once (the same range is not exported twice).
  Future<String?> _export({required bool setDefault}) async {
    if (_lastUri != null && _lastKey == _key) {
      if (setDefault) {
        final ok = await mediaTools<bool>('setDefault', {'uri': _lastUri, 'kind': _kind.id}) ?? false;
        _needsPermission = !ok;
        if (ok) _info = 'اتضبطت ${_kind.label} بنجاح';
      }
      return _lastUri;
    }
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'اكتب اسم للنغمة');
      return null;
    }
    final r = await mediaTools<Map<Object?, Object?>>('ringtone', {
      'uri': widget.path,
      'startMs': _s,
      'endMs': _e,
      'kind': _kind.id,
      'name': name,
      'fadeIn': _fade ? 1500 : 0,
      'fadeOut': _fade ? 1500 : 0,
      'setDefault': setDefault,
    });
    if (r == null) return null;
    _lastUri = r['uri'] as String?;
    _lastKey = _key;
    _needsPermission = setDefault && r['canWrite'] != true;
    if (setDefault && r['applied'] == true) {
      _info = 'اتضبطت ${_kind.label} بنجاح';
    }
    return _lastUri;
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await job();
    } catch (e) {
      _error = friendlyError(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _apply() => _run(() async {
        final uri = await _export(setDefault: true);
        if (uri != null && _needsPermission) {
          _info = 'اتحفظت النغمة. فعّل إذن "تعديل إعدادات النظام" علشان تتضبط، وبعدين اضغط "تطبيق".';
        }
      });

  Future<void> _applyAfterPermission() => _run(() async {
        final uri = _lastUri;
        if (uri == null) return;
        final ok = await mediaTools<bool>('setDefault', {'uri': uri, 'kind': _kind.id}) ?? false;
        _needsPermission = !ok;
        _info = ok ? 'اتضبطت ${_kind.label} بنجاح' : 'لسه الإذن مش مفعّل';
      });

  Future<void> _forContact() => _run(() async {
        final picked = await mediaTools<Map<Object?, Object?>>('pickContact');
        if (picked == null) return;
        final uri = await _export(setDefault: false);
        if (uri == null) return;
        await mediaTools<bool>('contactRingtone', {'contact': picked['contact'], 'uri': uri});
        final who = (picked['name'] as String?)?.trim() ?? '';
        _info = who.isEmpty ? 'اتضبطت النغمة لجهة الاتصال' : 'اتضبطت النغمة لـ $who';
      });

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
              child: Center(child: Ico(VI.notifications_active_rounded, size: 20, color: vk.accent)),
            ),
            const SizedBox(width: Sp.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('نغمة رنين', style: context.tt.titleMedium),
                Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
              ]),
            ),
          ]),
          const SizedBox(height: Sp.lg),
          Row(children: [
            for (final k in _kinds) ...[
              Expanded(child: _KindChip(kind: k, selected: k == _kind, onTap: () => setState(() => _kind = k))),
              if (k != _kinds.last) const SizedBox(width: Sp.sm),
            ],
          ]),
          const SizedBox(height: Sp.lg),
          TrimEditor(
            path: widget.path,
            isVideo: false,
            maxMs: _kind.maxMs,
            onChanged: (s, e) => setState(() {
              _s = s;
              _e = e;
            }),
          ),
          const SizedBox(height: Sp.xs),
          Text('أقصى مدة لـ${_kind.label}: ${_kind.maxMs ~/ 1000} ثانية', style: context.tt.labelSmall?.copyWith(color: vk.textTertiary)),
          const SizedBox(height: Sp.sm),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('تدرّج الصوت (دخول وخروج تدريجي)'),
            value: _fade,
            onChanged: _busy ? null : (v) => setState(() => _fade = v),
          ),
          TextField(
            controller: _name,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: 'اسم النغمة',
              filled: true,
              fillColor: vk.surfaceAlt,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.lg), borderSide: BorderSide.none),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: Sp.sm),
            Text(_error!, style: context.tt.bodySmall?.copyWith(color: vk.danger)),
          ],
          if (_info != null) ...[
            const SizedBox(height: Sp.sm),
            Text(_info!, style: context.tt.bodySmall?.copyWith(color: vk.success)),
          ],
          if (_needsPermission) ...[
            const SizedBox(height: Sp.sm),
            Row(children: [
              Expanded(child: VkButton(label: 'فتح الإعدادات', mode: VkButtonMode.outline, onPressed: () => mediaTools<bool>('openWriteSettings'))),
              const SizedBox(width: Sp.sm),
              Expanded(child: VkButton(label: 'تطبيق', mode: VkButtonMode.secondary, onPressed: _busy ? null : _applyAfterPermission)),
            ]),
          ],
          const SizedBox(height: Sp.lg),
          VkButton(
            label: _busy ? 'لحظة…' : 'اضبطها كـ${_kind.label}',
            icon: VI.check_rounded,
            onPressed: (_busy || _e - _s < 300) ? null : _apply,
          ),
          if (_kind.id == 'ringtone') ...[
            const SizedBox(height: Sp.sm),
            VkButton(
              label: 'لجهة اتصال محددة',
              icon: VI.person_rounded,
              mode: VkButtonMode.outline,
              onPressed: (_busy || _e - _s < 300) ? null : _forContact,
            ),
          ],
          if (_busy) const Padding(padding: EdgeInsets.only(top: Sp.sm), child: LinearProgressIndicator(minHeight: 2)),
        ]),
      ),
    );
  }
}

class _KindChip extends StatelessWidget {
  final _Kind kind;
  final bool selected;
  final VoidCallback onTap;
  const _KindChip({required this.kind, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Rd.lg),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: Sp.md),
        decoration: BoxDecoration(
          color: selected ? vk.primaryTint : vk.surfaceAlt,
          borderRadius: BorderRadius.circular(Rd.lg),
          border: Border.all(color: selected ? vk.primary : Colors.transparent, width: 1.5),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Ico(kind.icon, size: 20, color: selected ? vk.accent : vk.textSecondary),
          const SizedBox(height: 4),
          Text(kind.label, style: context.tt.labelMedium?.copyWith(color: selected ? vk.accent : vk.text)),
        ]),
      ),
    );
  }
}
