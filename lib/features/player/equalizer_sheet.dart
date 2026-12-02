import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/effects.dart';
import 'player_sheet.dart';

const _ch = MethodChannel('vidora/engine');

class _Eq {
  final bool available, on, bassSupported, loudSupported;
  final int min, max, preset, bass, loud;
  final List<int> freqs, levels;
  final List<String> presets;
  const _Eq({
    this.available = false,
    this.on = false,
    this.bassSupported = false,
    this.loudSupported = false,
    this.min = -1500,
    this.max = 1500,
    this.preset = -1,
    this.bass = 0,
    this.loud = 0,
    this.freqs = const [],
    this.levels = const [],
    this.presets = const [],
  });

  factory _Eq.fromMap(Map m) {
    final bands = (m['bands'] as List? ?? const []).whereType<Map>().toList();
    return _Eq(
      available: m['available'] == true,
      on: m['on'] == true,
      bassSupported: m['bassSupported'] == true,
      loudSupported: m['loudSupported'] == true,
      min: (m['min'] as num?)?.toInt() ?? -1500,
      max: (m['max'] as num?)?.toInt() ?? 1500,
      preset: (m['preset'] as num?)?.toInt() ?? -1,
      bass: (m['bass'] as num?)?.toInt() ?? 0,
      loud: (m['loud'] as num?)?.toInt() ?? 0,
      freqs: [for (final b in bands) (b['freq'] as num?)?.toInt() ?? 0],
      levels: [for (final b in bands) (b['level'] as num?)?.toInt() ?? 0],
      presets: [for (final s in (m['presets'] as List? ?? const [])) s.toString()],
    );
  }

  _Eq copy({bool? on, int? preset, int? bass, int? loud, List<int>? levels}) => _Eq(
        available: available,
        on: on ?? this.on,
        bassSupported: bassSupported,
        loudSupported: loudSupported,
        min: min,
        max: max,
        preset: preset ?? this.preset,
        bass: bass ?? this.bass,
        loud: loud ?? this.loud,
        freqs: freqs,
        levels: levels ?? this.levels,
        presets: presets,
      );
}

/// Equalizer with presets, one slider per band, bass boost and loudness. Saved on the phone.
Future<void> showEqualizerSheet(BuildContext context) {
  return showPlayerSheet(context, title: 'المعادل الصوتي', body: (_) => const _EqBody());
}

class _EqBody extends StatefulWidget {
  const _EqBody();
  @override
  State<_EqBody> createState() => _EqBodyState();
}

class _EqBodyState extends State<_EqBody> {
  _Eq _eq = const _Eq();
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final m = await _ch.invokeMapMethod<String, dynamic>('player', {'op': 'eqInfo'});
      if (mounted) {
        setState(() {
          _eq = m == null ? const _Eq() : _Eq.fromMap(m);
          _loaded = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _set(Map<String, Object?> args) async {
    try {
      await _ch.invokeMethod('player', {'op': 'eqSet', ...args});
    } catch (_) {}
  }

  String _hz(int f) => f >= 1000 ? '${(f / 1000).toStringAsFixed(f % 1000 == 0 ? 0 : 1)} كيلو' : '$f هرتز';
  String _db(int mb) => '${mb >= 0 ? '+' : ''}${(mb / 100).toStringAsFixed(1)} dB';

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    if (!_loaded) {
      return const Padding(padding: EdgeInsets.all(Sp.xl), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    if (!_eq.available) {
      return Padding(
        padding: const EdgeInsets.all(Sp.xl),
        child: Row(children: [
          Ico(VI.equalizer_rounded, color: vk.textTertiary, size: 28),
          const SizedBox(width: Sp.md),
          Expanded(child: Text('شغّل أي ملف صوتي الأول، وبعدها اضبط المعادل. لو الجهاز مش بيدعمه مش هيظهر هنا.', style: context.tt.bodySmall)),
        ]),
      );
    }
    final on = _eq.on;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(Sp.lg, 0, Sp.lg, Sp.md),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('تفعيل المعادل', style: context.tt.bodyLarge),
          value: on,
          onChanged: (v) {
            setState(() => _eq = _eq.copy(on: v));
            _set({'on': v});
          },
        ),
        if (_eq.presets.isNotEmpty) ...[
          Wrap(spacing: Sp.sm, runSpacing: Sp.sm, children: [
            for (var i = 0; i < _eq.presets.length; i++)
              _pill(_eq.presets[i], _eq.preset == i, on, () async {
                HapticFeedback.selectionClick();
                await _set({'preset': i, if (!on) 'on': true});
                await _load();
              }),
            _pill('مخصص', _eq.preset == -1, on, null),
          ]),
          const SizedBox(height: Sp.md),
        ],
        Directionality(
          textDirection: TextDirection.ltr,
          child: Column(children: [
            for (var i = 0; i < _eq.freqs.length; i++)
              Row(children: [
                SizedBox(width: 64, child: Text(_hz(_eq.freqs[i]), style: context.tt.labelSmall?.copyWith(color: vk.textSecondary))),
                Expanded(
                  child: _slider(
                    value: _eq.levels[i].toDouble().clamp(_eq.min.toDouble(), _eq.max.toDouble()),
                    min: _eq.min.toDouble(),
                    max: _eq.max.toDouble(),
                    enabled: on,
                    onChanged: (v) {
                      final l = [..._eq.levels]..[i] = v.round();
                      setState(() => _eq = _eq.copy(levels: l, preset: -1));
                      _set({'band': i, 'level': v.round(), if (!on) 'on': true});
                    },
                  ),
                ),
                SizedBox(width: 62, child: Text(_db(_eq.levels[i]), textAlign: TextAlign.end, style: context.tt.labelSmall?.copyWith(color: vk.textSecondary))),
              ]),
          ]),
        ),
        const SizedBox(height: Sp.sm),
        if (_eq.bassSupported) _single('تعزيز الباس', _eq.bass / 1000, on, (v) {
              setState(() => _eq = _eq.copy(bass: (v * 1000).round()));
              _set({'bass': (v * 1000).round(), if (!on) 'on': true});
            }, '${(_eq.bass / 10).round()}%'),
        if (_eq.loudSupported) _single('رفع مستوى الصوت', _eq.loud / 1500, on, (v) {
              setState(() => _eq = _eq.copy(loud: (v * 1500).round()));
              _set({'loud': (v * 1500).round(), if (!on) 'on': true});
            }, '+${(_eq.loud / 100).toStringAsFixed(1)} dB'),
        const SizedBox(height: Sp.sm),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () async {
              await _set({'reset': true});
              await _load();
            },
            icon: Ico(VI.restore_rounded, size: 18, color: vk.accent),
            label: Text('إعادة الضبط', style: TextStyle(color: vk.accent)),
          ),
        ),
      ],
    );
  }

  Widget _single(String label, double value, bool enabled, ValueChanged<double> onChanged, String valueLabel) {
    final vk = context.vk;
    return Row(children: [
      SizedBox(width: 96, child: Text(label, style: context.tt.labelSmall?.copyWith(color: vk.textSecondary))),
      Expanded(child: _slider(value: value.clamp(0.0, 1.0), min: 0, max: 1, enabled: enabled, onChanged: onChanged)),
      SizedBox(width: 62, child: Text(valueLabel, textAlign: TextAlign.end, style: context.tt.labelSmall?.copyWith(color: vk.textSecondary))),
    ]);
  }

  Widget _slider({required double value, required double min, required double max, required bool enabled, required ValueChanged<double> onChanged}) {
    final vk = context.vk;
    return SizedBox(
      height: 34,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 3,
          activeTrackColor: enabled ? vk.primary : vk.textDisabled,
          inactiveTrackColor: vk.separator,
          thumbColor: enabled ? vk.primary : vk.textDisabled,
          overlayColor: vk.primary.withAlpha(40),
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0, pressedElevation: 0),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        ),
        child: Slider(value: value, min: min, max: max, onChanged: onChanged),
      ),
    );
  }

  Widget _pill(String label, bool selected, bool on, VoidCallback? tap) {
    final vk = context.vk;
    final active = selected;
    return Pressable(
      onTap: tap,
      child: Container(
        height: 32,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: active ? vk.primary : vk.surfaceAlt, borderRadius: BorderRadius.circular(16)),
        child: Text(label, style: context.tt.labelMedium?.copyWith(color: active ? vk.onPrimary : (on ? vk.text : vk.textSecondary), fontWeight: active ? FontWeight.w700 : FontWeight.w500)),
      ),
    );
  }
}
