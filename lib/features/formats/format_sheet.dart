import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/settings/settings_provider.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../downloads/downloads_provider.dart';

Future<void> showFormatSheet(BuildContext context, String url) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => FormatSheet(url: url),
  );
}

bool _isPlaylistUrl(String u) {
  final l = u.toLowerCase();
  return l.contains('/playlist?') || RegExp(r'^https?://(?:www\.|m\.)?youtube\.com/(?:@|channel/|user/|c/)').hasMatch(l) || l.contains('/sets/') || l.contains('/album/');
}

bool _hasList(String u) => u.toLowerCase().contains('list=');

const _playlistOptions = <DownloadOption>[
  DownloadOption('1080p', false, 'bv*[height<=1080]+ba/b[height<=1080]/b'),
  DownloadOption('720p', false, 'bv*[height<=720]+ba/b[height<=720]/b'),
  DownloadOption('480p', false, 'bv*[height<=480]+ba/b[height<=480]/b'),
  DownloadOption('360p', false, 'bv*[height<=360]+ba/b[height<=360]/b'),
  DownloadOption('MP3 صوت', true, 'ba/b'),
];

class FormatSheet extends ConsumerStatefulWidget {
  final String url;
  const FormatSheet({super.key, required this.url});
  @override
  ConsumerState<FormatSheet> createState() => _FormatSheetState();
}

class _FormatSheetState extends ConsumerState<FormatSheet> {
  Future<MediaInfo>? _info;
  Future<PlaylistInfo>? _playlist;
  bool _playlistMode = false;
  int _selected = -1;
  final _excluded = <int>{};
  int _plQuality = 1;

  @override
  void initState() {
    super.initState();
    if (_isPlaylistUrl(widget.url)) {
      _playlistMode = true;
      _playlist = Engine.playlist(widget.url);
    } else {
      _info = Engine.info(widget.url);
    }
  }

  int _initialIndex(List<DownloadOption> opts, String q) {
    if (q == 'audio') {
      final i = opts.indexWhere((o) => o.audio);
      return i < 0 ? 0 : i;
    }
    final target = int.tryParse(q);
    if (target == null) return 0;
    for (var i = 0; i < opts.length; i++) {
      final h = int.tryParse(opts[i].label.replaceAll('p', ''));
      if (!opts[i].audio && h != null && h <= target) return i;
    }
    return 0;
  }

  Future<bool> _wifiOk() async {
    if (!ref.read(settingsProvider).wifiOnly) return true;
    bool wifi = false;
    try {
      wifi = await Engine.isWifi();
    } catch (_) {}
    if (!wifi && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('خيار "واي فاي فقط" مفعّل. اتصل بشبكة واي فاي.')));
    }
    return wifi;
  }

  void _done(String msg) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Container(
      decoration: BoxDecoration(
        color: vk.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
      padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(context).viewPadding.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.separator, borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: Sp.lg),
          _playlistMode ? _playlistView() : _singleView(),
        ]),
      ),
    );
  }

  Widget _singleView() {
    final vk = context.vk;
    return FutureBuilder<MediaInfo>(
      future: _info,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return _loading();
        if (snap.hasError) return _error(snap.error!, () => setState(() => _info = Engine.info(widget.url)));
        final info = snap.data!;
        if (_selected < 0) _selected = _initialIndex(info.options, ref.read(settingsProvider).quality);
        final sel = info.options[_selected.clamp(0, info.options.length - 1)];
        final dur = fmtDuration(info.duration);
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            MediaThumb(url: info.thumbnail, width: 128, height: 72, badge: dur.isEmpty ? null : dur),
            const SizedBox(width: Sp.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(info.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall),
                if (info.uploader != null) ...[
                  const SizedBox(height: 4),
                  Text(info.uploader!, style: context.tt.bodySmall),
                ],
              ]),
            ),
          ]),
          const SizedBox(height: Sp.lg),
          Text('اختر الجودة', style: context.tt.labelMedium?.copyWith(color: vk.textSecondary)),
          const SizedBox(height: Sp.sm),
          Wrap(spacing: Sp.sm, runSpacing: Sp.sm, children: [
            for (var i = 0; i < info.options.length; i++)
              VkChip(
                label: info.options[i].bytes == null
                    ? info.options[i].label
                    : '${info.options[i].label} · ${fmtBytes(info.options[i].bytes)}',
                icon: info.options[i].audio ? Icons.music_note_rounded : Icons.videocam_rounded,
                selected: i == _selected,
                onTap: () => setState(() => _selected = i),
              ),
          ]),
          const SizedBox(height: Sp.xl),
          VkButton(
            label: 'تحميل',
            icon: Icons.download_rounded,
            onPressed: () async {
              if (!await _wifiOk() || !mounted) return;
              final count = await ref.read(downloadsProvider.notifier).enqueue(
                    title: info.title,
                    url: info.url,
                    thumbnail: info.thumbnail,
                    option: sel,
                  );
              _done(count == 0 ? 'الرابط موجود بالفعل' : 'تمت الإضافة لقائمة التحميل');
            },
          ),
          if (_hasList(widget.url)) ...[
            const SizedBox(height: Sp.sm),
            VkButton(
              label: 'تحميل قائمة التشغيل كاملة',
              icon: Icons.queue_music_rounded,
              mode: VkButtonMode.secondary,
              onPressed: () => setState(() {
                _playlistMode = true;
                _playlist = Engine.playlist(widget.url);
              }),
            ),
          ],
        ]);
      },
    );
  }

  Widget _playlistView() {
    final vk = context.vk;
    return FutureBuilder<PlaylistInfo>(
      future: _playlist,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return _loading();
        if (snap.hasError) return _error(snap.error!, () => setState(() => _playlist = Engine.playlist(widget.url)));
        final pl = snap.data!;
        if (pl.entries.isEmpty) return _error('القائمة فاضية', null);
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.lg)),
              child: Icon(Icons.queue_music_rounded, color: vk.primary),
            ),
            const SizedBox(width: Sp.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(pl.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall),
                Text('${pl.entries.length} عنصر', style: context.tt.bodySmall),
              ]),
            ),
          ]),
          const SizedBox(height: Sp.lg),
          Text('اختر الجودة لكل العناصر', style: context.tt.labelMedium?.copyWith(color: vk.textSecondary)),
          const SizedBox(height: Sp.sm),
          Wrap(spacing: Sp.sm, runSpacing: Sp.sm, children: [
            for (var i = 0; i < _playlistOptions.length; i++)
              VkChip(
                label: _playlistOptions[i].label,
                icon: _playlistOptions[i].audio ? Icons.music_note_rounded : Icons.videocam_rounded,
                selected: i == _plQuality,
                onTap: () => setState(() => _plQuality = i),
              ),
          ]),
          const SizedBox(height: Sp.xl),
          for (var i=0;i<pl.entries.length;i++)
            CheckboxListTile(title: Text(pl.entries[i].title),value: !_excluded.contains(i),
              onChanged: (selected)=>setState(() { if(selected == true) { _excluded.remove(i); } else { _excluded.add(i); } })),
          VkButton(
            label: 'تحميل المحدد (${pl.entries.length-_excluded.length})',
            icon: Icons.download_rounded,
            onPressed: () async {
              if (!await _wifiOk() || !mounted) return;
              final n = ref.read(downloadsProvider.notifier);
              final count = await n.enqueueMany([for(var i=0;i<pl.entries.length;i++) if(!_excluded.contains(i)) pl.entries[i]],_playlistOptions[_plQuality]);
              _done('تمت إضافة $count عنصر جديد');

            },
          ),
        ]);
      },
    );
  }

  Widget _loading() => const Column(children: [
        Row(children: [
          VkSkeleton(width: 128, height: 72, radius: Rd.lg),
          SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              VkSkeleton(height: 14),
              SizedBox(height: 8),
              VkSkeleton(width: 120, height: 14),
            ]),
          ),
        ]),
        SizedBox(height: Sp.xl),
        Row(children: [
          VkSkeleton(width: 70, height: 36, radius: Rd.pill),
          SizedBox(width: 8),
          VkSkeleton(width: 70, height: 36, radius: Rd.pill),
          SizedBox(width: 8),
          VkSkeleton(width: 90, height: 36, radius: Rd.pill),
        ]),
        SizedBox(height: Sp.xl),
        VkSkeleton(height: 48, radius: Rd.lg),
      ]);

  Widget _error(Object e, VoidCallback? retry) {
    final vk = context.vk;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.error_outline_rounded, size: 40, color: vk.danger),
      const SizedBox(height: Sp.sm),
      Text(friendlyError(e), textAlign: TextAlign.center, style: context.tt.titleSmall),
      const SizedBox(height: Sp.sm),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(Sp.md),
        decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
        child: SelectableText(
          rawError(e),
          maxLines: 6,
          textDirection: TextDirection.ltr,
          style: context.tt.bodySmall?.copyWith(fontSize: 11),
        ),
      ),
      if (retry != null) ...[
        const SizedBox(height: Sp.lg),
        VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, onPressed: retry),
      ],
    ]);
  }
}
