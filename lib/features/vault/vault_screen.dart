import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../player/player_screen.dart';
import 'vault_provider.dart';

/// Private vault protected by a 4-digit PIN. Files are moved to app-private storage
/// and disappear from the gallery until restored.
class VaultScreen extends ConsumerStatefulWidget {
  const VaultScreen({super.key});
  @override
  ConsumerState<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends ConsumerState<VaultScreen> {
  bool _unlocked = false;
  String _pin = '';
  String? _firstPin; // when creating a PIN
  String? _msg;

  void _tap(String d) async {
    if (_pin.length >= 4) return;
    setState(() {
      _pin += d;
      _msg = null;
    });
    if (_pin.length < 4) return;

    final v = ref.read(vaultProvider);
    final n = ref.read(vaultProvider.notifier);
    if (!v.hasPin) {
      if (_firstPin == null) {
        setState(() {
          _firstPin = _pin;
          _pin = '';
          _msg = 'أعد كتابة الرقم السري للتأكيد';
        });
      } else if (_firstPin == _pin) {
        await n.setPin(_pin);
        if (mounted) setState(() => _unlocked = true);
      } else {
        setState(() {
          _firstPin = null;
          _pin = '';
          _msg = 'الرقمان غير متطابقين، ابدأ من جديد';
        });
      }
    } else {
      final ok = await n.check(_pin);
      if (!mounted) return;
      if (ok) {
        setState(() => _unlocked = true);
      } else {
        setState(() {
          _pin = '';
          _msg = 'الرقم السري غير صحيح';
        });
      }
    }
  }

  void _back() {
    if (_pin.isNotEmpty) setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final v = ref.watch(vaultProvider);
    return Scaffold(
      backgroundColor: vk.bg,
      body: Column(children: [
        PanelHeader(
          title: 'الخزنة الخاصة',
          leading: IconButton(icon: const Icon(Icons.arrow_forward_rounded), onPressed: () => Navigator.pop(context)),
          trailing: _unlocked
              ? IconButton(icon: const Icon(Icons.lock_rounded), onPressed: () => Navigator.pop(context))
              : null,
        ),
        Expanded(child: !v.loaded ? const SizedBox() : (_unlocked ? _list(v) : _lock(v))),
      ]),
    );
  }

  Widget _lock(VaultState v) {
    final vk = context.vk;
    final creating = !v.hasPin;
    final title = creating
        ? (_firstPin == null ? 'أنشئ رقمًا سريًا (4 أرقام)' : 'أكّد الرقم السري')
        : 'أدخل الرقم السري';
    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(color: vk.primaryTint, shape: BoxShape.circle),
        child: Icon(Icons.lock_rounded, color: vk.primary, size: 34),
      ),
      const SizedBox(height: Sp.lg),
      Text(title, style: context.tt.titleMedium),
      const SizedBox(height: Sp.lg),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < 4; i++)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 8),
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < _pin.length ? vk.primary : Colors.transparent,
              border: Border.all(color: i < _pin.length ? vk.primary : vk.textSecondary, width: 1.5),
            ),
          ),
      ]),
      SizedBox(
        height: 40,
        child: Center(child: Text(_msg ?? '', style: context.tt.bodyMedium?.copyWith(color: vk.danger))),
      ),
      for (final row in const [
        ['1', '2', '3'],
        ['4', '5', '6'],
        ['7', '8', '9'],
        ['', '0', '<'],
      ])
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final k in row)
            Padding(
              padding: const EdgeInsets.all(6),
              child: k.isEmpty
                  ? const SizedBox(width: 72, height: 72)
                  : Material(
                      color: vk.surface,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => k == '<' ? _back() : _tap(k),
                        child: SizedBox(
                          width: 72,
                          height: 72,
                          child: Center(
                            child: k == '<'
                                ? const Icon(Icons.backspace_outlined)
                                : Text(k, style: context.tt.headlineSmall),
                          ),
                        ),
                      ),
                    ),
            ),
        ]),
    ]);
  }

  Widget _list(VaultState v) {
    if (v.items.isEmpty) {
      return const EmptyState(
        icon: Icons.shield_outlined,
        title: 'الخزنة فاضية',
        subtitle: 'من تبويب التحميلات، اضغط ⋮ على أي ملف واختر "نقل إلى الخزنة".',
      );
    }
    final vk = context.vk;
    return ListView(padding: const EdgeInsets.only(top: Sp.lg), children: [
      VkGroup(children: [
        for (final it in v.items)
          VkCell(
            leading: MediaThumb(url: it.thumbnail, width: 72, height: 48, audio: it.audio),
            title: it.title,
            subtitle: it.audio ? 'صوت' : 'فيديو',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => PlayerScreen(title: it.title, source: it.path, isFile: true, audio: it.audio, thumbnail: it.thumbnail),
              ),
            ),
            trailing: PopupMenuButton<String>(
              icon: Icon(Icons.more_vert_rounded, color: vk.textSecondary),
              onSelected: (a) async {
                final n = ref.read(vaultProvider.notifier);
                if (a == 'restore') {
                  await n.restore(it);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تمت الاستعادة إلى المعرض')));
                  }
                } else {
                  await n.delete(it);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'restore', child: Text('استعادة للمعرض')),
                PopupMenuItem(value: 'delete', child: Text('حذف نهائي')),
              ],
            ),
          ),
      ]),
    ]);
  }
}
