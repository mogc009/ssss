import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/engine/engine.dart';
import 'media_range.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';

const _channel = MethodChannel('vidora/engine');
Future<T?> _convert<T>(String op, [Map<String, Object?> args = const {}]) =>
    _channel.invokeMethod<T>('mediaConvert', {'op': op, ...args});

/// Convert or compress a downloaded video/audio. The result is saved as a NEW library item.
Future<void> showConvertSheet(BuildContext context, {required String path, required bool isVideo, required String title}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ConvertSheet(path: path, isVideo: isVideo, title: title),
  );
}

enum _Mode { audio, container, compress }

class _ConvertSheet extends StatefulWidget {
  final String path, title;
  final bool isVideo;
  const _ConvertSheet({required this.path, required this.isVideo, required this.title});
  @override
  State<_ConvertSheet> createState() => _ConvertSheetState();
}

class _ConvertSheetState extends State<_ConvertSheet> {
  late final TextEditingController _name = TextEditingController();
  _Mode _mode = _Mode.audio;
  String _audioFmt = 'mp3';
  int _kbps = 192;
  String _container = 'mp4';
  int _preset = 1; // 0 small, 1 medium, 2 high
  int _maxH = 0;
  int _durationMs = 0, _size = 0, _height = 0;
  bool _infoReady = false, _busy = false, _cancelled = false;
  double _progress = 0;
  String? _error;
  Timer? _poll;
  String? _job;
  bool _nameTouched = false;

  static const _crf = [30, 26, 22];
  // rough fraction of the original size, per preset
  static const _ratio = [0.28, 0.5, 0.75];

  @override
  void initState() {
    super.initState();
    if (!widget.isVideo) _mode = _Mode.audio;
    _applyDefaultName();
    _loadInfo();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _name.dispose();
    super.dispose();
  }

  Future<void> _loadInfo() async {
    try {
      final m = await _convert<Map>('info', {'uri': widget.path});
      if (!mounted || m == null) return;
      setState(() {
        _durationMs = (m['durationMs'] as num?)?.toInt() ?? 0;
        _size = (m['size'] as num?)?.toInt() ?? 0;
        _height = (m['height'] as num?)?.toInt() ?? 0;
        _infoReady = true;
      });
    } catch (_) {
      if (mounted) setState(() => _infoReady = true);
    }
  }

  String get _suffix {
    switch (_mode) {
      case _Mode.audio:
        return _audioFmt.toUpperCase();
      case _Mode.container:
        return _container.toUpperCase();
      case _Mode.compress:
        return const ['مضغوط صغير', 'مضغوط', 'مضغوط جودة عالية'][_preset];
    }
  }

  void _applyDefaultName() {
    if (_nameTouched) return;
    _name.text = '${widget.title} - $_suffix';
  }

  void _set(VoidCallback f) {
    setState(f);
    _applyDefaultName();
  }

  int? get _estimate {
    final secs = _durationMs / 1000;
    switch (_mode) {
      case _Mode.audio:
        return secs <= 0 ? null : (secs * _kbps * 1000 / 8).round();
      case _Mode.container:
        return _size > 0 ? _size : null;
      case _Mode.compress:
        if (_size <= 0) return null;
        var r = _ratio[_preset];
        if (_maxH > 0 && _height > _maxH) {
          final k = _maxH / _height;
          r *= (k * k).clamp(0.2, 1.0);
        }
        return (_size * r).round();
    }
  }

  Future<void> _start() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'اكتب اسم للنسخة الجديدة');
      return;
    }
    final job = 'cv-${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _busy = true;
      _cancelled = false;
      _error = null;
      _progress = 0;
      _job = job;
    });
    _poll = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      try {
        final p = await _convert<num>('progress', {'job': job});
        if (mounted && _busy && _job == job) setState(() => _progress = (p ?? 0).toDouble());
      } catch (_) {}
    });
    try {
      await _convert<Object>('start', {
        'job': job,
        'uri': widget.path,
        'mode': _mode.name,
        'fmt': _mode == _Mode.audio ? _audioFmt : _container,
        'kbps': _kbps,
        'crf': _crf[_preset],
        'maxHeight': _maxH,
        'name': name,
        'title': name,
        'durationMs': _durationMs,
      });
      _poll?.cancel();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(const SnackBar(content: Text('اتحفظت نسخة جديدة في مكتبتك')));
    } catch (e) {
      _poll?.cancel();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _cancelled ? null : toolError(e);
      });
    }
  }

  Future<void> _cancel() async {
    final job = _job;
    if (job == null) return;
    _cancelled = true;
    try {
      await _convert<Object>('cancel', {'job': job});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final bottom = MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).viewPadding.bottom;
    final est = _estimate;
    final modes = <(_Mode, String, VIcon)>[
      (_Mode.audio, widget.isVideo ? 'إلى صوت' : 'صيغة الصوت', VI.music_note_rounded),
      if (widget.isVideo) (_Mode.container, 'تغيير الصيغة', VI.swap_vert_rounded),
      if (widget.isVideo) (_Mode.compress, 'ضغط', VI.speed_rounded),
    ];
    return PopScope(
      canPop: !_busy,
      child: Container(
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
                child: Center(child: Ico(VI.tune_rounded, size: 20, color: vk.accent)),
              ),
              const SizedBox(width: Sp.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('تحويل / ضغط', style: context.tt.titleMedium),
                  Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
                ]),
              ),
            ]),
            const SizedBox(height: Sp.lg),
            if (modes.length > 1) ...[
              Row(children: [
                for (var i = 0; i < modes.length; i++) ...[
                  if (i > 0) const SizedBox(width: Sp.sm),
                  Expanded(child: _Chip(label: modes[i].$2, icon: modes[i].$3, selected: _mode == modes[i].$1, enabled: !_busy, onTap: () => _set(() => _mode = modes[i].$1))),
                ],
              ]),
              const SizedBox(height: Sp.lg),
            ],
            if (_mode == _Mode.audio) ...[
              _label('الصيغة'),
              _row([
                for (final f in const ['mp3', 'm4a', 'opus']) _Chip(label: f.toUpperCase(), selected: _audioFmt == f, enabled: !_busy, onTap: () => _set(() => _audioFmt = f)),
              ]),
              const SizedBox(height: Sp.md),
              _label('جودة الصوت'),
              _row([
                for (final k in const [96, 128, 192, 256, 320]) _Chip(label: '$k', selected: _kbps == k, enabled: !_busy, onTap: () => _set(() => _kbps = k)),
              ]),
            ],
            if (_mode == _Mode.container) ...[
              _label('الصيغة الجديدة'),
              _row([
                for (final f in const ['mp4', 'mkv', 'webm']) _Chip(label: f.toUpperCase(), selected: _container == f, enabled: !_busy, onTap: () => _set(() => _container = f)),
              ]),
              const SizedBox(height: Sp.sm),
              Text('بيحاول ينقل الفيديو من غير إعادة ترميز، ولو مش ممكن بيعيد الترميز (أبطأ).', style: context.tt.bodySmall),
            ],
            if (_mode == _Mode.compress) ...[
              _label('درجة الضغط'),
              _row([
                _Chip(label: 'حجم أصغر', selected: _preset == 0, enabled: !_busy, onTap: () => _set(() => _preset = 0)),
                _Chip(label: 'متوازن', selected: _preset == 1, enabled: !_busy, onTap: () => _set(() => _preset = 1)),
                _Chip(label: 'جودة أعلى', selected: _preset == 2, enabled: !_busy, onTap: () => _set(() => _preset = 2)),
              ]),
              const SizedBox(height: Sp.md),
              _label('أقصى دقة'),
              _row([
                for (final h in const [0, 480, 720, 1080]) _Chip(label: h == 0 ? 'الأصلية' : '${h}p', selected: _maxH == h, enabled: !_busy, onTap: () => _set(() => _maxH = h)),
              ]),
            ],
            const SizedBox(height: Sp.lg),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: Sp.sm + 2),
              decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
              child: Row(children: [
                Ico(VI.info_outline_rounded, size: 18, color: vk.textSecondary),
                const SizedBox(width: Sp.sm),
                Expanded(
                  child: Text(
                    !_infoReady
                        ? 'بقيس الملف…'
                        : [
                            if (_size > 0) 'الأصلي ${fmtBytes(_size)}',
                            if (est != null) 'الجديد ≈ ${fmtBytes(est)}',
                          ].join('  ·  '),
                    style: context.tt.bodySmall,
                  ),
                ),
              ]),
            ),
            const SizedBox(height: Sp.md),
            TextField(
              controller: _name,
              enabled: !_busy,
              onChanged: (_) => _nameTouched = true,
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
            if (_busy) ...[
              ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: _progress <= 0 || _progress >= 1 ? null : _progress, minHeight: 3)),
              const SizedBox(height: Sp.sm),
              Row(children: [
                Expanded(child: Text(_progress <= 0 ? 'جارٍ التجهيز…' : _progress >= 1 ? 'جارٍ حفظ الملف…' : 'جارٍ التحويل ${(_progress * 100).round().clamp(1, 99)}%', style: context.tt.bodySmall)),
                TextButton(onPressed: _cancel, child: const Text('إلغاء')),
              ]),
            ] else
              VkButton(label: 'ابدأ وسجّل كنسخة جديدة', icon: VI.tune_rounded, onPressed: _start),
          ]),
        ),
      ),
    );
  }

  Widget _label(String t) => Padding(padding: const EdgeInsets.only(bottom: Sp.sm), child: Text(t, style: context.tt.labelLarge));

  Widget _row(List<Widget> children) => Wrap(spacing: Sp.sm, runSpacing: Sp.sm, children: children);
}

class _Chip extends StatelessWidget {
  final String label;
  final VIcon? icon;
  final bool selected, enabled;
  final VoidCallback onTap;
  const _Chip({required this.label, required this.selected, required this.onTap, this.icon, this.enabled = true});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(Rd.lg),
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: Sp.md),
        decoration: BoxDecoration(
          color: selected ? vk.primaryTint : vk.surfaceAlt,
          borderRadius: BorderRadius.circular(Rd.lg),
          border: Border.all(color: selected ? vk.primary : Colors.transparent, width: 1.5),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
          if (icon != null) ...[Ico(icon!, size: 18, color: selected ? vk.accent : vk.textSecondary), const SizedBox(width: Sp.xs)],
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelLarge?.copyWith(color: selected ? vk.accent : vk.text))),
        ]),
      ),
    );
  }
}
