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
  int _saving = 0, _total = 0;
  String? _note;
  Future<MediaInfo>? _info;

  List<SniffedMedia> get _files => widget.media.where((m) => !m.image).toList();
  List<SniffedMedia> get _images => widget.media.where((m) => m.image).toList();

  @override
  void initState() {
    super.initState();
    if (_files.isEmpty && !widget.hasVideo && _images.isNotEmpty) _tab = 1;
    if (widget.videoUrl.isNotEmpty && !isYoutubeBrowsePage(widget.videoUrl)) {
      _info = Engine.info(cleanMediaUrl(widget.videoUrl));
      _info!.then((_) {}, onError: (Object _) {});
    }
  }

  Future<void> _downloadFile(SniffedMedia m) async {
    final option = m.audio
        ? DownloadOption('صوت', true, 'ba/b', null, null, m.extension == 'm4a' ? 'm4a' : 'mp3', 0)
        : const DownloadOption('من المتصفح', false, 'bv*+ba/b');
    final title = widget.pageTitle.isEmpty ? m.fileName : widget.pageTitle;
    try {
      final id = await ref.read(downloadsProvider.notifier).enqueueOne(
            title: title,
            url: m.url,
            thumbnail: m.poster.isEmpty ? null : m.poster,
            option: option,
            name: title,
            referer: widget.pageUrl,
            ua: widget.userAgent,
          );
      if (mounted) {
        setState(() {
          _added.add(m.url);
          _note = id == null ? 'الملف ده في التحميلات بالفعل' : 'بدأ التحميل ✅';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _note = friendlyError(e));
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
          padding: const EdgeInsets.symmetric(vertical: Sp.md),
          child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2))),
        ),
        VkTabs(
          labels: ['فيديو وصوت (${_files.length})', 'صور (${_images.length})'],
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

  Widget _videoCard() {
    final vk = context.vk;
    return FutureBuilder<MediaInfo>(
      future: _info,
      builder: (context, snap) {
        final info = snap.data;
        final title = info?.title ?? (widget.pageTitle.isEmpty ? '' : widget.pageTitle);
        return Container(
          padding: const EdgeInsets.all(Sp.md),
          decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.dialog)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              MediaThumb(url: info?.thumbnail, width: 124, height: 70, badge: fmtDuration(info?.duration).isEmpty ? null : fmtDuration(info?.duration)),
              const SizedBox(width: Sp.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (title.isEmpty) ...[
                    const VkSkeleton(height: 14),
                    const SizedBox(height: 8),
                    const VkSkeleton(width: 100, height: 14),
                  ] else
                    Text(title, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall),
                  const SizedBox(height: 4),
                  Text(info?.uploader ?? Uri.tryParse(widget.videoUrl)?.host.replaceFirst(RegExp(r'^(www|m)\.'), '') ?? '',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
                ]),
              ),
            ]),
            const SizedBox(height: Sp.md),
            Row(children: [
              Expanded(child: VkButton(label: 'تحميل', icon: VI.download_rounded, onPressed: _pageFormats)),
              const SizedBox(width: Sp.sm),
              Expanded(child: VkButton(label: 'استماع فقط', icon: VI.headphones_rounded, mode: VkButtonMode.outline, onPressed: _pageListen)),
            ]),
          ]),
        );
      },
    );
  }

  Widget _mediaTab() {
    final vk = context.vk;
    return ListView(shrinkWrap: true, padding: const EdgeInsets.all(Sp.lg), children: [
      if (widget.videoUrl.isEmpty)
        Container(
          padding: const EdgeInsets.all(Sp.lg),
          decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.dialog)),
          child: Row(children: [
            Ico(VI.play_circle_outline_rounded, color: vk.accent, size: 24),
            const SizedBox(width: Sp.md),
            Expanded(
              child: Text('افتح الفيديو اللي عايزه الأول، وبعدها اضغط على سهم التحميل تاني عشان تختار الجودة أو تسمعه',
                  style: context.tt.bodyMedium),
            ),
          ]),
        )
      else
        _videoCard(),
      if (_files.isNotEmpty) ...[
        const SizedBox(height: Sp.lg),
        Text('ملفات مباشرة اتلقطت من الصفحة', style: context.tt.labelLarge),
        for (final m in _files)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.xl)),
              child: Ico(m.audio ? VI.music_note_rounded : VI.movie_rounded, color: vk.accent),
            ),
            title: Text(m.fileName, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: context.tt.bodyMedium),
            subtitle: Text(
              '${m.extension == 'm3u8' || m.extension == 'mpd' ? 'بث متقطع' : m.extension.toUpperCase()} · ${Uri.parse(m.url).host}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textDirection: TextDirection.ltr,
              style: context.tt.bodySmall,
            ),
            trailing: IconButton.filledTonal(
              tooltip: 'تحميل',
              icon: Ico(_added.contains(m.url) ? VI.check_rounded : VI.arrow_downward_rounded),
              onPressed: _added.contains(m.url) ? null : () => _downloadFile(m),
            ),
          ),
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
