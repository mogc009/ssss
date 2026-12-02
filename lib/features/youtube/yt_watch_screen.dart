import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/safety/adult_guard.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../downloads/downloads_provider.dart';
import '../downloads/schedule_sheet.dart';
import '../player/listen.dart';
import 'yt_api.dart';

/// Native video page: the video's details, a video / audio switch and EVERY quality to choose from.
class YtWatchScreen extends ConsumerStatefulWidget {
  final YtVideo video;
  const YtWatchScreen({super.key, required this.video});
  @override
  ConsumerState<YtWatchScreen> createState() => _YtWatchScreenState();
}

class _YtWatchScreenState extends ConsumerState<YtWatchScreen> {
  MediaInfo? _info;
  Object? _err;
  bool _audio = false;
  int _sel = -1;
  bool _busy = false;
  DateTime? _at;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    setState(() => _err = null);
    Engine.info(widget.video.url).timeout(const Duration(seconds: 75), onTimeout: () => throw Exception('الاتصال بطيء: التحليل أخذ وقت أطول من المعتاد')).then((i) {
      if (!mounted) return;
      setState(() {
        _info = i;
        _sel = _pickDefault(i);
      });
    }, onError: (Object e) {
      if (e is AdultBlockedException) {
        if (mounted) Navigator.of(context).maybePop();
        return;
      }
      if (mounted) setState(() => _err = e);
    });
  }

  List<DownloadOption> get _options => _info == null ? const [] : [for (final o in _info!.options) if (o.audio == _audio) o];

  int _pickDefault(MediaInfo i) {
    final list = [for (final o in i.options) if (o.audio == _audio) o];
    if (list.isEmpty) return -1;
    if (_audio) return 0;
    final k = list.indexWhere((o) => o.height == 1080);
    return k >= 0 ? k : list.length ~/ 2;
  }

  Future<void> _download() async {
    final opts = _options;
    if (_busy || _sel < 0 || _sel >= opts.length) return;
    setState(() => _busy = true);
    try {
      final v = widget.video;
      final id = await ref.read(downloadsProvider.notifier).enqueueOne(
            title: _info?.title ?? v.title,
            url: v.url,
            thumbnail: _info?.thumbnail ?? v.thumbnail,
            option: opts[_sel],
          );
      if (!mounted) return;
      String msg;
      if (id == null) {
        msg = 'الفيديو ده موجود بالفعل في التحميلات';
      } else if (_at != null) {
        await Engine.scheduleAdd([id], _at!);
        msg = 'اتجدول التحميل · ${fmtWhen(_at!)}';
      } else {
        msg = 'بدأ التحميل · ${opts[_sel].label}';
      }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      if (id != null) Navigator.pop(context);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final v = widget.video;
    final opts = _options;
    final d = fmtDuration(v.duration > 0 ? v.duration : _info?.duration);
    final chosen = (_sel >= 0 && _sel < opts.length) ? opts[_sel] : null;
    return Scaffold(
      backgroundColor: vk.bg,
      body: Column(children: [
        Expanded(
          child: ListView(padding: EdgeInsets.zero, children: [
            Stack(children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Image.network(v.thumbnail, fit: BoxFit.cover, width: double.infinity, errorBuilder: (_, __, ___) => Container(color: vk.surfaceAlt)),
              ),
              if (d.isNotEmpty)
                Positioned(
                  left: 12,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.72), borderRadius: BorderRadius.circular(6)),
                    child: Text(d, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                  ),
                ),
              Positioned(
                top: MediaQuery.of(context).padding.top + 6,
                right: 8,
                child: IconButton.filled(
                  style: IconButton.styleFrom(backgroundColor: Colors.black.withValues(alpha: 0.45)),
                  icon: const Ico(VI.arrow_forward_rounded, size: 20, color: Colors.white),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.lg, Sp.lg, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_info?.title ?? v.title, style: context.tt.titleMedium?.copyWith(height: 1.5)),
                const SizedBox(height: 4),
                Text([_info?.uploader ?? v.channel, v.meta].where((e) => e.isNotEmpty).join(' · '), style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.lg, Sp.lg, 0),
              child: Row(children: [
                Expanded(child: _mode('فيديو', VI.movie_outlined, !_audio, () => _setMode(false))),
                const SizedBox(width: Sp.sm),
                Expanded(child: _mode('صوت فقط', VI.headphones_rounded, _audio, () => _setMode(true))),
                const SizedBox(width: Sp.sm),
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton.filledTonal(
                    tooltip: 'استماع بدون تحميل',
                    style: IconButton.styleFrom(backgroundColor: vk.surfaceAlt, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    icon: Ico(VI.play_arrow_rounded, size: 20, color: vk.text),
                    onPressed: () => showListenSheet(context, v.url, title: v.title),
                  ),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.xl),
              child: _qualities(vk, opts),
            ),
          ]),
        ),
        _footer(vk, chosen),
      ]),
    );
  }

  void _setMode(bool audio) {
    if (_audio == audio) return;
    setState(() {
      _audio = audio;
      _sel = _info == null ? -1 : _pickDefault(_info!);
    });
  }

  Widget _mode(String label, VIcon icon, bool on, VoidCallback tap) {
    final vk = context.vk;
    return GestureDetector(
      onTap: tap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 44,
        decoration: BoxDecoration(color: on ? vk.primary : vk.surfaceAlt, borderRadius: BorderRadius.circular(12)),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Ico(icon, size: 17, color: on ? vk.onPrimary : vk.text),
          const SizedBox(width: 7),
          Text(label, style: context.tt.labelLarge?.copyWith(color: on ? vk.onPrimary : vk.text, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }

  Widget _qualities(VkTokens vk, List<DownloadOption> opts) {
    if (_err != null) {
      return Column(children: [
        Text(friendlyError(_err!), style: context.tt.bodyMedium),
        const SizedBox(height: Sp.sm),
        VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: _load),
      ]);
    }
    if (_info == null) {
      return Column(children: [for (var i = 0; i < 4; i++) const Padding(padding: EdgeInsets.only(bottom: 8), child: VkSkeleton(height: 48, radius: 14))]);
    }
    if (opts.isEmpty) return Text('مفيش خيارات متاحة هنا.', style: context.tt.bodySmall);
    return Column(children: [
      for (var i = 0; i < opts.length; i++)
        GestureDetector(
          onTap: () => setState(() => _sel = i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: i == _sel ? vk.primaryTint : vk.surfaceAlt,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: i == _sel ? vk.primary : Colors.transparent, width: 1.5),
            ),
            child: Row(children: [
              Expanded(child: Text(opts[i].label, style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
              Text(fmtBytes(opts[i].bytes), style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
              const SizedBox(width: 8),
              if (i == _sel) Ico(VI.check_rounded, size: 18, color: vk.accent),
            ]),
          ),
        ),
    ]);
  }

  Widget _footer(VkTokens vk, DownloadOption? chosen) {
    final size = chosen == null ? '' : fmtBytes(chosen.bytes);
    final base = chosen == null ? 'تحميل' : 'تحميل ${chosen.label}${size.isEmpty ? '' : ' · $size'}';
    return Container(
      padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.md + MediaQuery.of(context).viewPadding.bottom),
      decoration: BoxDecoration(color: vk.surface, border: Border(top: BorderSide(color: vk.separator, width: 0.5))),
      child: Row(children: [
        IconButton.filledTonal(
          tooltip: _at == null ? 'تحميل في وقت محدد' : 'إلغاء الجدولة',
          icon: Ico(_at == null ? VI.schedule_rounded : VI.close_rounded, size: 19, color: _at == null ? null : vk.accent),
          onPressed: () async {
            if (_at != null) {
              setState(() => _at = null);
              return;
            }
            final t = await pickScheduleTime(context);
            if (t != null && mounted) setState(() => _at = t);
          },
        ),
        const SizedBox(width: Sp.md),
        Expanded(
          child: VkButton(
            label: _busy ? 'جارٍ الإضافة…' : (_at == null ? base : 'جدولة · ${fmtClock(_at!)}'),
            icon: _at == null ? VI.download_rounded : VI.schedule_rounded,
            onPressed: (chosen == null || _busy) ? null : _download,
          ),
        ),
      ]),
    );
  }
}
