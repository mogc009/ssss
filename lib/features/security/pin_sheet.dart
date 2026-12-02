import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import 'lock_screen.dart';

/// Asks for a PIN in a bottom sheet and returns it (null when closed).
/// [validate] runs when the PIN is complete: return a message to reject it, or null to accept.
Future<String?> showPinEntry(
  BuildContext context, {
  required String title,
  String? subtitle,
  int minLen = 4,
  int maxLen = 6,
  bool autoSubmit = false,
  Future<String?> Function(String pin)? validate,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _PinEntrySheet(title: title, subtitle: subtitle, minLen: minLen, maxLen: maxLen, autoSubmit: autoSubmit, validate: validate),
  );
}

class _PinEntrySheet extends StatefulWidget {
  final String title;
  final String? subtitle;
  final int minLen, maxLen;
  final bool autoSubmit;
  final Future<String?> Function(String pin)? validate;
  const _PinEntrySheet({required this.title, this.subtitle, required this.minLen, required this.maxLen, required this.autoSubmit, this.validate});
  @override
  State<_PinEntrySheet> createState() => _PinEntrySheetState();
}

class _PinEntrySheetState extends State<_PinEntrySheet> with TickerProviderStateMixin, PinShake<_PinEntrySheet> {
  String _pin = '';
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    shake.dispose();
    super.dispose();
  }

  void _digit(String d) {
    if (_busy || _pin.length >= widget.maxLen) return;
    setState(() {
      _pin += d;
      _error = null;
    });
    if (widget.autoSubmit && _pin.length == widget.maxLen) _submit();
  }

  void _back() {
    if (_busy || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submit() async {
    if (_busy || _pin.length < widget.minLen) return;
    setState(() => _busy = true);
    final pin = _pin;
    final err = widget.validate == null ? null : await widget.validate!(pin);
    if (!mounted) return;
    if (err == null) {
      Navigator.pop(context, pin);
      return;
    }
    HapticFeedback.heavyImpact();
    shake.forward(from: 0);
    setState(() {
      _busy = false;
      _pin = '';
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final dots = widget.autoSubmit ? widget.maxLen : _pin.length.clamp(widget.minLen, widget.maxLen);
    final ready = _pin.length >= widget.minLen && !_busy;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
      padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(context).viewPadding.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: Sp.lg),
          Text(widget.title, style: context.tt.titleMedium),
          const SizedBox(height: Sp.xs),
          SizedBox(
            height: 34,
            child: Text(
              _error ?? widget.subtitle ?? '',
              textAlign: TextAlign.center,
              maxLines: 2,
              style: context.tt.bodySmall?.copyWith(color: _error != null ? vk.danger : vk.textSecondary),
            ),
          ),
          const SizedBox(height: Sp.md),
          shaken(PinDots(count: dots, filled: _pin.length, error: _error != null)),
          const SizedBox(height: Sp.xl),
          PinKeypad(
            keySize: 60,
            enabled: !_busy,
            onDigit: _digit,
            onBackspace: _back,
            leftSlot: widget.autoSubmit
                ? null
                : IconButton.filled(
                    tooltip: 'تأكيد',
                    style: IconButton.styleFrom(
                      backgroundColor: ready ? vk.primary : vk.surfaceAlt,
                      foregroundColor: ready ? vk.onPrimary : vk.textDisabled,
                      fixedSize: const Size(52, 52),
                    ),
                    onPressed: ready ? _submit : null,
                    icon: const Ico(VI.check_rounded, size: 24),
                  ),
          ),
        ]),
      ),
    );
  }
}
