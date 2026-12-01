import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';

/// One short bottom sheet that tests the downloader end to end and says only whether it works.
/// Technical text never reaches the screen: it can be copied for support instead.
Future<void> showEngineCheck(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isDismissible: true,
    builder: (_) => const _EngineCheck(),
  );
}

enum _Step { waiting, running, done, failed }

class _EngineCheck extends StatefulWidget {
  const _EngineCheck();
  @override
  State<_EngineCheck> createState() => _EngineCheckState();
}

class _EngineCheckState extends State<_EngineCheck> {
  static const _labels = ['تجهيز المحرك', 'الاتصال بالإنترنت', 'تحليل فيديو تجريبي'];
  final _steps = List<_Step>.filled(3, _Step.waiting);
  String? _raw;
  Duration? _took;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  void _set(int i, _Step s) {
    if (mounted) setState(() => _steps[i] = s);
  }

  Future<void> _run() async {
    final clock = Stopwatch()..start();
    var at = 0;
    try {
      _set(0, _Step.running);
      await Engine.init();
      _set(0, _Step.done);
      at = 1;
      _set(1, _Step.running);
      final hosts = await InternetAddress.lookup('www.youtube.com').timeout(const Duration(seconds: 8));
      if (hosts.isEmpty) throw const SocketException('no network');
      _set(1, _Step.done);
      at = 2;
      _set(2, _Step.running);
      await Engine.info('https://www.youtube.com/watch?v=jNQXAC9IVRw', refresh: true).timeout(const Duration(seconds: 90));
      _set(2, _Step.done);
      clock.stop();
      if (mounted) setState(() {
            _took = clock.elapsed;
            _finished = true;
          });
    } catch (e) {
      clock.stop();
      _raw = '${friendlyError(e)}\n${rawError(e)}';
      _set(at, _Step.failed);
      if (mounted) setState(() => _finished = true);
    }
  }

  bool get _ok => _finished && _raw == null;

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final tt = context.tt;
    final tone = !_finished ? vk.accent : (_ok ? vk.success : vk.danger);
    return Container(
      decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
      padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(context).viewPadding.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: Sp.lg),
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          width: 68,
          height: 68,
          decoration: BoxDecoration(shape: BoxShape.circle, color: tone.withAlpha(36)),
          alignment: Alignment.center,
          child: !_finished
              ? SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 3, color: tone))
              : Ico(_ok ? VI.check_rounded : VI.close_rounded, size: 34, color: tone),
        ),
        const SizedBox(height: Sp.md),
        Text(!_finished ? 'بنفحص المحرك…' : (_ok ? 'المحرك شغال تمام' : 'المحرك محتاج انتباه'), style: tt.titleMedium),
        const SizedBox(height: 2),
        Text(
          !_finished
              ? 'ثواني ونطمّنك'
              : (_ok ? 'اتحلل فيديو تجريبي في ${(_took!.inMilliseconds / 1000).toStringAsFixed(1)} ثانية' : 'جرّب تحدّث المحرك أو تتأكد من الإنترنت'),
          style: tt.bodySmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Sp.lg),
        for (var i = 0; i < _labels.length; i++) _row(i, vk),
        const SizedBox(height: Sp.lg),
        Row(children: [
          if (_finished && !_ok) ...[
            Expanded(
              child: VkButton(
                label: 'نسخ التفاصيل',
                icon: VI.copy_rounded,
                mode: VkButtonMode.outline,
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _raw ?? ''));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتنسخت التفاصيل')));
                },
              ),
            ),
            const SizedBox(width: Sp.sm),
          ],
          Expanded(child: VkButton(label: 'تمام', onPressed: () => Navigator.pop(context))),
        ]),
      ]),
    );
  }

  Widget _row(int i, VkTokens vk) {
    final s = _steps[i];
    final color = switch (s) {
      _Step.done => vk.success,
      _Step.failed => vk.danger,
      _Step.running => vk.accent,
      _Step.waiting => vk.textDisabled,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        SizedBox(
          width: 22,
          height: 22,
          child: s == _Step.running
              ? Padding(padding: const EdgeInsets.all(2), child: CircularProgressIndicator(strokeWidth: 2.4, color: color))
              : Ico(s == _Step.done ? VI.check_circle_rounded : (s == _Step.failed ? VI.error_outline_rounded : VI.radio_button_unchecked_rounded),
                  size: 22, color: color),
        ),
        const SizedBox(width: Sp.md),
        Text(_labels[i], style: context.tt.bodyMedium?.copyWith(color: s == _Step.waiting ? vk.textTertiary : vk.text)),
      ]),
    );
  }
}
