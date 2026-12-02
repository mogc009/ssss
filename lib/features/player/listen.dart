import '../../core/safety/adult_guard.dart';
import '../../core/icons/vk_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/engine/engine.dart';
import '../../core/engine/links.dart';
import '../../core/player/listen_history.dart';
import '../../core/player/play.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/effects.dart';
import '../../core/widgets/preparation_progress.dart';

const _engine = MethodChannel('vidora/engine');

/// Looks up the audio stream of [url], starts it in the music player service and remembers it in the listening
/// history. [stillWanted] is asked after the (slow) lookup: when it says no, nothing is started.
/// Returns the stream info with the cleaned address under `page` (the id the player reports), or null when cancelled.
Future<Map<String, dynamic>?> startListening(String url, {bool saver = false, int startMs = 0, bool Function()? stillWanted}) async {
  final clean = cleanMediaUrl(url);
  if (isYoutubeBrowsePage(clean)) {
    throw Exception('ده مش فيديو واحد (صفحة نتائج أو قناة). افتح الفيديو نفسه الأول وبعدين اختار الاستماع');
  }
  final info = await Engine.streamInfo(clean, saver: saver).timeout(const Duration(seconds: 90),
      onTimeout: () => throw Exception('التجهيز أخذ وقت طويل. اتأكد من النت وجرب تاني'));
  if (stillWanted != null && !stillWanted()) return null;
  await _engine.invokeMethod('player', {'op': 'playStream', ...info, 'page': clean, 'saver': saver, if (startMs > 0) 'start': startMs});
  ListenHistory.record(
    url: clean,
    title: info['title']?.toString() ?? '',
    channel: info['artist']?.toString() ?? '',
    thumb: info['thumbnail']?.toString() ?? '',
  );
  return {...info, 'page': clean};
}

/// "Listen without downloading": streams only the audio track, so it uses a fraction of the data
/// of watching, and keeps playing in the background and on the lock screen.
Future<void> showListenSheet(BuildContext context, String url, {String? title}) {
  if (AdultGuard.isAdultUrl(url) || AdultGuard.isAdultText(title)) {
    AdultGuard.warn();
    return Future<void>.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ListenSheet(url: url, title: title),
  );
}

class _ListenSheet extends StatefulWidget {
  final String url;
  final String? title;
  const _ListenSheet({required this.url, this.title});
  @override
  State<_ListenSheet> createState() => _ListenSheetState();
}

class _ListenSheetState extends State<_ListenSheet> {
  bool _busy = false;
  Object? _error;

  Future<void> _start(bool saver) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final started = await startListening(widget.url, saver: saver, stillWanted: () => mounted);
      // The sheet may have been closed while analysing: then nothing was started.
      if (started == null || !mounted) return;
      final info = started;
      final url = started['page'] as String;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      if (info['videoFallback'] == true) {
        messenger.showSnackBar(const SnackBar(content: Text('الموقع ده مفيهوش مسار صوت منفصل، فاستهلاك البيانات هيكون أعلى')));
      }
      await showMusicPlayerWhenReady(url);
    } catch (e) {
      if (e is AdultBlockedException) {
        if (mounted) Navigator.of(context).maybePop();
        return;
      }
      if (mounted) {
        setState(() {
          _error = e;
          _busy = false;
        });
      }
    }
  }

  Widget _choice(VIcon icon, String title, String subtitle, bool saver) {
    final vk = context.vk;
    return Pressable(
      onTap: () => _start(saver),
      child: Container(
        margin: const EdgeInsets.only(bottom: Sp.sm),
        padding: const EdgeInsets.all(Sp.lg),
        decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.dialog)),
        child: Row(children: [
          Ico(icon, color: vk.accent, size: 22),
          const SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.tt.titleSmall),
              Text(subtitle, style: context.tt.bodySmall),
            ]),
          ),
          Ico(VI.play_circle_fill_rounded, color: vk.accent, size: 24),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Container(
      decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
      padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.md + MediaQuery.of(context).viewPadding.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: Sp.md),
          Text('استماع صوت فقط', style: context.tt.titleMedium),
          const SizedBox(height: Sp.xs),
          Text(widget.title ?? 'من غير تحميل · يشتغل في الخلفية ومع قفل الشاشة',
              maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: context.tt.bodySmall),
          const SizedBox(height: Sp.lg),
          if (_busy) ...[
            EqualizerBars(playing: true, color: vk.accent, bars: 7, height: 34),
            const SizedBox(height: Sp.md),
            const PreparationProgress('تجهيز الصوت', opening: true, seconds: 24),
            const SizedBox(height: Sp.xl),
          ] else ...[
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: Sp.md),
                child: Text(
                  failKind(rawError(_error!)) == FailKind.other ? rawError(_error!).split('<-').first : friendlyError(_error!),
                  maxLines: 4,
                  textAlign: TextAlign.center,
                  style: context.tt.bodyMedium?.copyWith(color: vk.danger),
                ),
              ),
            _choice(VI.data_saver_on_rounded, 'توفير البيانات', 'حوالي 20 إلى 30 ميجا في الساعة', true),
            _choice(VI.high_quality_rounded, 'جودة صوت عالية', 'حوالي 60 إلى 75 ميجا في الساعة', false),
          ],
        ]),
      ),
    );
  }
}
