import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';

/// WhatsApp / WhatsApp Business statuses. The user picks the status folder once (system file
/// picker) and can then preview and save several statuses to the gallery.
class StatusScreen extends StatefulWidget {
  const StatusScreen({super.key});
  @override
  State<StatusScreen> createState() => _StatusScreenState();
}

class _StatusScreenState extends State<StatusScreen> with WidgetsBindingObserver {
  int _src = 0; // 0 WhatsApp, 1 WhatsApp Business
  int _type = 0; // 0 images, 1 videos
  bool _loading = false;
  final _lists = <int, List<StatusFile>>{};
  final _info = <int, Map<String, dynamic>>{};
  final _errors = <int, String>{};
  final _thumbs = <String, Future<Uint8List?>>{};
  final _sel = <String>{};
  Timer? _sync;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    // keep in sync with WhatsApp while this screen is open (new statuses appear without pull-to-refresh)
    _sync = Timer.periodic(const Duration(seconds: 12), (_) {
      if (mounted && !_loading && _sel.isEmpty && _lists[_src] != null) _load(silent: true);
    });
  }

  @override
  void dispose() {
    _sync?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // coming back from WhatsApp: refresh right away
    if (state == AppLifecycleState.resumed && mounted) _load(silent: true);
  }

  Future<void> _load({bool silent = false}) async {
    final src = _src;
    final business = src == 1;
    if (!silent) {
      setState(() {
        _loading = true;
        _errors.remove(src);
      });
    }
    try {
      final info = await Engine.statusInfo(business);
      _info[src] = info;
      // a saved folder grant is enough: never block on the "installed" flag (Android can hide other apps)
      if (info['access'] == true) {
        _lists[src] = await Engine.statusList(business);
      } else {
        _lists.remove(src);
      }
    } catch (e) {
      final raw = rawError(e);
      if (raw.contains('NO_ACCESS')) {
        _lists.remove(src);
        _info[src] = {...?_info[src], 'access': false};
        try {
          await Engine.statusReset(business);
        } catch (_) {}
      } else if (!silent) {
        _errors[src] = raw;
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pick() async {
    final ok = await Engine.statusPick(_src == 1);
    if (ok) await _load();
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _save() async {
    final files = (_lists[_src] ?? const <StatusFile>[]).where((f) => _sel.contains(f.uri)).toList();
    var ok = 0;
    String? err;
    for (final f in files) {
      try {
        await Engine.statusSave(f.uri, 'status_${f.name}', f.mime);
        ok++;
      } catch (e) {
        err = rawError(e);
      }
    }
    if (!mounted) return;
    setState(() => _sel.clear());
    _snack(ok > 0 ? 'تم حفظ $ok في المعرض' : 'تعذر الحفظ: ${err ?? ''}');
  }

  Future<void> _preview(StatusFile f) async {
    if (f.video) {
      await const MethodChannel('vidora/engine').invokeMethod('play', {'uri': f.uri, 'audio': false});
      return;
    }
    final bytes = await Engine.statusBytes(f.uri);
    if (!mounted || bytes == null) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(children: [
          Center(child: InteractiveViewer(child: Image.memory(bytes))),
          SafeArea(child: IconButton(icon: const Icon(Icons.close_rounded, color: Colors.white), onPressed: () => Navigator.pop(ctx))),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Scaffold(
      body: Column(children: [
        PanelHeader(
          title: 'حالات واتساب',
          leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => Navigator.pop(context)),
          trailing: IconButton(icon: const Icon(Icons.folder_open_rounded), tooltip: 'تغيير المجلد', onPressed: _pick),
        ),
        VkTabs(
          labels: const ['واتساب', 'واتساب Business'],
          index: _src,
          onChanged: (i) {
            setState(() {
              _src = i;
              _sel.clear();
            });
            if (!_lists.containsKey(i)) _load();
          },
        ),
        VkTabs(
          labels: const ['الصور', 'الفيديوهات'],
          index: _type,
          onChanged: (i) => setState(() {
            _type = i;
            _sel.clear();
          }),
        ),
        Expanded(child: _body(vk)),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: _sel.isEmpty
              ? const SizedBox(width: double.infinity)
              : Container(
                  padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.md + MediaQuery.of(context).viewPadding.bottom),
                  color: vk.surface,
                  child: Row(children: [
                    Expanded(child: VkButton(label: 'حفظ ${_sel.length} في المعرض', icon: Icons.download_rounded, onPressed: _save)),
                    const SizedBox(width: Sp.sm),
                    IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(_sel.clear)),
                  ]),
                ),
        ),
      ]),
    );
  }

  Widget _body(VkTokens vk) {
    final name = _src == 1 ? 'واتساب Business' : 'واتساب';
    final info = _info[_src];
    final list = _lists[_src];
    if (_errors[_src] != null) {
      return EmptyState(
        icon: Icons.error_outline_rounded,
        title: 'تعذر قراءة الحالات',
        subtitle: _errors[_src]!,
        action: VkButton(label: 'إعادة المحاولة', expand: false, mode: VkButtonMode.secondary, onPressed: _load),
      );
    }
    if (list == null && _loading) {
      return GridView.builder(
        padding: const EdgeInsets.all(Sp.md),
        itemCount: 9,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 6, crossAxisSpacing: 6),
        itemBuilder: (_, __) => const VkSkeleton(height: 100, radius: Rd.lg),
      );
    }
    if (info != null && info['installed'] == false && list == null) {
      return EmptyState(
        icon: Icons.phonelink_erase_rounded,
        title: 'مش قادرين نلاقي $name',
        subtitle: 'لو $name متسطب عندك، اختار مجلد الحالات بنفسك وهنعرضها.',
        action: VkButton(label: 'اختيار المجلد', icon: Icons.folder_open_rounded, expand: false, onPressed: _pick),
      );
    }
    if (list == null) {
      final modern = ((info?['sdk'] as num?)?.toInt() ?? 30) >= 30;
      return EmptyState(
        icon: Icons.folder_special_rounded,
        title: 'اختار مجلد الحالات مرة واحدة',
        subtitle: modern
            ? 'أندرويد بيمنع قراءة الحالات مباشرة. هيفتح مدير الملفات على مجلد الحالات: اضغط «استخدام هذا المجلد» ثم «السماح». لو فتح على مكان تاني، ادخل Android ← media ← ${_src == 1 ? 'com.whatsapp.w4b' : 'com.whatsapp'} ← ${_src == 1 ? 'WhatsApp Business' : 'WhatsApp'} ← Media ← .Statuses'
            : 'هيفتح مدير الملفات على مجلد الحالات: اضغط «استخدام هذا المجلد» ثم «السماح». لو فتح على مكان تاني، ادخل ${_src == 1 ? 'WhatsApp Business' : 'WhatsApp'} ← Media ← .Statuses',
        action: VkButton(label: 'اختيار المجلد', icon: Icons.folder_open_rounded, expand: false, onPressed: _pick),
      );
    }
    final shown = list.where((f) => _type == 1 ? f.video : !f.video).toList();
    if (shown.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(children: [
          SizedBox(
            height: 420,
            child: EmptyState(
              icon: _type == 1 ? Icons.videocam_off_rounded : Icons.image_not_supported_rounded,
              title: 'مفيش ${_type == 1 ? 'فيديوهات' : 'صور'} دلوقتي',
              subtitle: 'افتح $name واتفرج على الحالات الأول، وبعدها اسحب لتحديث الشاشة. لو لسه فاضية، اتأكد إنك اخترت المجلد الصح (.Statuses).',
            ),
          ),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: GridView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(Sp.md),
        itemCount: shown.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 6, crossAxisSpacing: 6),
        itemBuilder: (_, i) {
          final f = shown[i];
          final on = _sel.contains(f.uri);
          final thumb = _thumbs.putIfAbsent(f.uri, () => Engine.statusThumb(f.uri, f.video));
          return GestureDetector(
            onTap: () {
              if (_sel.isNotEmpty) {
                setState(() => on ? _sel.remove(f.uri) : _sel.add(f.uri));
              } else {
                _preview(f);
              }
            },
            onLongPress: () => setState(() => on ? _sel.remove(f.uri) : _sel.add(f.uri)),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Rd.lg),
              child: Stack(fit: StackFit.expand, children: [
                Container(color: vk.surfaceAlt),
                FutureBuilder<Uint8List?>(
                  future: thumb,
                  builder: (_, s) => s.data == null
                      ? const SizedBox.shrink()
                      : Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true),
                ),
                AnimatedContainer(duration: const Duration(milliseconds: 150), color: on ? vk.primary.withAlpha(90) : Colors.transparent),
                if (f.video) const Positioned(bottom: 6, left: 6, child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 22)),
                Positioned(
                  top: 6,
                  right: 6,
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: on ? vk.primary : Colors.black38, border: Border.all(color: Colors.white, width: 1.5)),
                    child: on ? Icon(Icons.check_rounded, size: 14, color: vk.onPrimary) : null,
                  ),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }
}
