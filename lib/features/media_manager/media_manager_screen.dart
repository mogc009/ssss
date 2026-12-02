import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/player/play.dart';
import '../../core/theme/icon_sizes.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/ui_kit.dart';
import '../media_tools/convert_sheet.dart';
import '../media_tools/media_range.dart';
import '../media_tools/rename_dialog.dart';
import '../media_tools/ringtone_sheet.dart';
import '../media_tools/share_sheet.dart';
import '../media_tools/trim_sheet.dart';

const _channel = MethodChannel('vidora/engine');
Future<T?> _device<T>(String op, [Map<String, Object?> args = const {}]) =>
    _channel.invokeMethod<T>('deviceMedia', {'op': op, ...args});

/// One audio or video file found on the phone.
class DeviceFile {
  final String uri, name, title, mime, folder;
  final int size, modified, durationMs, width, height;
  final bool video;
  const DeviceFile({
    required this.uri,
    required this.name,
    required this.title,
    required this.mime,
    required this.folder,
    required this.size,
    required this.modified,
    required this.durationMs,
    required this.width,
    required this.height,
    required this.video,
  });

  factory DeviceFile.fromMap(Map<Object?, Object?> m, bool video) {
    int n(String k) => (m[k] as num?)?.toInt() ?? 0;
    String s(String k) => (m[k] as String?) ?? '';
    return DeviceFile(
      uri: s('uri'),
      name: s('name'),
      title: s('title'),
      mime: s('mime'),
      folder: s('folder'),
      size: n('size'),
      modified: n('modified'),
      durationMs: n('durationMs'),
      width: n('width'),
      height: n('height'),
      video: video,
    );
  }

  /// The file name without its extension.
  String get baseName {
    final i = name.lastIndexOf('.');
    return i > 0 ? name.substring(0, i) : name;
  }

  String get shownName => baseName.isNotEmpty ? baseName : title;
}

/// Browse every audio / video file on the phone and manage it: play, rename, trim, compress / convert,
/// ringtone, share, delete. Results of trim / convert are saved as NEW items in the app library.
class MediaManagerScreen extends StatefulWidget {
  const MediaManagerScreen({super.key});
  @override
  State<MediaManagerScreen> createState() => _MediaManagerScreenState();
}

class _MediaManagerScreenState extends State<MediaManagerScreen> {
  int _tab = 0; // 0 audio, 1 video
  int _sort = 0; // 0 newest, 1 oldest, 2 name, 3 biggest
  bool? _allowed;
  bool _loading = false;
  String? _error;
  bool _searching = false;
  String _query = '';
  final _search = TextEditingController();
  final _sel = <String>{};
  final _data = <int, List<DeviceFile>>{};

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final ok = await _device<bool>('permission') ?? false;
      if (!mounted) return;
      setState(() => _allowed = ok);
      if (ok) await _load();
    } catch (e) {
      if (mounted) setState(() => _error = toolError(e));
    }
  }

  Future<void> _ask() async {
    try {
      final ok = await _device<bool>('requestPermission') ?? false;
      if (!mounted) return;
      setState(() => _allowed = ok);
      if (ok) await _load();
    } catch (e) {
      if (mounted) setState(() => _error = toolError(e));
    }
  }

  Future<void> _load({bool force = false}) async {
    final tab = _tab;
    if (!force && _data.containsKey(tab)) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await _device<List<Object?>>('list', {'kind': tab == 1 ? 'video' : 'audio'}) ?? const [];
      final files = [for (final m in raw) DeviceFile.fromMap(m as Map<Object?, Object?>, tab == 1)];
      if (!mounted) return;
      setState(() {
        _data[tab] = files;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = toolError(e);
        });
      }
    }
  }

  List<DeviceFile> get _shown {
    var l = List<DeviceFile>.of(_data[_tab] ?? const []);
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) l = l.where((f) => f.name.toLowerCase().contains(q) || f.title.toLowerCase().contains(q) || f.folder.toLowerCase().contains(q)).toList();
    switch (_sort) {
      case 1:
        l.sort((a, b) => a.modified.compareTo(b.modified));
        break;
      case 2:
        l.sort((a, b) => a.shownName.toLowerCase().compareTo(b.shownName.toLowerCase()));
        break;
      case 3:
        l.sort((a, b) => b.size.compareTo(a.size));
        break;
      default:
        l.sort((a, b) => b.modified.compareTo(a.modified));
    }
    return l;
  }

  void _toast(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  void _toggle(String uri) => setState(() => _sel.contains(uri) ? _sel.remove(uri) : _sel.add(uri));

  Future<void> _play(DeviceFile f, List<DeviceFile> shown) {
    final queue = f.video ? null : <Map<String, String>>[for (final x in shown) {'uri': x.uri, 'title': x.shownName}];
    return playMedia(uri: f.uri, audio: !f.video, queue: queue);
  }

  Future<void> _rename(DeviceFile f) async {
    final name = await showRenameDialog(context, current: f.shownName);
    if (name == null) return;
    try {
      await _device<Object>('rename', {'uri': f.uri, 'name': name});
      _toast('اتغير الاسم');
      await _load(force: true);
    } catch (e) {
      if (mounted) _toast(toolError(e));
    }
  }

  Future<void> _delete(List<DeviceFile> items) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(items.length == 1 ? 'حذف الملف؟' : 'حذف ${items.length} ملف؟'),
        content: const Text('هيتحذف من الموبايل نهائيًا.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ctx.vk.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    var failed = 0;
    String? why;
    for (final f in items) {
      try {
        await _device<Object>('delete', {'uri': f.uri});
      } catch (e) {
        failed++;
        why = toolError(e);
      }
    }
    if (!mounted) return;
    setState(_sel.clear);
    await _load(force: true);
    if (failed > 0 && mounted) _toast(items.length == 1 ? (why ?? 'تعذر الحذف') : 'اتحذف ${items.length - failed} وفشل $failed');
  }

  void _share(List<DeviceFile> items) {
    if (items.isEmpty) return;
    showShareSheet(
      context,
      paths: [for (final f in items) f.uri],
      title: items.length == 1 ? items.first.shownName : '${items.length} ملف',
      audio: items.every((f) => !f.video),
      bytes: items.fold<int>(0, (a, f) => a + f.size),
    );
  }

  Widget _menu(DeviceFile f) {
    return PopupMenuButton<String>(
      padding: EdgeInsets.zero,
      icon: Ico(VI.more_vert_rounded, size: IconSz.secondary + 2, color: context.vk.textTertiary),
      onSelected: (a) {
        switch (a) {
          case 'share':
            _share([f]);
            break;
          case 'rename':
            _rename(f);
            break;
          case 'trim':
            showTrimSheet(context, path: f.uri, isVideo: f.video, title: f.shownName);
            break;
          case 'convert':
            showConvertSheet(context, path: f.uri, isVideo: f.video, title: f.shownName);
            break;
          case 'ringtone':
            showRingtoneSheet(context, path: f.uri, title: f.shownName);
            break;
          case 'delete':
            _delete([f]);
            break;
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'rename', child: Text('إعادة تسمية')),
        const PopupMenuItem(value: 'trim', child: Text('قص')),
        PopupMenuItem(value: 'convert', child: Text(f.video ? 'ضغط / تغيير الحجم / تحويل' : 'تحويل / ضغط')),
        if (!f.video) const PopupMenuItem(value: 'ringtone', child: Text('تعيين كنغمة رنين')),
        const PopupMenuItem(value: 'share', child: Text('مشاركة')),
        const PopupMenuItem(value: 'delete', child: Text('حذف')),
      ],
    );
  }

  String _meta(DeviceFile f) {
    final parts = <String>[];
    if (f.durationMs > 0) parts.add(fmtDuration(f.durationMs ~/ 1000));
    if (f.video && f.height > 0) parts.add('${f.height}p');
    parts.add(fmtBytes(f.size));
    if (f.folder.isNotEmpty) parts.add(f.folder);
    return parts.join(' · ');
  }

  Widget _body(List<DeviceFile> files) {
    final vk = context.vk;
    if (_allowed == false) {
      return EmptyState(
        icon: VI.folder_open_rounded,
        title: 'محتاج إذن الوصول للملفات',
        subtitle: 'علشان أعرض الصوت والفيديو اللي على موبايلك وتتحكم فيهم.',
        action: Column(mainAxisSize: MainAxisSize.min, children: [
          FilledButton(onPressed: _ask, child: const Text('السماح بالوصول')),
          TextButton(onPressed: () => _channel.invokeMethod('openSettings', 'app'), child: const Text('فتح إعدادات التطبيق')),
        ]),
      );
    }
    if (_allowed == null || (_loading && !_data.containsKey(_tab))) return const Center(child: CircularProgressIndicator());
    if (_error != null && !_data.containsKey(_tab)) {
      return EmptyState(
        icon: VI.folder_open_rounded,
        title: 'تعذر عرض الملفات',
        subtitle: _error!,
        action: FilledButton(onPressed: () => _load(force: true), child: const Text('إعادة المحاولة')),
      );
    }
    if (files.isEmpty) {
      return EmptyState(
        icon: VI.folder_open_rounded,
        title: _query.isNotEmpty ? 'مفيش نتائج' : (_tab == 1 ? 'مفيش فيديوهات' : 'مفيش ملفات صوت'),
        subtitle: _query.isNotEmpty ? 'جرب كلمات تانية.' : 'مفيش ملفات من النوع ده على الجهاز.',
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(force: true),
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: Sp.xl),
        itemCount: files.length,
        itemBuilder: (_, i) {
          final f = files[i];
          final on = _sel.contains(f.uri);
          final selecting = _sel.isNotEmpty;
          return InkWell(
            key: ValueKey(f.uri),
            onTap: () => selecting ? _toggle(f.uri) : _play(f, files),
            onLongPress: () => _toggle(f.uri),
            child: AnimatedContainer(
              duration: Mo.toggle,
              color: on ? vk.primaryTint : Colors.transparent,
              padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: Sp.sm),
              child: Row(children: [
                _DeviceThumb(file: f, width: f.video ? 96 : 56, height: 54),
                const SizedBox(width: Sp.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(f.shownName, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyLarge),
                    const SizedBox(height: 2),
                    Text(_meta(f), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
                  ]),
                ),
                if (selecting)
                  Ico(on ? VI.check_circle_rounded : VI.radio_button_unchecked_rounded, size: IconSz.settings, color: on ? vk.accent : vk.textTertiary)
                else
                  _menu(f),
              ]),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final files = _allowed == true ? _shown : const <DeviceFile>[];
    final selecting = _sel.isNotEmpty;
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      backgroundColor: vk.bg,
      body: Column(children: [
        selecting
            ? Container(
                padding: EdgeInsets.fromLTRB(Sp.xs, top, Sp.xs, 0),
                height: 48 + top,
                color: vk.surface,
                child: Row(children: [
                  VkIconButton(VI.close_rounded, onPressed: () => setState(_sel.clear)),
                  Expanded(child: Text('${_sel.length} محدد', style: context.tt.titleMedium)),
                  VkIconButton(VI.select_all_rounded, tooltip: 'تحديد الكل', onPressed: () => setState(() => _sel.addAll(files.map((e) => e.uri)))),
                  VkIconButton(VI.share_rounded, tooltip: 'مشاركة', onPressed: () => _share(files.where((f) => _sel.contains(f.uri)).toList())),
                  VkIconButton(VI.delete_outline_rounded, tooltip: 'حذف', color: vk.danger, onPressed: () => _delete(files.where((f) => _sel.contains(f.uri)).toList())),
                ]),
              )
            : PanelHeader(
                title: 'ملفات الجهاز',
                leading: VkIconButton(VI.arrow_back_rounded, onPressed: () => Navigator.maybePop(context)),
                trailing: VkIconButton(
                  _searching ? VI.close_rounded : VI.search_rounded,
                  onPressed: () => setState(() {
                    _searching = !_searching;
                    if (!_searching) {
                      _query = '';
                      _search.clear();
                    }
                  }),
                ),
              ),
        AnimatedSize(
          duration: Mo.tab,
          child: _searching
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, 0),
                  child: TextField(
                    controller: _search,
                    autofocus: true,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(hintText: 'ابحث بالاسم أو المجلد', prefixIcon: Ico(VI.search_rounded, size: IconSz.field, color: vk.textTertiary)),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        VkTabs(
          labels: const ['صوت', 'فيديو'],
          index: _tab,
          onChanged: (i) {
            setState(() {
              _tab = i;
              _sel.clear();
            });
            if (_allowed == true) _load();
          },
        ),
        SizedBox(
          height: 52,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: Sp.sm), children: [
            PopupMenuButton<int>(
              onSelected: (v) => setState(() => _sort = v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 0, child: Text('الأحدث أولًا')),
                PopupMenuItem(value: 1, child: Text('الأقدم أولًا')),
                PopupMenuItem(value: 2, child: Text('الاسم')),
                PopupMenuItem(value: 3, child: Text('الأكبر حجمًا')),
              ],
              child: IgnorePointer(child: VkChip(label: const ['الأحدث', 'الأقدم', 'الاسم', 'الأكبر'][_sort], icon: VI.sort_rounded, selected: true, onTap: () {})),
            ),
            const SizedBox(width: Sp.sm),
            if (_allowed == true)
              Center(child: Text('${files.length} ملف', style: context.tt.bodySmall?.copyWith(color: vk.textSecondary))),
          ]),
        ),
        Expanded(child: _body(files)),
      ]),
    );
  }
}

/// Thumbnail made natively (MediaStore thumbnail or a video frame), cached for the session.
class _DeviceThumb extends StatefulWidget {
  final DeviceFile file;
  final double width, height;
  const _DeviceThumb({required this.file, required this.width, required this.height});
  static final _cache = <String, Uint8List?>{};
  static final _pending = <String, Future<Uint8List?>>{};

  static Future<Uint8List?> load(DeviceFile f) {
    if (_cache.containsKey(f.uri)) return Future.value(_cache[f.uri]);
    return _pending[f.uri] ??= _device<Uint8List>('thumb', {'uri': f.uri, 'video': f.video}).then<Uint8List?>((b) {
      _cache[f.uri] = b;
      return b;
    }).catchError((Object _) {
      _cache[f.uri] = null;
      return null;
    }).whenComplete(() => _pending.remove(f.uri));
  }

  @override
  State<_DeviceThumb> createState() => _DeviceThumbState();
}

class _DeviceThumbState extends State<_DeviceThumb> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = _DeviceThumb._cache[widget.file.uri];
    if (_bytes == null && !_DeviceThumb._cache.containsKey(widget.file.uri)) {
      _DeviceThumb.load(widget.file).then((b) {
        if (mounted && b != null) setState(() => _bytes = b);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final b = _bytes;
    return ClipRRect(
      borderRadius: BorderRadius.circular(Rd.lg),
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: b == null
            ? Container(
                color: vk.surfaceAlt,
                child: Center(child: Ico(widget.file.video ? VI.movie_outlined : VI.music_note_rounded, size: IconSz.media, color: vk.textTertiary)),
              )
            : Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 200),
      ),
    );
  }
}
