import '../../core/icons/vk_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/player/play.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/effects.dart';
import '../collections/collections_screen.dart';
import '../formats/format_sheet.dart';
import '../vault/vault_provider.dart';
import '../vault/vault_screen.dart';
import 'downloads_provider.dart';
import 'file_type.dart';
import 'schedule_sheet.dart';
import '../settings/power_settings.dart';
import '../media_tools/rename_dialog.dart';
import '../media_tools/ringtone_sheet.dart';
import '../media_tools/share_sheet.dart';
import '../media_tools/trim_sheet.dart';
import '../media_tools/convert_sheet.dart';


class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});
  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> with WidgetsBindingObserver {
  final selected=<String>{};
  int bytes=0;
  @override void initState(){super.initState(); WidgetsBinding.instance.addObserver(this);}
  @override void dispose(){WidgetsBinding.instance.removeObserver(this); super.dispose();}
  @override void didChangeAppLifecycleState(AppLifecycleState state){if(state==AppLifecycleState.resumed) inspect();}
  Future<void> inspect() async {
    final n=ref.read(downloadsProvider.notifier);
    await n.ready;
    final sizes=await n.inspect();
    if(mounted) setState(()=>bytes=sizes.values.where((size)=>size>0).fold<int>(0,(a,b)=>a+b));
  }
  Future<void> deleteSelected(List<DownloadItem> items) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text('حذف ${selected.length} ملف من الجهاز؟'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),
        TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('حذف'))]));
    if(yes!=true || !mounted) return;
    final n=ref.read(downloadsProvider.notifier);
    try {for(final d in items.where((x)=>selected.contains(x.id)).toList()) {await n.remove(d,deleteFile:true); selected.remove(d.id);}}
    catch(e){if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
    if(mounted) await inspect();
  }
  int _tab = 0;
  final _open = <String>{}; // expanded playlists

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(downloadsProvider);
    // Waiting items are listed in the order they will download.
    final active = all.where((d) => d.status != DlStatus.done).toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final finished = all.where((d) => d.status == DlStatus.done).toList();
    final vk = context.vk;

    return Column(children: [
      // no title header: the tabs sit directly under the status bar
      Container(
        color: vk.surface,
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + Sp.xs),
        child: VkTabs(
          labels: ['الجارية (${active.length})', 'المكتملة (${finished.length})'],
          index: _tab,
          onChanged: (i) {
            setState(() => _tab = i);
            if (i == 1) inspect();
          },
        ),
      ),
      if (_tab == 0) const PowerHoldChip(),
      if (_tab == 0 && active.isNotEmpty) _summary(active),
      if (_tab == 1 && (finished.isNotEmpty || selected.isNotEmpty))
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.sm, 0),
          child: Row(children: [
            Ico(VI.sd_storage_outlined, size: 16, color: vk.textTertiary),
            const SizedBox(width: Sp.xs),
            Text(bytes == 0 ? '0 B' : fmtBytes(bytes), style: context.tt.bodySmall),
            const Spacer(),
            TextButton(
              onPressed: () => setState(() {
                if (selected.length == finished.length) {
                  selected.clear();
                } else {
                  selected.addAll(finished.map((d) => d.id));
                }
              }),
              child: Text(selected.length == finished.length && finished.isNotEmpty ? 'إلغاء التحديد' : 'تحديد الكل'),
            ),
            if (selected.isNotEmpty)
              TextButton.icon(
                onPressed: () => deleteSelected(finished),
                icon: Ico(VI.delete_outline_rounded, size: 18, color: vk.danger),
                label: Text('حذف (${selected.length})', style: TextStyle(color: vk.danger)),
              ),
          ]),
        ),
      Expanded(
        child: (_tab == 0 ? active : finished).isEmpty
            ? EmptyState(
                icon: _tab == 0 ? VI.downloading_rounded : VI.folder_open_rounded,
                title: _tab == 0 ? 'مفيش تحميلات جارية' : 'مفيش ملفات مكتملة',
                subtitle: 'الصق رابط من الرئيسية أو ابحث عن أي فيديو.',
              )
            : (_tab == 0 ? _activeList(all, active) : _doneList(finished)),
      ),
    ]);
  }

  Widget _summary(List<DownloadItem> active) {
    final vk = context.vk;
    final n = ref.read(downloadsProvider.notifier);
    final running = active.where((d) => d.status == DlStatus.running).length;
    final waiting = active.where((d) => d.status == DlStatus.queued).length;
    final stopped = active.where((d) => d.status == DlStatus.paused || d.status == DlStatus.error).toList();
    return Container(
      margin: const EdgeInsets.fromLTRB(Sp.md, Sp.md, Sp.md, 0),
      padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.xs, Sp.xs, Sp.xs),
      decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.dialog)),
      child: Row(children: [
        EqualizerBars(playing: running > 0, color: vk.accent, bars: 4),
        const SizedBox(width: Sp.md),
        Expanded(child: Text('شغال $running · منتظر $waiting · متوقف ${stopped.length}', style: context.tt.labelLarge)),
        IconButton(tooltip: 'جدولة التحميل', icon: Ico(VI.schedule_rounded, color: vk.accent), onPressed: () => showScheduleManager(context)),
        if (running + waiting > 0)
          IconButton(tooltip: 'إيقاف الكل', icon: const Ico(VI.pause_circle_outline_rounded), onPressed: () => n.bulk(active, 'pause')),
        if (stopped.isNotEmpty)
          IconButton(tooltip: 'استئناف الكل', icon: Ico(VI.play_circle_fill_rounded, color: vk.accent), onPressed: () => n.bulk(stopped, 'resume')),
      ]),
    );
  }

  Widget _activeList(List<DownloadItem> all, List<DownloadItem> active) {
    // Rows are either a single download or a playlist header followed by its pending items.
    final groups = <String, List<DownloadItem>>{};
    final singles = <DownloadItem>[];
    for (final d in active) {
      if (d.group.isEmpty) {
        singles.add(d);
      } else {
        groups.putIfAbsent(d.group, () => []).add(d);
      }
    }
    final rows = <Object>[...singles];
    for (final entry in groups.entries) {
      rows.add(entry.key);
      final expanded = _open.contains(entry.key);
      // Collapsed: only what is moving (or needs attention) stays visible.
      rows.addAll(entry.value.where((d) => expanded || d.status == DlStatus.running || d.status == DlStatus.error));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(Sp.md, Sp.md, Sp.md, Sp.xl),
      itemCount: rows.length,
      itemBuilder: (_, i) {
        final row = rows[i];
        if (row is String) {
          return _GroupHeader(
            key: ValueKey('group-$row'),
            name: row,
            all: all.where((d) => d.group == row).toList(),
            pending: groups[row] ?? const [],
            expanded: _open.contains(row),
            onToggle: () => setState(() {
              if (!_open.remove(row)) _open.add(row);
            }),
          );
        }
        final d = row as DownloadItem;
        return _ActiveTile(key: ValueKey(d.id), item: d);
      },
    );
  }

  Widget _doneList(List<DownloadItem> finished) => ListView.builder(
        padding: const EdgeInsets.fromLTRB(0, Sp.xs, 0, Sp.xl),
        itemCount: finished.length,
        itemBuilder: (_, i) {
          final d = finished[i];
          return _DoneTile(
            key: ValueKey(d.id),
            item: d,
            selecting: selected.isNotEmpty,
            selected: selected.contains(d.id),
            onToggle: () => setState(() {
              if (!selected.remove(d.id)) selected.add(d.id);
            }),
          );
        },
      );
}

class _GroupHeader extends ConsumerWidget {
  final String name;
  final List<DownloadItem> all, pending;
  final bool expanded;
  final VoidCallback onToggle;
  const _GroupHeader({super.key, required this.name, required this.all, required this.pending, required this.expanded, required this.onToggle});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vk = context.vk;
    final n = ref.read(downloadsProvider.notifier);
    final done = all.length - pending.length;
    final fraction = all.isEmpty ? 0.0 : (done + pending.fold<double>(0, (s, d) => s + d.progress)) / all.length;
    final moving = pending.where((d) => d.status == DlStatus.running || d.status == DlStatus.queued).toList();
    final stopped = pending.where((d) => d.status == DlStatus.paused || d.status == DlStatus.error).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: Sp.sm, top: Sp.xs),
      child: Material(
        color: vk.surfaceElevated,
        borderRadius: BorderRadius.circular(Rd.dialog),
        child: InkWell(
          borderRadius: BorderRadius.circular(Rd.dialog),
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Sp.md, Sp.sm, Sp.xs, Sp.md),
            child: Column(children: [
              Row(children: [
                Ico(VI.playlist_play_rounded, color: vk.accent, size: 20),
                const SizedBox(width: Sp.sm),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelLarge),
                    Text('خلص $done من ${all.length}', style: context.tt.bodySmall),
                  ]),
                ),
                if (moving.isNotEmpty)
                  IconButton(tooltip: 'إيقاف القائمة', icon: const Ico(VI.pause_rounded), onPressed: () => n.bulk(moving, 'pause')),
                if (stopped.isNotEmpty)
                  IconButton(tooltip: 'استئناف القائمة', icon: Ico(VI.play_arrow_rounded, color: vk.accent), onPressed: () => n.bulk(stopped, 'resume')),
                IconButton(
                  tooltip: 'إلغاء الباقي',
                  icon: Ico(VI.delete_outline_rounded, color: vk.textSecondary),
                  onPressed: () async {
                    final yes = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text('إلغاء ${pending.length} عنصر متبقي؟'),
                        content: const Text('الملفات اللي خلصت هتفضل موجودة.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
                          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إلغاء الباقي')),
                        ],
                      ),
                    );
                    if (yes == true) await n.bulk(pending, 'remove');
                  },
                ),
                Ico(expanded ? VI.expand_less_rounded : VI.expand_more_rounded, color: vk.textSecondary),
              ]),
              const SizedBox(height: Sp.sm),
              _SmoothBar(value: fraction.clamp(0.0, 1.0).toDouble(), color: vk.success),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Progress that glides between the engine's updates.
class _SmoothBar extends StatelessWidget {
  final double? value;
  final Color color;
  const _SmoothBar({required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    final track = context.vk.surfaceAlt;
    Widget bar(double? v) => ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: v, minHeight: 7, backgroundColor: track, color: color),
        );
    final v = value;
    if (v == null) return bar(null);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: v),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOut,
      builder: (_, x, __) => bar(x),
    );
  }
}

String _stageLabel(String stage) {
  switch (stage) {
    case 'prepare':
      return 'بنجهز الرابط';
    case 'resume':
      return 'بنستكمل التحميل';
    case 'video':
      return 'تحميل الصورة';
    case 'audio':
      return 'تحميل الصوت';
    case 'merge':
      return 'دمج الصوت والصورة';
    case 'convert':
      return 'تحويل الصوت';
    case 'finish':
      return 'تجهيز الملف النهائي';
    case 'saving':
      return 'جارٍ حفظ الملف';
    default:
      return 'جارٍ التحميل';
  }
}

class _ActiveTile extends ConsumerWidget {
  final DownloadItem item;
  const _ActiveTile({super.key, required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vk = context.vk;
    final n = ref.read(downloadsProvider.notifier);
    final percent = '${(item.progress * 100).toStringAsFixed(0)}%';
    String sub;
    var details = '';
    Color subColor = vk.textSecondary;
    switch (item.status) {
      case DlStatus.queued:
        sub = switch (item.stage) {
          'waiting_network' => 'مستني رجوع الاتصال بالإنترنت',
          'waiting_wifi' => 'مستني الاتصال بالواي فاي',
          'waiting_app' => 'هيكمل لما تفتح التطبيق',
          'waiting_rule' => 'مستني حسب إعدادات جدولة التحميل',
          'retry' => 'هيحاول تاني تلقائيًا بعد لحظات',
          _ => 'في الانتظار · ${item.label}',
        };
        break;
      case DlStatus.running:
        sub = '${_stageLabel(item.stage)} · ${item.label}';
        details = [
          if (item.speed.isNotEmpty) item.speed.replaceAll('iB', 'B'),
          if (item.size.isNotEmpty) item.size.replaceAll('iB', 'B'),
          if (item.eta > 0 && item.speed.isNotEmpty) 'باقي ${fmtDuration(item.eta)}',
        ].join('  •  ');
        break;
      case DlStatus.paused:
        sub = 'متوقف مؤقتًا · تقدر تكمّل من مكانك';
        break;
      case DlStatus.error:
        sub = item.error == null ? 'فشل التحميل' : friendlyError(item.error!);
        subColor = vk.danger;
        break;
      case DlStatus.done:
        sub = '';
        break;
    }
    final running = item.status == DlStatus.running || item.status == DlStatus.queued;
    final showBar = item.status == DlStatus.running || item.status == DlStatus.paused ||
        (item.status == DlStatus.queued && item.progress > 0);

    return Padding(
      padding: const EdgeInsets.only(bottom: Sp.sm),
      child: Material(
        color: vk.surface,
        borderRadius: BorderRadius.circular(Rd.dialog),
        child: Padding(
          padding: const EdgeInsets.all(Sp.md),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              item.isFile ? FileBadge(name: item.title, width: 84, height: 50) : MediaThumb(url: item.thumbnail, width: 84, height: 50, audio: item.audio),
              const SizedBox(width: Sp.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(color: subColor)),
                ]),
              ),
              if (running)
                IconButton(tooltip: 'إيقاف مؤقت', icon: const Ico(VI.pause_rounded), onPressed: () => n.pause(item.id))
              else
                IconButton(tooltip: 'استئناف', icon: Ico(VI.play_arrow_rounded, color: vk.accent), onPressed: () => n.resume(item.id)),
              PopupMenuButton<String>(
                icon: Ico(VI.more_vert_rounded, color: vk.textSecondary),
                onSelected: (a) {
                  if (a == 'first') n.prioritize(item.id);
                  if (a == 'quality') showFormatSheet(context, item.url, replaceId: item.id);
                  if (a == 'schedule') scheduleDownloads(context, [item.id]);
                  if (a == 'remove') n.remove(item);
                },
                itemBuilder: (_) => [
                  if (item.status != DlStatus.running) const PopupMenuItem(value: 'first', child: Text('حمّل ده الأول')),
                  if (item.referer.isEmpty && item.item == 0 && !item.isFile) const PopupMenuItem(value: 'quality', child: Text('غيّر الجودة')),
                  const PopupMenuItem(value: 'schedule', child: Text('جدولة لوقت تاني')),
                  const PopupMenuItem(value: 'remove', child: Text('إلغاء التحميل')),
                ],
              ),
            ]),
            if (showBar) ...[
              const SizedBox(height: Sp.sm),
              _SmoothBar(
                value: item.progress <= 0 && item.status == DlStatus.running ? null : item.progress,
                color: item.status == DlStatus.paused ? vk.textSecondary : vk.primary,
              ),
              const SizedBox(height: 6),
              Row(children: [
                if (item.progress > 0)
                  Text(percent, style: context.tt.labelMedium?.copyWith(color: vk.accent, fontWeight: FontWeight.w700)),
                const SizedBox(width: Sp.sm),
                Expanded(
                  child: Text(details,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.left,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.labelSmall?.copyWith(color: vk.textSecondary)),
                ),
              ]),
            ],
            if (item.status == DlStatus.error) _FixActions(item: item),
          ]),
        ),
      ),
    );
  }
}

/// Contextual repair actions for a failed download, shown in place instead of a generic message.
class _FixActions extends ConsumerWidget {
  final DownloadItem item;
  const _FixActions({required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.read(downloadsProvider.notifier);
    final kind = item.isFile && failKind(item.error) != FailKind.space ? FailKind.network : failKind(item.error);
    final actions = <Widget>[];
    Widget btn(String label, VIcon icon, VoidCallback f) => Padding(
          padding: const EdgeInsetsDirectional.only(end: Sp.sm, top: Sp.sm),
          child: VkButton(label: label, icon: icon, mode: VkButtonMode.secondary, expand: false, onPressed: f),
        );
    switch (kind) {
      case FailKind.space:
        actions.add(btn('اختار مجلد تاني', VI.folder_open_rounded, () async {
          final ok = await Engine.pickFolder();
          if (ok) await n.resume(item.id);
        }));
        break;
      case FailKind.format:
        actions.add(btn('اعرض الجودات الحالية', VI.high_quality_rounded, () => showFormatSheet(context, item.url, replaceId: item.id)));
        break;
      case FailKind.network:
        actions.add(btn('كمّل من الجزء المحفوظ', VI.play_arrow_rounded, () => n.resume(item.id)));
        break;
      case FailKind.login:
        actions.add(btn('استيراد cookies.txt', VI.cookie_outlined, () async {
          final ok = await Engine.pickCookies();
          if (ok) await n.resume(item.id);
        }));
        break;
      case FailKind.other:
        actions.add(btn('إعادة المحاولة', VI.refresh_rounded, () => n.resume(item.id)));
        actions.add(btn('اعرض الجودات', VI.high_quality_rounded, () => showFormatSheet(context, item.url, replaceId: item.id)));
        break;
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Wrap(children: [
        ...actions,
        if (kind == FailKind.space)
          Padding(
            padding: const EdgeInsets.only(top: Sp.sm),
            child: Text('فضّي مساحة أو اختار مجلد على كارت الذاكرة', style: context.tt.bodySmall),
          ),
      ]),
    );
  }
}

class _DoneTile extends ConsumerWidget {
  final DownloadItem item;
  final bool selecting, selected;
  final VoidCallback onToggle;
  const _DoneTile({super.key, required this.item, required this.selecting, required this.selected, required this.onToggle});

  Future<void> _openFile(BuildContext context, DownloadItem item) async {
    if (item.path == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final ok = await Engine.openFile(item.path!);
      if (!ok) messenger.showSnackBar(const SnackBar(content: Text('اسمح بتثبيت التطبيقات من ibetoo في الصفحة اللي اتفتحت، وبعدين اضغط فتح تاني')));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('مفيش تطبيق على الجهاز يفتح الملف ده')));
    }
  }

  Future<void> _toVault(BuildContext context, WidgetRef ref) async {
    final v = ref.read(vaultProvider);
    if (!v.hasPin) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أنشئ رقمًا سريًا للخزنة أولًا')));
      Navigator.push(context, MaterialPageRoute(builder: (_) => const VaultScreen()));
      return;
    }
    try {
      final path = await Engine.vaultAdd(item.path!, item.title);
      if (path == null) return;
      await ref.read(vaultProvider.notifier).add(
            VaultItem(id: item.id, title: item.title, path: path, audio: item.audio, thumbnail: item.thumbnail),
          );
      ref.read(downloadsProvider.notifier).forget(item.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم النقل إلى الخزنة')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vk = context.vk;
    final n = ref.read(downloadsProvider.notifier);
    return InkWell(
      onTap: selecting ? onToggle : (item.path == null ? null : (item.isFile ? () => _openFile(context, item) : () => playMedia(uri: item.path!, audio: item.audio))),
      onLongPress: onToggle,
      child: Container(
        color: selected ? vk.primaryTint : Colors.transparent,
        padding: const EdgeInsetsDirectional.fromSTEB(Sp.lg, Sp.sm, Sp.xs, Sp.sm),
        child: Row(children: [
          Stack(children: [
            item.isFile ? FileBadge(name: item.title, width: 104, height: 60) : MediaThumb(url: item.thumbnail, width: 104, height: 60, audio: item.audio),
            if (selecting || selected)
              PositionedDirectional(
                top: 5,
                start: 5,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? vk.primary : Colors.black45,
                    border: Border.all(color: Colors.white, width: 1.6),
                  ),
                  child: selected ? Ico(VI.check_rounded, size: 14, color: vk.onPrimary) : null,
                ),
              ),
          ]),
          const SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.35)),
              const SizedBox(height: 5),
              Row(children: [
                if (!item.isFile) ...[
                  Ico(item.audio ? VI.music_note_rounded : VI.play_circle_outline_rounded, size: 15, color: vk.textTertiary),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    '${item.label}${item.bytes > 0 ? '  ·  ${fmtBytes(item.bytes)}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                    style: context.tt.labelSmall?.copyWith(color: vk.textSecondary),
                  ),
                ),
              ]),
            ]),
          ),
          SizedBox(
            width: 40,
            child: PopupMenuButton<String>(
              padding: EdgeInsets.zero,
              icon: Ico(VI.more_vert_rounded, color: vk.textSecondary, size: 20),
              onSelected: (a) {
                switch (a) {
                  case 'share':
                    if (item.path != null) showShareSheet(context, paths: [item.path!], title: item.title, audio: item.audio, thumbnail: item.thumbnail, bytes: item.bytes);
                    break;
                  case 'rename':
                    renameDownload(context, ref, item);
                    break;
                  case 'trim':
                    if (item.path != null) showTrimSheet(context, path: item.path!, isVideo: !item.audio, title: item.title);
                    break;
                  case 'ringtone':
                    if (item.path != null) showRingtoneSheet(context, path: item.path!, title: item.title);
                    break;
                  case 'convert':
                    if (item.path != null) showConvertSheet(context, path: item.path!, isVideo: !item.audio, title: item.title);
                    break;
                  case 'external':
                    n.openExternally(item);
                    break;
                  case 'open':
                    _openFile(context, item);
                    break;
                  case 'vault':
                    _toVault(context, ref);
                    break;
                  case 'collection':
                    showAddToCollection(context, ref, title: item.title, url: item.url, thumbnail: item.thumbnail);
                    break;
                  case 'remove':
                    n.remove(item);
                    break;
                  case 'delete':
                    n.remove(item, deleteFile: true);
                    break;
                }
              },
              itemBuilder: (_) => item.isFile
                  ? const [
                      PopupMenuItem(value: 'open', child: Text('فتح')),
                      PopupMenuItem(value: 'share', child: Text('مشاركة')),
                      PopupMenuItem(value: 'rename', child: Text('إعادة تسمية')),
                      PopupMenuItem(value: 'remove', child: Text('إزالة من القائمة')),
                      PopupMenuItem(value: 'delete', child: Text('حذف الملف')),
                    ]
                  : const [
                PopupMenuItem(value: 'share', child: Text('مشاركة')),
                PopupMenuItem(value: 'rename', child: Text('إعادة تسمية')),
                PopupMenuItem(value: 'trim', child: Text('قص')),
                PopupMenuItem(value: 'convert', child: Text('تحويل / ضغط')),
                PopupMenuItem(value: 'ringtone', child: Text('تعيين كنغمة رنين')),
                PopupMenuItem(value: 'external', child: Text('فتح في تطبيق آخر')),
                PopupMenuItem(value: 'vault', child: Text('نقل إلى الخزنة')),
                PopupMenuItem(value: 'collection', child: Text('إضافة إلى مجموعة')),
                PopupMenuItem(value: 'remove', child: Text('إزالة من القائمة')),
                PopupMenuItem(value: 'delete', child: Text('حذف الملف')),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
