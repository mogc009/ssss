import 'package:flutter/material.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../formats/format_sheet.dart';
import 'yt_api.dart';

/// Opens a playlist: its contents with select all / none / single items and one quality for the whole batch.
/// (The contents list and the batch queue are the format sheet's playlist mode.)
void openPlaylist(BuildContext context, YtPlaylist l) => showFormatSheet(context, l.url, seed: l.toSearchItem());

/// A playlist card: thumbnail with the number of videos, then the title and the owner.
class YtPlaylistCard extends StatelessWidget {
  final YtPlaylist playlist;
  final VoidCallback onTap;
  const YtPlaylistCard({super.key, required this.playlist, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final l = playlist;
    final digits = l.count.replaceAll(RegExp(r'[^\d٠-٩]'), '');
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 168,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Rd.lg),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(fit: StackFit.expand, children: [
                if (l.thumbnail.isEmpty)
                  Container(color: vk.surfaceAlt)
                else
                  Image.network(l.thumbnail, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: vk.surfaceAlt)),
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: 44,
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.62),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Ico(VI.playlist_play_rounded, size: 22, color: Colors.white),
                      if (digits.isNotEmpty) Text(digits, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          Text(l.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(fontWeight: FontWeight.w600, height: 1.3)),
          if (l.channel.isNotEmpty) Text(l.channel, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(color: vk.textSecondary)),
        ]),
      ),
    );
  }
}
