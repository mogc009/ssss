import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/player/listen_history.dart';
import '../../core/player/play.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../formats/format_sheet.dart';
import 'listen.dart';

const _engine = MethodChannel('vidora/engine');

/// "سجل الاستماع": everything listened to as audio, newest first.
/// Each entry plays again as audio (the stream is looked up again, so an expired link never matters),
/// plays as video, downloads as a file, opens on YouTube, or is removed.
class ListenHistoryList extends StatefulWidget {
  final String query;
  const ListenHistoryList({super.key, this.query = ''});
  @override
  State<ListenHistoryList> createState() => _ListenHistoryListState();
}

class _ListenHistoryListState extends State<ListenHistoryList> {
  String? _busyId;

  @override
  void initState() {
    super.initState();
    ListenHistory.init();
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));
  }

  Future<void> _audio(ListenEntry e) async {
    if (_busyId != null) return;
    setState(() => _busyId = e.id);
    try {
      final r = await startListening(e.url);
      if (r != null) await showMusicPlayerWhenReady(r['page'] as String);
    } catch (err) {
      _say(err.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _video(ListenEntry e) async {
    try {
      await playVideoQueue([QueueVideo(uri: e.url, title: e.title, thumb: e.thumb, channel: e.channel, lazy: true)]);
    } catch (_) {
      _say('مقدرتش أشغل الفيديو');
    }
  }

  Future<void> _open(ListenEntry e) async {
    final u = e.url.startsWith('http://') ? e.url.replaceFirst('http://', 'https://') : e.url;
    if (!u.startsWith('https://')) {
      _say('اللينك ده مينفعش يتفتح برا التطبيق');
      return;
    }
    try {
      await _engine.invokeMethod('web', u);
    } catch (_) {
      _say('مقدرتش أفتح اللينك');
    }
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مسح سجل الاستماع؟'),
        content: const Text('هيتمسح السجل بس، ومفيش ملفات هتتحذف.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('مسح')),
        ],
      ),
    );
    if (ok == true) await ListenHistory.clear();
  }

  Widget _menu(ListenEntry e) {
    return PopupMenuButton<String>(
      padding: EdgeInsets.zero,
      icon: Ico(VI.more_vert_rounded, size: 20, color: context.vk.textTertiary),
      onSelected: (a) {
        switch (a) {
          case 'audio':
            _audio(e);
            break;
          case 'video':
            _video(e);
            break;
          case 'download':
            showFormatSheet(context, e.url);
            break;
          case 'open':
            _open(e);
            break;
          case 'remove':
            ListenHistory.remove(e.id);
            break;
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'audio', child: Text('تشغيل كصوت')),
        PopupMenuItem(value: 'video', child: Text('تشغيل كفيديو')),
        PopupMenuItem(value: 'download', child: Text('تحميل على الموبايل')),
        PopupMenuItem(value: 'open', child: Text('فتح على يوتيوب')),
        PopupMenuItem(value: 'remove', child: Text('إزالة من السجل')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return ValueListenableBuilder<List<ListenEntry>>(
      valueListenable: ListenHistory.items,
      builder: (context, all, _) {
        final q = widget.query.trim().toLowerCase();
        final list = q.isEmpty ? all : all.where((e) => e.title.toLowerCase().contains(q) || e.channel.toLowerCase().contains(q)).toList();
        if (list.isEmpty) {
          return EmptyState(
            icon: VI.headphones_rounded,
            title: q.isNotEmpty ? 'مفيش نتائج' : 'سجل الاستماع فاضي',
            subtitle: q.isNotEmpty ? 'جرب كلمات تانية.' : 'أي فيديو تسمعه كصوت هيتحفظ هنا وتقدر ترجع له في أي وقت.',
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: Sp.xl),
          itemCount: list.length + 1,
          itemBuilder: (_, i) {
            if (i == 0) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.xs, Sp.sm, 0),
                child: Row(children: [
                  Expanded(child: Text('${list.length} في السجل', style: context.tt.bodySmall)),
                  TextButton(onPressed: _clear, child: const Text('مسح السجل')),
                ]),
              );
            }
            final e = list[i - 1];
            final busy = _busyId == e.id;
            return InkWell(
              key: ValueKey(e.id),
              onTap: () => _audio(e),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: Sp.sm),
                child: Row(children: [
                  Stack(alignment: Alignment.center, children: [
                    MediaThumb(url: e.thumb.isEmpty ? null : e.thumb, width: 96, height: 54, audio: true),
                    if (busy) const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  ]),
                  const SizedBox(width: Sp.md),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(e.title.isEmpty ? e.url : e.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyLarge),
                      const SizedBox(height: 2),
                      Row(children: [
                        Ico(VI.headphones_rounded, size: 12, color: vk.textTertiary),
                        const SizedBox(width: 4),
                        Expanded(child: Text(e.channel.isEmpty ? 'استماع' : e.channel, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall)),
                      ]),
                    ]),
                  ),
                  _menu(e),
                ]),
              ),
            );
          },
        );
      },
    );
  }
}
