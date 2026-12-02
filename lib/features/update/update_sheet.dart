import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'update_service.dart';

/// The update sheet: version, notes and size, then download and install in the app (no browser).
Future<void> showUpdateSheet(BuildContext context, UpdateInfo info) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _UpdateSheet(info: info),
  );
}

enum _Phase { idle, downloading, ready, installing, confirm, needPermission, failed }

class _UpdateSheet extends StatefulWidget {
  final UpdateInfo info;
  const _UpdateSheet({required this.info});
  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> with WidgetsBindingObserver {
  _Phase _phase = _Phase.idle;
  double? _progress;
  int _done = 0, _total = 0;
  String? _error;
  Timer? _timer;
  bool _installAsked = false;
  bool _fallbackTried = false;

  /// Set once the person left the app while the update was coming down: it then waits for a tap instead of
  /// restarting the app under them.
  bool _away = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resume();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) _away = true;
    // back from the "install unknown apps" settings page: try again
    if (s == AppLifecycleState.resumed && _phase == _Phase.needPermission) _install();
  }

  /// The sheet may be opened while a download is already running.
  Future<void> _resume() async {
    try {
      final st = await UpdateService.status();
      if (!mounted) return;
      if (st.state == 'downloading') {
        setState(() => _phase = _Phase.downloading);
        _poll();
      } else if (st.state == 'ready') {
        // downloaded earlier: never install behind the person's back, wait for the button
        setState(() => _phase = _Phase.ready);
      } else if (st.state == 'installing' || st.state == 'stalled' || st.state == 'confirm') {
        _installAsked = true;
        setState(() => _phase = st.state == 'confirm' ? _Phase.confirm : _Phase.installing);
        _poll();
      }
    } catch (_) {}
  }

  Future<void> _begin() async {
    setState(() {
      _phase = _Phase.downloading;
      _error = null;
      _progress = null;
      _installAsked = false;
      _fallbackTried = false;
      _away = false;
    });
    try {
      await UpdateService.start(widget.info);
      _poll();
    } catch (e) {
      _fail(rawError(e));
    }
  }

  void _poll() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
  }

  Future<void> _tick() async {
    NativeUpdateStatus st;
    try {
      st = await UpdateService.status();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    switch (st.state) {
      case 'downloading':
        setState(() {
          _phase = _Phase.downloading;
          _progress = st.fraction;
          _done = st.done;
          _total = st.total;
        });
        break;
      case 'ready':
        if (!_installAsked) {
          if (_away) {
            _timer?.cancel();
            setState(() => _phase = _Phase.ready);
          } else {
            setState(() => _phase = _Phase.installing);
            _install();
          }
        } else if (st.error != null && _phase == _Phase.installing) {
          // the person cancelled the system install screen
          _timer?.cancel();
          setState(() {
            _phase = _Phase.failed;
            _error = st.error;
          });
        }
        break;
      case 'confirm':
        if (_phase != _Phase.confirm) setState(() => _phase = _Phase.confirm);
        break;
      case 'installing':
        if (_phase != _Phase.installing) setState(() => _phase = _Phase.installing);
        break;
      case 'stalled':
        // PackageInstaller stayed silent: try the classic installer screen once, then say so plainly.
        if (!_fallbackTried) {
          _fallbackTried = true;
          try {
            await UpdateService.fallbackInstall();
          } catch (e) {
            _fail(rawError(e));
          }
        } else {
          _fail('التثبيت اتأخر ومردّش. اضغط «حاول تاني» أو ثبّت الملف من إشعار التحميل.');
        }
        break;
      case 'failed':
        _fail(st.error ?? 'فشل التحديث');
        break;
      case 'success':
        _timer?.cancel();
        if (mounted) Navigator.of(context).maybePop();
        break;
    }
  }

  Future<void> _install() async {
    _installAsked = true;
    _timer?.cancel();
    try {
      final r = await UpdateService.install();
      if (!mounted) return;
      if (r == 'PERMISSION') {
        setState(() => _phase = _Phase.needPermission);
      } else {
        setState(() => _phase = _Phase.installing);
        _poll();
      }
    } catch (e) {
      _fail(rawError(e));
    }
  }

  Future<void> _openConfirm() async {
    try {
      await UpdateService.confirm();
    } catch (_) {}
  }

  void _fail(String message) {
    _timer?.cancel();
    if (!mounted) return;
    setState(() {
      _phase = _Phase.failed;
      _error = message;
    });
  }

  Future<void> _cancel() async {
    _timer?.cancel();
    try {
      await UpdateService.cancel();
    } catch (_) {}
    if (mounted) setState(() => _phase = _Phase.idle);
  }

  String get _notes {
    final cleaned = widget.info.notes
        .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
        .replaceAll('**', '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    return cleaned.length > 700 ? '${cleaned.substring(0, 700)}…' : cleaned;
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final info = widget.info;
    final size = fmtBytes(info.size);
    final busy = _phase == _Phase.downloading || _phase == _Phase.installing || _phase == _Phase.confirm;
    return Container(
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
      decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
      padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(context).viewPadding.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2)))),
        const SizedBox(height: Sp.lg),
        Row(children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: vk.accent.withOpacity(0.12), borderRadius: BorderRadius.circular(Rd.lg)),
            child: Ico(VI.system_update_rounded, color: vk.accent, size: 22),
          ),
          const SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('تحديث جديد متاح', style: context.tt.titleMedium),
              Text('الإصدار ${info.tag}${size.isEmpty ? '' : ' · $size'}', style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
            ]),
          ),
        ]),
        if (_notes.isNotEmpty) ...[
          const SizedBox(height: Sp.lg),
          Text('الجديد', style: context.tt.labelLarge),
          const SizedBox(height: Sp.xs),
          Flexible(
            child: SingleChildScrollView(
              child: Text(_notes, style: context.tt.bodyMedium?.copyWith(color: vk.textSecondary, height: 1.6)),
            ),
          ),
        ],
        const SizedBox(height: Sp.lg),
        _status(context),
        const SizedBox(height: Sp.md),
        _actions(context, busy),
      ]),
    );
  }

  Widget _status(BuildContext context) {
    final vk = context.vk;
    switch (_phase) {
      case _Phase.idle:
        return Text('التنزيل بيتم في الخلفية وبياناتك وإعداداتك بتفضل زي ما هي. ممكن أندرويد يطلب منك تأكيد واحد قبل التثبيت.', style: context.tt.bodySmall?.copyWith(color: vk.textSecondary, height: 1.6));
      case _Phase.downloading:
        final pct = _progress == null ? '' : '${(_progress! * 100).round()}%';
        final bytes = _total > 0 ? '${fmtBytes(_done)} من ${fmtBytes(_total)}' : '';
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(value: _progress, minHeight: 6, backgroundColor: vk.surfaceAlt, color: vk.primary),
          ),
          const SizedBox(height: Sp.sm),
          Text('جارٍ التنزيل… $pct  $bytes', style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
        ]);
      case _Phase.ready:
        return Text('التحديث نزل وجاهز. هيتثبت لما تضغط «ثبّت الآن»، مش هيتثبت لوحده ومش هتتغير الشاشة اللي إنت فيها.', style: context.tt.bodySmall?.copyWith(color: vk.textSecondary, height: 1.6));
      case _Phase.installing:
        return Row(children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: Sp.md),
          Expanded(child: Text('جارٍ التثبيت… ثواني وهيتقفل التطبيق ويفتح لوحده بعد ما يخلص.', style: context.tt.bodySmall?.copyWith(color: vk.textSecondary, height: 1.6))),
        ]);
      case _Phase.confirm:
        return Row(children: [
          Ico(VI.system_update_rounded, color: vk.accent, size: 20),
          const SizedBox(width: Sp.md),
          Expanded(child: Text('أندرويد محتاج تأكيدك مرة واحدة. اضغط «فتح شاشة التأكيد» وبعدها «تحديث»، والتطبيق هيفتح لوحده.', style: context.tt.bodySmall?.copyWith(color: vk.textSecondary, height: 1.6))),
        ]);
      case _Phase.needPermission:
        return Text('اسمح لـ ibetoo بتثبيت التطبيقات من صفحة الإعدادات اللي اتفتحت، وبعدين ارجع هنا وهيكمّل لوحده.', style: context.tt.bodySmall?.copyWith(color: vk.textSecondary, height: 1.6));
      case _Phase.failed:
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Ico(VI.error_outline_rounded, color: vk.danger, size: 20),
          const SizedBox(width: Sp.sm),
          Expanded(child: Text(_error ?? 'فشل التحديث', style: context.tt.bodySmall?.copyWith(color: vk.danger, height: 1.5))),
        ]);
    }
  }

  Widget _actions(BuildContext context, bool busy) {
    switch (_phase) {
      case _Phase.idle:
        return Row(children: [
          Expanded(child: VkButton(label: 'لاحقًا', mode: VkButtonMode.secondary, onPressed: () => Navigator.pop(context))),
          const SizedBox(width: Sp.sm),
          Expanded(flex: 2, child: VkButton(label: 'تحديث الآن', icon: VI.download_rounded, onPressed: _begin)),
        ]);
      case _Phase.downloading:
        return VkButton(label: 'إلغاء التنزيل', mode: VkButtonMode.secondary, onPressed: _cancel);
      case _Phase.ready:
        return Row(children: [
          Expanded(child: VkButton(label: 'لاحقًا', mode: VkButtonMode.secondary, onPressed: () => Navigator.pop(context))),
          const SizedBox(width: Sp.sm),
          Expanded(flex: 2, child: VkButton(label: 'ثبّت الآن', icon: VI.system_update_rounded, onPressed: () {
            _away = false;
            setState(() => _phase = _Phase.installing);
            _install();
          })),
        ]);
      case _Phase.installing:
        return VkButton(label: 'إغلاق (التثبيت مكمّل)', mode: VkButtonMode.secondary, onPressed: () => Navigator.pop(context));
      case _Phase.confirm:
        return VkButton(label: 'فتح شاشة التأكيد', icon: VI.system_update_rounded, onPressed: _openConfirm);
      case _Phase.needPermission:
        return VkButton(label: 'فتح الإعدادات مرة تانية', onPressed: _install);
      case _Phase.failed:
        return Row(children: [
          Expanded(child: VkButton(label: 'إغلاق', mode: VkButtonMode.secondary, onPressed: () => Navigator.pop(context))),
          const SizedBox(width: Sp.sm),
          Expanded(flex: 2, child: VkButton(label: 'حاول تاني', icon: VI.refresh_rounded, onPressed: _begin)),
        ]);
    }
  }
}
