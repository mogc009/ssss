import 'package:flutter/material.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../formats/format_sheet.dart';
import '../player/listen.dart';
import 'result_preview.dart';

/// One row of the search results: a video (with inline preview), a short or a whole playlist.
class SearchResultTile extends StatefulWidget {
  final SearchItem item;

  /// Opens the Shorts viewer on this item (the screen decides which other shorts come along).
  final VoidCallback? onOpenShort;
  const SearchResultTile({super.key, required this.item, this.onOpenShort});

  @override
  State<SearchResultTile> createState() => _SearchResultTileState();
}

class _SearchResultTileState extends State<SearchResultTile> {
  final _previewKey = GlobalKey();
  bool _active = false;

  SearchItem get _it => widget.item;

  void _tap() {
    if (_it.isPlaylist) {
      showPlaylistChoice(context, _it);
    } else if (_it.isShort && widget.onOpenShort != null) {
      widget.onOpenShort!();
    } else {
      showFormatSheet(context, _it.url, seed: _it);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final it = _it;
    if (it.isPlaylist) return _playlistRow(context, vk);
    final d = fmtDuration(it.duration);
    final preview = ResultPreview(
      key: _previewKey,
      url: it.url,
      thumbnail: it.thumbnail,
      badge: it.isShort ? 'Short' : (d.isEmpty ? null : d),
      onActive: (v) {
        if (mounted && v != _active) setState(() => _active = v);
      },
    );
    final text = Expanded(
      child: InkWell(
        onTap: _tap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(it.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyLarge),
          if (it.uploader != null) ...[
            const SizedBox(height: 4),
            Text(it.uploader!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
          ],
        ]),
      ),
    );
    final actions = [
      IconButton(
        tooltip: 'استماع صوت فقط',
        icon: Ico(VI.headphones_rounded, color: vk.textSecondary),
        onPressed: () => showListenSheet(context, it.url, title: it.title),
      ),
      IconButton(
        tooltip: 'تحميل',
        icon: Ico(VI.download_rounded, color: vk.accent),
        onPressed: () => showFormatSheet(context, it.url, seed: it),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: Sp.sm),
      child: _active
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              preview,
              const SizedBox(height: Sp.sm),
              Row(children: [text, ...actions]),
            ])
          : Row(children: [
              preview,
              const SizedBox(width: Sp.md),
              text,
              ...actions,
            ]),
    );
  }

  Widget _playlistRow(BuildContext context, VkTokens vk) {
    final it = _it;
    final n = it.count == null ? '' : ' · ${it.count}';
    return InkWell(
      onTap: _tap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: Sp.sm),
        child: Row(children: [
          SizedBox(
            width: 116,
            height: 66,
            child: Stack(children: [
              MediaThumb(url: it.thumbnail, width: 116, height: 66),
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: 38,
                child: ClipRRect(
                  borderRadius: const BorderRadius.horizontal(right: Radius.circular(Rd.lg)),
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.62),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Ico(VI.playlist_play_rounded, size: 20, color: Colors.white),
                      if (it.count != null) ...[
                        const SizedBox(height: 2),
                        Text(it.count!.replaceAll(RegExp(r'[^\d٠-٩]'), ''), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                      ],
                    ]),
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.sm)),
                child: Text('قائمة تشغيل$n', style: context.tt.labelSmall?.copyWith(color: vk.accent, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 4),
              Text(it.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyLarge),
              if (it.uploader != null && it.uploader!.isNotEmpty) Text(it.uploader!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
            ]),
          ),
          Ico(VI.chevron_left_rounded, color: vk.textSecondary),
        ]),
      ),
    );
  }
}

/// "قائمة تشغيل كاملة / فيديو واحد": the choice shown when a playlist is picked in search or on a channel.
Future<void> showPlaylistChoice(BuildContext context, SearchItem pl) {
  // no first video known: nothing to choose, go straight to the contents
  if (pl.firstUrl == null) return showFormatSheet(context, pl.url, seed: pl);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final vk = ctx.vk;
      Widget option(VIcon icon, String title, String sub, VoidCallback onTap) => Material(
            color: vk.surfaceAlt,
            borderRadius: BorderRadius.circular(Rd.xl),
            child: InkWell(
              borderRadius: BorderRadius.circular(Rd.xl),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(Sp.md),
                child: Row(children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.lg)),
                    child: Ico(icon, size: 22, color: vk.accent),
                  ),
                  const SizedBox(width: Sp.md),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: ctx.tt.titleSmall),
                      const SizedBox(height: 2),
                      Text(sub, style: ctx.tt.bodySmall?.copyWith(color: vk.textSecondary)),
                    ]),
                  ),
                ]),
              ),
            ),
          );
      return Container(
        decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
        padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(ctx).viewPadding.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: Sp.lg),
          Text(pl.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ctx.tt.titleMedium),
          const SizedBox(height: Sp.md),
          option(VI.playlist_play_rounded, 'قائمة التشغيل كاملة', 'شوف المحتويات واختار اللي عايزه وحمّل الكل مرة واحدة', () {
            Navigator.pop(ctx);
            showFormatSheet(context, pl.url, seed: pl);
          }),
          if (pl.firstUrl != null) ...[
            const SizedBox(height: Sp.sm),
            option(VI.videocam_rounded, 'فيديو واحد', 'أول فيديو في القائمة فقط', () {
              Navigator.pop(ctx);
              showFormatSheet(context, pl.firstUrl!);
            }),
          ],
        ]),
      );
    },
  );
}
