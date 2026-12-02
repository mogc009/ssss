import '../../core/safety/adult_guard.dart';
import '../../core/icons/vk_icons.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/engine/links.dart';
import '../../core/widgets/effects.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../downloads/downloads_provider.dart';
import '../formats/format_sheet.dart';
import '../player/listen.dart';
import '../../core/player/play.dart';
import 'sniffer.dart';

/// Everything that can be saved from the open page.
Future<void> showDetectedSheet(
  BuildContext context, {
  required String pageUrl,
  required String videoUrl,
  required String pageTitle,
  required String userAgent,
  required List<SniffedMedia> media,
  required bool hasVideo,
  required VoidCallback pausePage,
}) {
  if (AdultGuard.isAdultUrl(pageUrl) || AdultGuard.isAdultUrl(videoUrl) || AdultGuard.isAdultText(pageTitle)) {
    AdultGuard.warn();
    return Future<void>.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _DetectedSheet(
      pageUrl: pageUrl,
      videoUrl: videoUrl,
      pageTitle: pageTitle,
      userAgent: userAgent,
      media: media,
      hasVideo: hasVideo,
      pausePage: pausePage,
    ),
  );
}

class _DetectedSheet extends ConsumerStatefulWidget {
  final String pageUrl, videoUrl, pageTitle, userAgent;
  final List<SniffedMedia> media;
  final bool hasVideo;
  final VoidCallback pausePage;
  const _DetectedSheet({
    required this.pageUrl,
    required this.videoUrl,
    required this.pageTitle,
    required this.userAgent,
    required this.media,
    required this.hasVideo,
    required this.pausePage,
  });
  @override
  ConsumerState<_DetectedSheet> createState() => _DetectedSheetState();
}

class _DetectedSheetState extends ConsumerState<_DetectedSheet> {
  int _tab = 0;
  final _picked = <String>{};
  final _added = <String>{};
  final _variant = <String, int>{}; // chosen quality per group
  int _saving = 0, _total = 0;
  String? _note;
  Future<MediaInfo>? _info;
  bool _infoDone = false, _infoFailed = false;

  // direct files, checked one by one before they are shown
  bool _probing = false;
  List<MediaGroup> _groups = const [];
  int _drm = 0, _live = 0;

  List<SniffedMedia> get _files => widget.media.where((m) => !m.image).toList();
  List<SniffedMedia> get _images => widget.media.where((m) => m.image).toList();
  bool get _hasPage => widget.videoUrl.isNotEmpty && !isYoutubeBrowsePage(widget.videoUrl);
  // the engine understands the page: its answer is the one to show, raw files stay hidden
  bool get _engineOk => _hasPage && _infoDone && !_infoFailed;
  int get _mediaCount => _engineOk ? 1 : (_probing ? _files.length : _groups.length);

  @override
  void initState() {
    super.initState();
    if (_files.isEmpty && !widget.hasVideo && _images.isNotEmpty) _tab = 1;
    if (_hasPage) {
      _info = Engine.info(cleanMediaUrl(widget.videoUrl));
      _info!.then((_) {
        if (mounted) setState(() => _infoDone = true);
      }, onError: (Object _) {
        if (mounted) {
          setState(() {
            _infoDone = true;
            _infoFailed = true;
          });
        }
      });
    }
    _probe();
  }

  Future<void> _probe() async {
    final list = _files;
    if (list.isEmpty) return;
    setState(() => _probing = true);
    final r = await MediaProbe.resolve(list, referer: widget.pageUrl, ua: widget.userAgent);
    if (!mounted) return;
    setState(() {
      _probing = false;
      _groups = r.groups;
      _drm = r.drm;
      _live = r.live;
    });
  }

  String _title(MediaGroup g) {
    final generic = RegExp(r'^(file|video|index|master|playlist|manifest|stream|media|main|source|download)(\.\w+)?$', caseSensitive: false);
    if (g.name.isEmpty || generic.hasMatch(g.name) || RegExp(r'^\d+(\.\w+)?$').hasMatch(g.name)) {
      return widget.pageTitle.isNotEmpty ? widget.pageTitle : g.host;
    }
    return g.name;
  }

  String _variantLabel(MediaVariant v) {
    if (v.height != null) return '${v.height}p';
    if (v.bytes != null) return fmtBytes(v.bytes);
    return 'الأصلي';
  }

  Future<void> _downloadGroup(MediaGroup g) async {
    final idx = (_variant[g.key] ?? 0).clamp(0, g.variants.length - 1);
    final v = g.variants[idx];
    final DownloadOption option;
    if (g.audio) {
      option = const DownloadOption('صوت', true, 'ba/b', null, null, 'm4a', 0);
    } else if (v.height != null && g.stream) {
      final h = v.height!;
      option = DownloadOption('${h}p', false, 'bv*[height<=$h]+ba/b[height<=$h]/b', v.bytes, h);
    } else {
      option = const DownloadOption('من المتصفح', false, 'bv*+ba/b');
    }
    final title = widget.pageTitle.isNotEmpty ? widget.pageTitle : _title(g);
    try {
      final id = await ref.read(downloadsProvider.notifier).enqueueOne(
            title: title,
            url: v.url,
            thumbnail: g.poster.isEmpty ? null : g.poster,
            option: option,
            name: title,
            referer: widget.pageUrl,
            ua: widget.userAgent,
          );
      if (!mounted) return;
      setState(() {
        if (id != null) _added.add(g.key);
        // only an accepted task counts: a refused one is reported as it is
        _note = id == null ? 'الملف ده في التحميلات بالفعل' : 'اتضاف للتحميلات';
      });
    } catch (e) {
      if (mounted) setState(() => _note = 'مقدرتش أضيف التحميل: ${friendlyError(e)}');
    }
  }

  Future<void> _saveImages() async {
    final list = _images.where((m) => _picked.contains(m.url)).toList();
    if (list.isEmpty || _saving > 0) return;
    setState(() {
      _total = list.length;
      _saving = 1;
      _note = null;
    });
    var ok = 0;
    Object? error;
    for (var i = 0; i < list.length; i++) {
      if (!mounted) return;
      setState(() => _saving = i + 1);
      try {
        await Engine.saveImage(list[i].url, widget.pageUrl);
        ok++;
        _picked.remove(list[i].url);
      } catch (e) {
        error = e;
      }
    }
    if (!mounted) return;
    setState(() {
      _saving = 0;
      _note = error == null ? 'تم حفظ $ok صورة في المعرض ✅' : 'اتحفظ $ok من ${list.length} · ${rawError(error!).split('<-').first}';
    });
  }

  void _pageFormats() {
    Navigator.pop(context);
    final root = navigatorKey.currentContext;
    if (root != null) showFormatSheet(root, widget.videoUrl);
  }

  void _pageListen() {
    widget.pausePage();
    Navigator.pop(context);
    final root = navigatorKey.currentContext;
    if (root != null) showListenSheet(root, widget.videoUrl, title: widget.pageTitle.isEmpty ? null : widget.pageTitle);
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
      decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.only(top: Sp.sm, bottom: Sp.sm),
          child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2))),
        ),
        VkTabs(
          labels: ['فيديو وصوت ($_mediaCount)', 'صور (${_images.length})'],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        Flexible(child: _tab == 0 ? _mediaTab() : _imageTab()),
        if (_note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.lg, 0),
            child: Text(_note!, textAlign: TextAlign.center, style: context.tt.labelLarge?.copyWith(color: vk.accent)),
          ),
        if (_tab == 1 && _images.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.lg, 0),
            child: Row(children: [
              TextButton(
                onPressed: () => setState(() {
                  if (_picked.length == _images.length) {
                    _picked.clear();
                  } else {
                    _picked.addAll(_images.map((m) => m.url));
                  }
                }),
                child: Text(_picked.length == _images.length ? 'إلغاء الكل' : 'تحديد الكل'),
              ),
              const SizedBox(width: Sp.sm),
              Expanded(
                child: VkButton(
                  label: _saving > 0 ? 'بنحفظ $_saving من $_total' : 'حفظ المحدد (${_picked.length})',
                  icon: VI.download_rounded,
                  onPressed: _picked.isEmpty || _saving > 0 ? null : _saveImages,
                ),
              ),
            ]),
          ),
        SizedBox(height: Sp.md + MediaQuery.of(context).viewPadding.bottom),
      ]),
    );
  }

  Widget _iconBox(VIcon icon) {
    final vk = context.vk;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.lg)),
      child: Center(child: Ico(icon, size: 22, color: vk.accent)),
    );
  }

  Widget _compactButton(String label, VIcon icon, VoidCallback? onTap, {bool outline = false}) {
    final vk = context.vk;
    return SizedBox(
      height: 44,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: Sp.md),
          backgroundColor: outline ? Colors.transparent : vk.primary,
          foregroundColor: outline ? vk.text : vk.onPrimary,
          side: outline ? BorderSide(color: vk.borderStrong) : null,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Rd.lg)),
        ),
        onPressed: onTap,
        icon: Ico(icon, size: 18, color: outline ? vk.text : vk.onPrimary),
        label: Text(label, style: context.tt.labelLarge?.copyWith(color: outline ? vk.text : vk.onPrimary)),
      ),
    );
  }

  Widget _notice(VIcon icon, String text) {
    final vk = context.vk;
    return Container(
      margin: const EdgeInsets.only(top: Sp.sm),
      padding: const EdgeInsets.all(Sp.md),
      decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Ico(icon, size: 20, color: vk.textSecondary),
        const SizedBox(width: Sp.md),
        Expanded(child: Text(text, style: context.tt.bodySmall)),
      ]),
    );
  }

  Widget _videoCard() {
    final vk = context.vk;
    return FutureBuilder<MediaInfo>(
      future: _info,
      builder: (context, snap) {
        final info = snap.data;
        if (_infoFailed) {
          return _notice(VI.error_outline_rounded,
              'مقدرتش أحلل الفيديو ده من رابط الصفحة. لو الموقع بيشغّل ملفات مباشرة هتلاقيها تحت، ولو الفيديو محمي أو مش مدعوم مش هقدر أحمّله.');
        }
        final title = info?.title ?? (widget.pageTitle.isEmpty ? '' : widget.pageTitle);
        final dur = fmtDuration(info?.duration);
        return Container(
          padding: const EdgeInsets.all(Sp.md),
          decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.dialog)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              MediaThumb(url: info?.thumbnail, width: 112, height: 64, badge: dur.isEmpty ? null : dur),
              const SizedBox(width: Sp.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (title.isEmpty) ...[
                    const VkSkeleton(height: 14),
                    const SizedBox(height: 8),
                    const VkSkeleton(width: 100, height: 14),
                  ] else
                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall),
                  const SizedBox(height: 4),
                  Text(info?.uploader ?? Uri.tryParse(widget.videoUrl)?.host.replaceFirst(RegExp(r'^(www|m)\.'), '') ?? '',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
                ]),
              ),
            ]),
            const SizedBox(height: Sp.md),
            Row(children: [
              Expanded(child: _compactButton('تحميل', VI.download_rounded, info == null ? null : _pageFormats)),
              const SizedBox(width: Sp.sm),
              Expanded(child: _compactButton('استماع فقط', VI.headphones_rounded, info == null ? null : _pageListen, outline: true)),
            ]),
          ]),
        );
      },
    );
  }

  Widget _groupRow(MediaGroup g) {
    final vk = context.vk;
    final idx = (_variant[g.key] ?? 0).clamp(0, g.variants.length - 1);
    final v = g.variants[idx];
    final kind = g.audio
        ? 'صوت فقط'
        : switch (g.layout) {
            MediaStream.videoOnly => 'فيديو بدون صوت',
            MediaStream.audioOnly => 'صوت فقط',
            _ => 'فيديو',
          };
    final meta = [
      kind,
      g.stream ? (g.format == 'HLS' ? 'بث HLS' : 'بث DASH') : g.format,
      if (g.durationSec != null) fmtDuration(g.durationSec),
      if (!g.stream && v.bytes != null) fmtBytes(v.bytes),
    ].where((e) => e.isNotEmpty).join(' · ');
    final done = _added.contains(g.key);
    return Container(
      margin: const EdgeInsets.only(top: Sp.sm),
      padding: const EdgeInsetsDirectional.fromSTEB(Sp.md, Sp.sm, Sp.sm, Sp.sm),
      decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _iconBox(g.audio ? VI.music_note_rounded : VI.movie_rounded),
          const SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_title(g), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium),
              const SizedBox(height: 2),
              Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
              Text(g.host, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: context.tt.labelSmall?.copyWith(color: vk.textTertiary)),
            ]),
          ),
          SizedBox(
            width: 44,
            height: 44,
            child: IconButton.filledTonal(
              tooltip: 'تحميل',
              padding: EdgeInsets.zero,
              icon: Ico(done ? VI.check_rounded : VI.download_rounded, size: 20),
              onPressed: done ? null : () => _downloadGroup(g),
            ),
          ),
        ]),
        if (g.variants.length > 1 && !g.audio) ...[
          const SizedBox(height: Sp.sm),
          Wrap(spacing: Sp.sm, runSpacing: Sp.xs, children: [
            for (var i = 0; i < g.variants.length; i++)
              ChoiceChip(
                visualDensity: VisualDensity.compact,
                label: Text(_variantLabel(g.variants[i]) + (g.variants[i].height != null && g.variants[i].bytes != null ? ' · ${fmtBytes(g.variants[i].bytes)}' : '')),
                selected: i == idx,
                onSelected: done ? null : (_) => setState(() => _variant[g.key] = i),
              ),
          ]),
        ],
      ]),
    );
  }

  Widget _mediaTab() {
    final vk = context.vk;
    final showRaw = !_engineOk && !(_hasPage && !_infoDone);
    return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.xs, Sp.lg, Sp.sm), children: [
      if (!_hasPage)
        Container(
          padding: const EdgeInsets.all(Sp.md),
          decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
          child: Row(children: [
            Ico(VI.play_circle_outline_rounded, color: vk.accent, size: 22),
            const SizedBox(width: Sp.md),
            Expanded(
              child: Text('افتح الفيديو اللي عايزه الأول، وبعدها اضغط على سهم التحميل تاني عشان تختار الجودة أو تسمعه',
                  style: context.tt.bodySmall),
            ),
          ]),
        )
      else
        _videoCard(),
      if (showRaw) ...[
        if (_probing)
          Padding(
            padding: const EdgeInsets.only(top: Sp.md),
            child: Row(children: [
              const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: Sp.md),
              Text('بتأكد من الملفات اللي اتلقطت…', style: context.tt.bodySmall),
            ]),
          ),
        if (!_probing && _groups.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: Sp.lg),
            child: Text('ملفات اتأكدت منها في الصفحة', style: context.tt.labelLarge),
          ),
          for (final g in _groups) _groupRow(g),
        ],
        if (!_probing && _groups.isEmpty && _drm > 0)
          _notice(VI.lock_rounded, 'الفيديو ده محمي بحقوق نشر (DRM) ومش متاح تحميله.'),
        if (!_probing && _groups.isEmpty && _live > 0 && _drm == 0)
          _notice(VI.error_outline_rounded, 'ده بث مباشر لسه شغال، مش ملف كامل يتحمّل. جرب بعد ما ينتهي.'),
        if (!_probing && _groups.isEmpty && _drm == 0 && _live == 0 && _files.isNotEmpty && !_hasPage)
          _notice(VI.error_outline_rounded, 'مفيش ملف فيديو كامل متاح للتحميل في الصفحة دي. الموقع غالبًا بيبث على أجزاء أو الفيديو محمي.'),
      ],
    ]);
  }

  Widget _imageTab() {
    final vk = context.vk;
    final images = _images;
    if (images.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(Sp.xxl),
        child: Text('مفيش صور كبيرة اتلقطت. انزل في الصفحة شوية أو اضغط مطولًا على أي صورة.', textAlign: TextAlign.center),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      padding: const EdgeInsets.all(Sp.md),
      itemCount: images.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 6, crossAxisSpacing: 6),
      itemBuilder: (_, i) {
        final m = images[i];
        final on = _picked.contains(m.url);
        return GestureDetector(
          onTap: () => setState(() {
            if (!_picked.remove(m.url)) _picked.add(m.url);
          }),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Rd.xl),
            child: Stack(fit: StackFit.expand, children: [
              CachedNetworkImage(
                imageUrl: m.url,
                httpHeaders: {'Referer': widget.pageUrl, 'User-Agent': widget.userAgent},
                fit: BoxFit.cover,
                memCacheWidth: 360,
                placeholder: (_, __) => ColoredBox(color: vk.surfaceAlt),
                errorWidget: (_, __, ___) => ColoredBox(color: vk.surfaceAlt, child: Ico(VI.image_outlined, color: vk.textTertiary)),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                decoration: BoxDecoration(
                  color: on ? vk.primary.withAlpha(60) : Colors.transparent,
                  border: Border.all(color: on ? vk.primary : Colors.transparent, width: 3),
                  borderRadius: BorderRadius.circular(Rd.xl),
                ),
              ),
              Positioned(
                top: 6,
                right: 6,
                child: Ico(on ? VI.check_circle_rounded : VI.circle_outlined, color: on ? vk.primary : Colors.white),
              ),
            ]),
          ),
        );
      },
    );
  }
}
