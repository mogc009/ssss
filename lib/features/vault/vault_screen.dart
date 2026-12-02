import '../../core/icons/vk_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../player/player_screen.dart';
import 'vault_provider.dart';

/// Locks the vault and closes its private player when the app enters the background.
class VaultScreen extends ConsumerStatefulWidget {
  const VaultScreen({super.key});
  @override
  ConsumerState<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends ConsumerState<VaultScreen> with WidgetsBindingObserver {
  bool _busy=false;
  int _session=0;
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    VaultNotifier.channel.invokeMethod('secure',true);
  }
  @override void dispose(){
    WidgetsBinding.instance.removeObserver(this);
    VaultNotifier.channel.invokeMethod('secure',false);
    super.dispose();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.paused || state==AppLifecycleState.hidden){
      _session++;
      final route=ModalRoute.of(context);
      if(route!=null) Navigator.of(context).popUntil((r)=>r==route || r.isFirst);
      setState(() { _unlocked=false; _pin=''; _firstPin=null; });
    }
  }
  bool _unlocked = false;
  String _pin = '';
  String? _firstPin; // when creating a PIN
  String? _msg;

  void _tap(String d) async {
    final session=_session;
    final digits=ref.read(vaultProvider).digits;
    if (_busy || _pin.length >= digits) return;
    setState(() {
      _pin += d;
      _msg = null;
    });
    if (_pin.length < digits) return;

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
        _busy=true; try { await n.setPin(_pin); } finally { _busy=false; }
        if(session!=_session) return;
        if (mounted) setState(() => _unlocked = true);
      } else {
        setState(() {
          _firstPin = null;
          _pin = '';
          _msg = 'الرقمان غير متطابقين، ابدأ من جديد';
        });
      }
    } else {
      _busy=true; late bool ok; try { ok=await n.check(_pin); } finally { _busy=false; }
      if(session!=_session) return;
      if (!mounted) return;
      if (ok) {
        setState(() => _unlocked = true);
      } else {
        setState(() {
          _pin = '';
          _msg = 'راجع الرقم. بعد ٥ محاولات استنى شوية وجرب تاني';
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
          leading: IconButton(icon: const Ico(VI.arrow_forward_rounded), onPressed: () => Navigator.pop(context)),
          trailing: _unlocked
              ? IconButton(icon: const Ico(VI.lock_rounded), onPressed: () => Navigator.pop(context))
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
        ? (_firstPin == null ? 'أنشئ رقمًا سريًا (٦ أرقام)' : 'أكّد الرقم السري')
        : 'أدخل الرقم السري';
    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(color: vk.primaryTint, shape: BoxShape.circle),
        child: Ico(VI.lock_rounded, color: vk.accent, size: 20),
      ),
      const SizedBox(height: Sp.lg),
      Text(title, style: context.tt.titleMedium),
      if (!creating) IconButton(icon:const Ico(VI.fingerprint),onPressed:() async {
        final session=_session;
        final ok=await VaultNotifier.channel.invokeMethod<bool>('bio');
        if(mounted && session==_session && ok==true) setState(()=>_unlocked=true);
      }),
      const SizedBox(height: Sp.lg),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < v.digits; i++)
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
                                ? const Ico(VI.backspace_outlined)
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
        icon: VI.shield_outlined,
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
                builder: (_) => PlayerScreen(title: it.title, source: Uri(scheme:"content",host:"com.vidora.vidora.vault",pathSegments:[it.path.split("/").last]).toString(), audio: it.audio, thumbnail: it.thumbnail),
              ),
            ),
            trailing: PopupMenuButton<String>(
              icon: Ico(VI.more_vert_rounded, color: vk.textSecondary),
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
