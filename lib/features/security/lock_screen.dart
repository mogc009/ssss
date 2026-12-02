import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/brand_mark.dart';
import 'app_lock.dart';

/// Number pad shared by the lock screen and the PIN sheets. Always left-to-right, like a phone dialer.
class PinKeypad extends StatelessWidget {
  final double keySize;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final Widget? leftSlot; // bottom-left: fingerprint on the lock screen, "confirm" while choosing a PIN
  final bool enabled;
  const PinKeypad({
    super.key,
    required this.onDigit,
    required this.onBackspace,
    this.keySize = 68,
    this.leftSlot,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    Widget digit(String d) => _PinKey(
          size: keySize,
          onTap: enabled ? () => onDigit(d) : null,
          child: Text(d, style: TextStyle(fontSize: keySize * 0.36, fontWeight: FontWeight.w500, color: vk.text)),
        );
    Widget row(List<Widget> c) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < c.length; i++) ...[
              if (i > 0) SizedBox(width: keySize * 0.34),
              c[i],
            ],
          ]),
        );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        row([digit('1'), digit('2'), digit('3')]),
        row([digit('4'), digit('5'), digit('6')]),
        row([digit('7'), digit('8'), digit('9')]),
        row([
          SizedBox(width: keySize, height: keySize, child: Center(child: leftSlot)),
          digit('0'),
          _PinKey(
            size: keySize,
            plain: true,
            onTap: enabled ? onBackspace : null,
            child: Ico(VI.backspace_outlined, size: 24, color: vk.textSecondary),
          ),
        ]),
      ]),
    );
  }
}

class _PinKey extends StatelessWidget {
  final double size;
  final Widget child;
  final VoidCallback? onTap;
  final bool plain;
  const _PinKey({required this.size, required this.child, this.onTap, this.plain = false});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return SizedBox(
      width: size,
      height: size,
      child: Material(
        color: plain ? Colors.transparent : vk.surfaceAlt,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap!();
                },
          child: Center(child: child),
        ),
      ),
    );
  }
}

/// The row of dots that shows how many digits were typed.
class PinDots extends StatelessWidget {
  final int count;
  final int filled;
  final bool error;
  const PinDots({super.key, required this.count, required this.filled, this.error = false});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < count; i++)
        AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          margin: const EdgeInsets.symmetric(horizontal: 7),
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: i < filled ? (error ? vk.danger : vk.primary) : Colors.transparent,
            border: Border.all(color: i < filled ? (error ? vk.danger : vk.primary) : vk.borderStrong, width: 1.6),
          ),
        ),
    ]);
  }
}

/// Small helper: a shaking animation for a wrong PIN.
mixin PinShake<T extends StatefulWidget> on State<T>, TickerProvider {
  late final AnimationController shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));

  Widget shaken(Widget child) => AnimatedBuilder(
        animation: shake,
        builder: (_, c) => Transform.translate(offset: Offset(sin(shake.value * pi * 6) * 10 * (1 - shake.value), 0), child: c),
        child: child,
      );
}

/// Full-screen lock. Shown above the whole app while [AppLock.locked] is true.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});
  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> with TickerProviderStateMixin, PinShake<LockScreen> {
  final _lock = AppLock.instance;
  String _pin = '';
  String? _message;
  bool _wrong = false;
  bool _checking = false;
  bool _bioOk = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_lock.isBlocked) {
        setState(() => _message = 'استنى ${AppLock.waitText(_lock.blockedFor)} وجرّب تاني');
      } else if (_message != null && _message!.startsWith('استنى')) {
        setState(() => _message = null);
      }
    });
    _lock.biometricAvailable().then((ok) {
      if (!mounted) return;
      setState(() => _bioOk = ok && _lock.biometric);
      if (_bioOk) Future<void>.delayed(const Duration(milliseconds: 350), _askBiometric);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    shake.dispose();
    super.dispose();
  }

  Future<void> _askBiometric() async {
    if (!mounted || !_lock.locked) return;
    await _lock.unlockWithBiometric();
  }

  void _digit(String d) {
    if (_checking || _pin.length >= _lock.pinLength) return;
    setState(() {
      _pin += d;
      _wrong = false;
      if (_message != null && !_message!.startsWith('استنى')) _message = null;
    });
    if (_pin.length == _lock.pinLength) _submit();
  }

  void _back() {
    if (_checking || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submit() async {
    _checking = true;
    final pin = _pin;
    final err = await _lock.check(pin);
    if (!mounted) return;
    _checking = false;
    if (err == null) {
      HapticFeedback.lightImpact();
      _lock.unlock();
      return;
    }
    HapticFeedback.heavyImpact();
    shake.forward(from: 0);
    setState(() {
      _pin = '';
      _wrong = true;
      _message = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final compact = MediaQuery.sizeOf(context).height < 640;
    return Scaffold(
      backgroundColor: vk.bg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              IbMark(size: compact ? 44 : 56, tile: true),
              SizedBox(height: compact ? Sp.md : Sp.lg),
              Text('ibetoo مقفول', style: context.tt.titleLarge),
              const SizedBox(height: Sp.xs),
              SizedBox(
                height: 36,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Sp.xl),
                  child: Text(
                    _message ?? 'اكتب الرقم السري لفتح التطبيق',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: context.tt.bodySmall?.copyWith(color: _wrong ? vk.danger : vk.textSecondary),
                  ),
                ),
              ),
              SizedBox(height: compact ? Sp.md : Sp.lg),
              shaken(PinDots(count: _lock.pinLength, filled: _pin.length, error: _wrong)),
              SizedBox(height: compact ? Sp.lg : Sp.xl),
              PinKeypad(
                keySize: compact ? 60 : 68,
                enabled: !_lock.isBlocked && !_checking,
                onDigit: _digit,
                onBackspace: _back,
                leftSlot: _bioOk
                    ? IconButton(
                        tooltip: 'بصمة',
                        onPressed: _askBiometric,
                        icon: Ico(VI.fingerprint, size: 30, color: vk.accent),
                      )
                    : null,
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
