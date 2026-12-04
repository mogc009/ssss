import '../../core/engine/engine.dart';
import '../subscriptions/auto_download.dart';

/// One recommendation for the selected media type, honoring the user's default
/// when possible. A missing preferred height never silently jumps to the largest.
int recommendedFormatIndex(
  List<DownloadOption> options, {
  required bool audio,
  required String preference,
}) {
  final candidates = [
    for (var i = 0; i < options.length; i++)
      if (options[i].audio == audio) i,
  ];
  if (candidates.isEmpty) return -1;
  if (audio) {
    final preferred = preference == 'audio'
        ? candidates.indexWhere(
            (i) => options[i].afmt == 'mp3' && options[i].abr == 128,
          )
        : candidates.indexWhere((i) => options[i].afmt == 'm4a');
    return preferred < 0 ? candidates.first : candidates[preferred];
  }
  final target = preference == 'best'
      ? 100000
      : int.tryParse(preference) ?? 720;
  final known = candidates.where((i) => (options[i].height ?? 0) > 0).toList()
    ..sort((a, b) => options[a].height!.compareTo(options[b].height!));
  for (final i in known.reversed) {
    if (options[i].height! <= target) return i;
  }
  return known.isEmpty ? candidates.first : known.first;
}

/// Reported source sizes, mux estimates and bitrate estimates are deliberately
/// distinct. A duration-only fallback is never presented as an exact file size.
String formatDownloadSize(DownloadOption option, int? duration) {
  final known = option.bytes;
  if (known != null && known > 0)
    return option.bytesExact ? fmtBytes(known) : '≈ ${fmtBytes(known)}';
  if (duration == null || duration <= 0) return 'الحجم غير معروف';
  return '≈ ${fmtBytes(estimateBytes(duration, option))}';
}
