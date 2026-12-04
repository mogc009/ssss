import '../../core/safety/adult_guard.dart';
import '../../core/icons/vk_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/engine/links.dart';
import '../../core/player/play.dart';
import '../../core/settings/settings_provider.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/effects.dart';
import '../browser/browser_screen.dart';
import '../player/listen.dart';
import '../collections/collections_provider.dart';
import '../collections/collections_screen.dart';
import '../downloads/downloads_provider.dart';
import '../downloads/schedule_sheet.dart';
import '../subscriptions/auto_download.dart';
import '../subscriptions/auto_download_sheet.dart';
import 'format_choice.dart';
import 'format_preview.dart';

/// Opens the download sheet. [seed] lets the sheet show the title/thumbnail instantly
/// (from a search result) while the formats are still being analysed. [replaceId] swaps an
/// existing queued/failed download for the new choice.
Future<void> showFormatSheet(BuildContext context, String url, {SearchItem? seed, String? replaceId}) {
  if (AdultGuard.isAdultUrl(url) || AdultGuard.isAdultResult(title: seed?.title, uploader: seed?.uploader)) {
    AdultGuard.warn();
    return Future<void>.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => FormatSheet(url: cleanMediaUrl(url), seed: seed, replaceId: replaceId),
  );
}

bool _isPlaylistUrl(String u) {
  final l = u.toLowerCase();
  return l.contains('/playlist?') ||
      RegExp(r'^https?://(?:www\.|m\.)?youtube\.com/(?:@|channel/|user/|c/)').hasMatch(l) ||
      l.contains('/sets/') ||
      l.contains('/album/');
}

bool _hasList(String u) => u.toLowerCase().contains('list=');

const _playlistOptions = kBatchOptions;

/// A batch is queued in pieces of this size so a huge channel never floods the queue at once.
const _batchMax = 200;

String _noteFor(DownloadOption o) {
  if (o.audio) {
    if (o.afmt == 'm4a') return 'الأفضل للتشغيل على الموبايل';
    if (o.abr >= 320) return 'أعلى جودة صوت · أبطأ وأكبر';
    return 'يدعم السماعات والسيارة والساعات الذكية';
  }
  final h = o.height ?? 0;
  if (h == 0) return 'أفضل جودة متاحة';
  if (h <= 144) return 'جودة ضعيفة جدًا · أصغر حجم';
  if (h <= 240) return 'جودة منخفضة للتشغيل السريع';
  if (h <= 480) return 'جودة عادية للتشغيل السريع';
  if (h <= 720) return 'عرض واضح وتشغيل سريع';
  return 'تفاصيل عالية للعرض بملء الشاشة';
}

String _hostOf(String url) {
  final h = Uri.tryParse(url)?.host ?? '';
  return h.isEmpty ? url : h.replaceFirst(RegExp(r'^(www|m)\.'), '');
}

class FormatSheet extends ConsumerStatefulWidget {
  final String url;
  final SearchItem? seed;
  final String? replaceId;
  const FormatSheet({super.key, required this.url, this.seed, this.replaceId});
  @override
  ConsumerState<FormatSheet> createState() => _FormatSheetState();
}

class _FormatSheetState extends ConsumerState<FormatSheet> {
  MediaInfo? _loaded;
  Object? _error;
  int _loadRevision = 0;
  Future<PlaylistInfo>? _playlist;
  bool _playlistMode = false;
  int _selected = -1;
  bool _showQualities = false;
  final _modeChoices = <bool, int>{};
  final _previewKey = GlobalKey<FormatPreviewState>();
  int? _cap; // size cap (bytes) chosen from a preset
  String? _preset;
  final _excluded = <int>{};
  int _plQuality = 2; // 720p
  final _name = TextEditingController();
  bool _advanced = false;
  bool? _subs;
  final _picked = <int>{};
  bool _busy = false;
  DateTime? _at; // when set, the download waits for this time

  @override
  void initState() {
    super.initState();
    if (_isPlaylistUrl(widget.url)) {
      _playlistMode = true;
      _playlist = Engine.playlist(widget.url);
    } else {
      _startLoad();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _startLoad({bool refresh = false}) {
    _error = null;
    final revision = ++_loadRevision;
    final settingsReady = ref.read(settingsProvider.notifier).ready.catchError((Object _) {});
    Engine.info(widget.url, refresh: refresh).timeout(const Duration(seconds: 75), onTimeout: () => throw Exception('الاتصال بطيء: التحليل أخذ وقت أطول من المعتاد')).then((i) {
      return settingsReady.then((_) {
        if (!mounted || revision != _loadRevision || _playlistMode) return;
        setState(() {
          _loaded = i;
          _initSelection(i);
        });
      });
    }, onError: (Object e) {
      if (!mounted || revision != _loadRevision || _playlistMode) return;
      if (e is AdultBlockedException) {
        if (ModalRoute.of(context)?.isCurrent == true) Navigator.of(context).maybePop();
        return;
      }
      setState(() {
        _error = e;
      });
    });
  }

  void _initSelection(MediaInfo info) {
    if (info.items.isNotEmpty && _picked.isEmpty) _picked.addAll(info.items.map((e) => e.index));
    if (info.items.length > 1) return;
    if (_selected >= 0) return;
    final preference = ref.read(settingsProvider).quality;
    _selected = recommendedFormatIndex(info.options, audio: preference == 'audio', preference: preference);
    if (_selected < 0) {
      _selected = recommendedFormatIndex(info.options, audio: preference != 'audio', preference: preference);
    }
  }

  void _chooseMode(MediaInfo info, bool audio) {
    final options = info.options;
    final previous = _modeChoices[audio];
    final next = previous ?? recommendedFormatIndex(options, audio: audio, preference: ref.read(settingsProvider).quality);
    if (next < 0 || _selected == next) return;
    setState(() {
      _selected = next;
      _preset = null;
      _cap = null;
    });
  }

  // ---------------------------------------------------------------- helpers

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _done(String msg) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<bool> _wifiOk() async {
    if (!ref.read(settingsProvider).wifiOnly) return true;
    var wifi = false;
    try {
      wifi = await Engine.isWifi();
    } catch (_) {}
    if (!wifi) _snack('خيار "واي فاي فقط" مفعّل. اتصل بشبكة واي فاي.');
    return wifi;
  }

  void _applyPreset(MediaInfo info, String id) {
    if (_busy) return;
    final o = info.options;
    int? cap;
    DownloadOption? pick;
    switch (id) {
      case 'cap25':
        cap = 25 * 1048576;
        pick = pickWithin(o, cap);
        break;
      case 'cap50':
        cap = 50 * 1048576;
        pick = pickWithin(o, cap);
        break;
      case 'mobile':
        pick = mobileBest(o);
        break;
      case 'best':
        pick = bestVideo(o);
        break;
    }
    pick ??= smallestVideo(o) ?? (o.isEmpty ? null : o.first);
    setState(() {
      _preset = id;
      _cap = cap;
      if (pick != null) {
        _selected = o.indexOf(pick);
        _modeChoices[pick.audio] = _selected;
      }
    });
  }

  Future<bool?> _confirmOver(DownloadOption option, int cap) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('الحجم أكبر من الحد'),
          content: Text('الخيار المتاح حجمه ${formatDownloadSize(option, null)}، أكبر من الحد اللي اخترته (${fmtBytes(cap)}). تحمّله برضه؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تحميل برضه')),
          ],
        ),
      );

  Future<void> _download() async {
    if (_busy) return;
    final info = _loaded;
    final s = ref.read(settingsProvider);
    final selected = _selected;
    final cap = _cap;
    final at = _at;
    final name = _name.text.trim();
    final subs = _subs;
    final picked = {..._picked};
    _previewKey.currentState?.stop();
    setState(() => _busy = true);
    try {
      if (!await _wifiOk() || !mounted) return;
      final n = ref.read(downloadsProvider.notifier);

      // Multi-file post: download the selected images/videos.
      if (info != null && info.items.length > 1) {
        var added = 0;
        final ids = <String>[];
        for (final it in info.items.where((x) => picked.contains(x.index))) {
          final id = await n.enqueueOne(
            title: '${info.title} (${it.index})',
            url: info.url,
            thumbnail: it.thumbnail,
            option: const DownloadOption('الأصلي', false, 'b'),
            item: it.index,
          );
          if (id != null) {
            added++;
            ids.add(id);
          }
        }
        if (at != null && ids.isNotEmpty) await Engine.scheduleAdd(ids, at);
        _done(added == 0 ? 'الملفات دي موجودة بالفعل في القائمة' : 'تمت إضافة $added ملف للتحميل');
        return;
      }

      final DownloadOption opt;
      if (info != null && info.items.length == 1) {
        opt = const DownloadOption('الأصلي', false, 'b');
      } else if (info == null || info.options.isEmpty) {
        // No quality list (some TikTok / short-video pages): download with the saved quality.
        opt = DownloadOption.forQuality(s.quality);
      } else {
        opt = info.options[selected.clamp(0, info.options.length - 1)];
        if (cap != null && opt.bytes != null && opt.bytes! > cap) {
          final ok = await _confirmOver(opt, cap);
          if (ok != true || !mounted) return;
        }
      }
      final seed = widget.seed;
      final id = await n.enqueueOne(
        title: info?.title ?? seed?.title ?? _hostOf(widget.url),
        url: widget.url,
        thumbnail: info?.thumbnail ?? seed?.thumbnail,
        option: opt,
        item: info != null && info.items.length == 1 ? info.items.single.index : 0,
        name: name,
        subs: subs,
      );
      if (id != null && widget.replaceId != null) await n.forget(widget.replaceId!);
      if (id != null && (info == null || info.options.isEmpty)) {
        // Download started before analysis finished: fix title/thumbnail once known.
        Engine.info(widget.url).then((i) => n.retitle(id, i.title, i.thumbnail), onError: (Object _) {});
      }
      if (at != null && id != null) {
        await Engine.scheduleAdd([id], at);
        _done('اتجدول التحميل · ${fmtWhen(at)}');
        return;
      }
      _done(id == null ? 'الرابط موجود بالفعل في القائمة' : 'بدأ التحميل · ${opt.label}');
    } catch (e) {
      _snack(friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _previewKey.currentState?.stop();
      },
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Container(
          decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.94),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.only(top: Sp.md, bottom: Sp.sm),
              child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.separator, borderRadius: BorderRadius.circular(2))),
            ),
            Flexible(child: _playlistMode ? _playlistView() : _singleView()),
          ]),
        ),
      ),
    );
  }

  Widget _singleView() {
    if (_error != null) {
      return Padding(
        padding: EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.lg, Sp.lg + MediaQuery.of(context).viewPadding.bottom),
        child: SingleChildScrollView(
          child: _errorBody(_error!, () => setState(() => _startLoad(refresh: true))),
        ),
      );
    }
    final info = _loaded;
    final seed = widget.seed;
    final title = info?.title ?? seed?.title ?? '';
    final thumb = info?.thumbnail ?? seed?.thumbnail;
    final uploader = info?.uploader ?? seed?.uploader;
    final dur = fmtDuration(info?.duration ?? seed?.duration);
    final multi = info != null && info.items.length > 1;

    final mediaPreview = info?.preview;
    final body = <Widget>[
      if (!multi && (info?.items.isEmpty ?? true)) ...[
        FormatPreview(
          key: _previewKey,
          thumbnail: thumb,
          duration: dur,
          loading: info == null,
          source: mediaPreview != null ? () async => mediaPreview : null,
        ),
        const SizedBox(height: Sp.md),
      ],
      if (title.isEmpty) ...[
        const VkSkeleton(height: 14),
        const SizedBox(height: Sp.xs),
        const VkSkeleton(width: 120, height: 14),
      ] else
        Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium),
      const SizedBox(height: Sp.xs),
      Text(uploader ?? _hostOf(widget.url), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
      const SizedBox(height: Sp.lg),
      if (_hasList(widget.url)) _playlistBanner(),
    ];

    if (info == null) {
      body.add(_optionsSkeleton());
    } else if (multi) {
      body.addAll(_postGrid(info));
    } else if (info.items.length == 1) {
      body.add(MediaThumb(url: thumb, width: double.infinity, height: 154));
      body.add(_advancedOptions());
    } else {
      body.addAll(_optionsView(info));
    }

    body.add(_secondaryActions(info, title: title, thumb: thumb));
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: body),
        ),
      ),
      _footer(info),
    ]);
  }

  void _openPlaylist() {
    _previewKey.currentState?.stop();
    setState(() {
      _playlistMode = true;
      _playlist = Engine.playlist(widget.url);
    });
  }

  Widget _playlistBanner() {
    final vk = context.vk;
    return Padding(
      padding: const EdgeInsets.only(bottom: Sp.md),
      child: Material(
        color: vk.primaryTint,
        borderRadius: BorderRadius.circular(Rd.xl),
        child: InkWell(
          borderRadius: BorderRadius.circular(Rd.xl),
          onTap: _openPlaylist,
          child: Padding(
            padding: const EdgeInsets.all(Sp.md),
            child: Row(children: [
              Ico(VI.playlist_play_rounded, color: vk.accent, size: 24),
              const SizedBox(width: Sp.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('تحميل قائمة التشغيل كاملة', style: context.tt.labelLarge),
                  Text('الفيديو ده جزء من قائمة · حمّلها كلها ورا بعض', style: context.tt.bodySmall),
                ]),
              ),
              Ico(VI.chevron_left_rounded, color: vk.accent),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _advancedOptions() {
    final vk = context.vk;
    final subs = _subs ?? false;
    return Column(children: [
      InkWell(
        borderRadius: BorderRadius.circular(Rd.lg),
        onTap: () => setState(() => _advanced = !_advanced),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Sp.md),
          child: Row(children: [
            Ico(VI.tune_rounded, size: 20, color: vk.textSecondary),
            const SizedBox(width: Sp.sm),
            Expanded(child: Text('خيارات متقدمة', style: context.tt.labelLarge)),
            AnimatedRotation(
              turns: _advanced ? 0.5 : 0,
              duration: const Duration(milliseconds: 220),
              child: Ico(VI.keyboard_arrow_down_rounded, color: vk.textSecondary),
            ),
          ]),
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 220),
        alignment: Alignment.topCenter,
        child: !_advanced
            ? const SizedBox(width: double.infinity)
            : Column(children: [
                TextField(
                  controller: _name,
                  maxLength: 60,
                  decoration: const InputDecoration(labelText: 'اسم الملف (اختياري)', counterText: ''),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تضمين الترجمة العربية والإنجليزية'),
                  subtitle: Text(_subs == null ? 'حسب الإعدادات' : (subs ? 'مفعّلة لهذا التحميل' : 'متوقفة لهذا التحميل')),
                  value: subs,
                  onChanged: (v) => setState(() => _subs = v),
                ),
              ]),
      ),
    ]);
  }

  /// Closes this sheet and offers audio-only streaming for the same link.
  void _listen(String title) {
    _previewKey.currentState?.stop();
    Navigator.pop(context);
    final root = navigatorKey.currentContext;
    if (root != null) showListenSheet(root, widget.url, title: title.isEmpty ? null : title);
  }

  Widget _optionsSkeleton() => Padding(
        padding: const EdgeInsets.only(bottom: Sp.md),
        child: Text('بنحلّل الرابط عشان نعرض الجودات. تقدر تبدأ بالجودة المفضلة من غير انتظار.', style: context.tt.bodySmall),
      );

  List<Widget> _optionsView(MediaInfo info) {
    final vk = context.vk;
    final choices = info.options;
    final index = _selected;
    if (choices.isEmpty || index < 0 || index >= choices.length) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Sp.md),
          child: Text('مفيش جودات ظاهرة هنا. التحميل هيبدأ بالجودة المفضلة عندك.', style: context.tt.bodyMedium),
        ),
        TextButton(onPressed: () => setState(() {
          _previewKey.currentState?.stop();
          _loaded = null;
          _selected = -1;
          _modeChoices.clear();
          _cap = null;
          _preset = null;
          _startLoad(refresh: true);
        }), child: const Text('إعادة التحليل')),
        _advancedOptions(),
      ];
    }
    final selected = choices[index];
    final hasAudio = choices.any((o) => o.audio);
    final hasVideo = choices.any((o) => !o.audio);
    final hasVideoSizes = choices.any((o) => !o.audio && o.bytes != null);
    final recommendation = recommendedFormatIndex(choices, audio: selected.audio, preference: ref.read(settingsProvider).quality);
    final qualityIndices = [for (var i = 0; i < choices.length; i++) if (choices[i].audio == selected.audio) i];
    final overCap = _cap != null && selected.bytes != null && selected.bytes! > _cap!;
    final presets = <(String, String, VIcon)>[
      ('mobile', 'مناسب للموبايل', VI.smartphone_rounded),
      if (hasVideoSizes) ('cap25', 'حوالي 25 ميجا أو أقل', VI.data_saver_on_rounded),
      if (hasVideoSizes) ('cap50', 'حوالي 50 ميجا أو أقل', VI.data_saver_on_rounded),
      ('best', 'أعلى جودة', VI.hd_rounded),
    ];

    return [
      if (hasAudio && hasVideo)
        Container(
          padding: const EdgeInsets.all(Sp.xs),
          decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
          child: Row(children: [
            Expanded(child: _mediaTab(info, audio: false, selected: !selected.audio)),
            const SizedBox(width: Sp.xs),
            Expanded(child: _mediaTab(info, audio: true, selected: selected.audio)),
          ]),
        ),
      const SizedBox(height: Sp.sm),
      Container(
        key: const ValueKey('format-recommendation'),
        padding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: Sp.sm),
        decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.lg)),
        child: Row(children: [
          Ico(selected.audio ? VI.music_note_rounded : VI.videocam_rounded, color: vk.accent),
          const SizedBox(width: Sp.md),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(index == recommendation ? 'الجودة المقترحة' : 'الجودة المختارة', style: context.tt.labelSmall?.copyWith(color: vk.accent)),
            Text(selected.label, style: context.tt.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ])),
          const SizedBox(width: Sp.sm),
          Text(formatDownloadSize(selected, info.duration), style: context.tt.labelMedium?.copyWith(color: vk.textSecondary)),
        ]),
      ),
      if (overCap)
        Padding(
          padding: const EdgeInsets.only(top: Sp.sm),
          child: Text('الحجم المتوقع أكبر من الحد المختار. هنسألك قبل التحميل.', style: context.tt.bodySmall?.copyWith(color: vk.warning)),
        ),
      if (qualityIndices.length > 1 || !selected.audio)
        ExpansionTile(
          key: const ValueKey('format-all-qualities'),
          tilePadding: EdgeInsets.zero,
          shape: const Border(),
          initiallyExpanded: _showQualities,
          onExpansionChanged: (expanded) => _showQualities = expanded,
          title: Text('كل الجودات', style: context.tt.labelLarge),
          leading: Ico(VI.high_quality_rounded, size: 20, color: vk.textSecondary),
          children: [
            if (!selected.audio) Padding(
              padding: const EdgeInsets.only(bottom: Sp.sm),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Wrap(
                  spacing: Sp.xs,
                  runSpacing: Sp.xs,
                  children: [
                    for (final preset in presets)
                      VkChip(label: preset.$2, icon: preset.$3, selected: _preset == preset.$1,
                          onTap: () => _applyPreset(info, preset.$1)),
                  ],
                ),
              ),
            ),
            for (final i in qualityIndices) _optionRow(info, i),
          ],
        ),
      _advancedOptions(),
      const SizedBox(height: Sp.sm),
    ];
  }

  Widget _mediaTab(MediaInfo info, {required bool audio, required bool selected}) {
    final vk = context.vk;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? vk.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(Rd.lg),
        child: InkWell(
          key: ValueKey(audio ? 'format-audio-mode' : 'format-video-mode'),
          borderRadius: BorderRadius.circular(Rd.lg),
          onTap: _busy ? null : () => _chooseMode(info, audio),
          child: Padding(
            padding: const EdgeInsets.all(Sp.sm),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Ico(audio ? VI.music_note_rounded : VI.videocam_rounded, color: selected ? vk.accent : vk.textSecondary, size: 19),
              const SizedBox(width: Sp.xs),
              Text(audio ? 'صوت' : 'فيديو', style: context.tt.labelLarge?.copyWith(color: selected ? vk.accent : vk.textSecondary)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _optionRow(MediaInfo info, int i) {
    final vk = context.vk;
    final o = info.options[i];
    final sel = i == _selected;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(Rd.lg),
        child: InkWell(
          borderRadius: BorderRadius.circular(Rd.lg),
          onTap: _busy ? null : () => setState(() {
            _selected = i;
            _modeChoices[o.audio] = i;
            _preset = null;
            _cap = null;
          }),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: Sp.md),
            decoration: BoxDecoration(
              color: sel ? vk.primaryTint : vk.surfaceAlt,
              borderRadius: BorderRadius.circular(Rd.lg),
              border: Border.all(color: sel ? vk.primary : Colors.transparent, width: 1.2),
            ),
            child: Row(children: [
              Ico(o.audio ? VI.music_note_rounded : VI.play_circle_outline_rounded, color: sel ? vk.accent : vk.textSecondary),
              const SizedBox(width: Sp.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(o.label, style: context.tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(_noteFor(o), style: context.tt.bodySmall),
                ]),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(end: Sp.sm),
                child: Text(formatDownloadSize(o, info.duration), style: context.tt.labelSmall?.copyWith(color: vk.textSecondary)),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: sel ? vk.primary : Colors.transparent,
                  border: Border.all(color: sel ? vk.primary : vk.textSecondary, width: 1.6),
                ),
                child: sel ? Ico(VI.check_rounded, size: 15, color: vk.onPrimary) : null,
              ),
            ]),
          ),
        ),
      ),
    );
  }

  List<Widget> _postGrid(MediaInfo info) {
    final vk = context.vk;
    final all = _picked.length == info.items.length;
    return [
      Row(children: [
        Expanded(child: Text('المنشور فيه ${info.items.length} ملف', style: context.tt.titleSmall)),
        TextButton(
          onPressed: () => setState(() {
            if (all) {
              _picked.clear();
            } else {
              _picked.addAll(info.items.map((e) => e.index));
            }
          }),
          child: Text(all ? 'إلغاء التحديد' : 'تحديد الكل'),
        ),
      ]),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: info.items.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 6, crossAxisSpacing: 6),
        itemBuilder: (_, i) {
          final it = info.items[i];
          final on = _picked.contains(it.index);
          return GestureDetector(
            onTap: () => setState(() {
              if (on) {
                _picked.remove(it.index);
              } else {
                _picked.add(it.index);
              }
            }),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Rd.lg),
              child: Stack(fit: StackFit.expand, children: [
                MediaThumb(url: it.thumbnail, width: double.infinity, height: double.infinity, audio: false),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  color: on ? vk.primary.withAlpha(70) : Colors.black.withAlpha(40),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: on ? vk.primary : Colors.black38,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: on ? Ico(VI.check_rounded, size: 14, color: vk.onPrimary) : null,
                  ),
                ),
                if (it.video)
                  const Positioned(bottom: 6, left: 6, child: Ico(VI.videocam_rounded, color: Colors.white, size: 18)),
              ]),
            ),
          );
        },
      ),
      const SizedBox(height: Sp.lg),
    ];
  }

  Widget _secondaryActions(MediaInfo? info, {required String title, String? thumb}) {
    final vk = context.vk;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Wrap(
        spacing: Sp.sm,
        runSpacing: Sp.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton.filledTonal(
            tooltip: 'إضافة إلى مجموعة',
            icon: const Ico(VI.bookmark_add_outlined),
            onPressed: _busy ? null : () {
              _previewKey.currentState?.stop();
              showAddToCollection(context, ref, title: title.isEmpty ? _hostOf(widget.url) : title,
                  url: widget.url, thumbnail: thumb);
            },
          ),
          if (info == null || info.items.isEmpty)
            IconButton.filledTonal(
              tooltip: 'استماع صوت فقط من غير تحميل',
              icon: const Ico(VI.headphones_rounded),
              onPressed: _busy ? null : () => _listen(title),
            ),
          IconButton.filledTonal(
            tooltip: _at == null ? 'تحميل في وقت محدد' : 'إلغاء الجدولة',
            icon: Ico(_at == null ? VI.schedule_rounded : VI.close_rounded, color: _at == null ? null : vk.accent),
            onPressed: _busy ? null : () async {
              if (_at != null) {
                setState(() => _at = null);
                return;
              }
              _previewKey.currentState?.stop();
              final t = await pickScheduleTime(context);
              if (t != null && mounted) setState(() => _at = t);
            },
          ),
        ],
      ),
    );
  }

  Widget _footer(MediaInfo? info) {
    final vk = context.vk;
    final isPost = info != null && info.items.length > 1;
    final enabled = !isPost || _picked.isNotEmpty;
    final opt = info != null && _selected >= 0 && _selected < info.options.length ? info.options[_selected] : null;
    final label = _busy
        ? 'جارٍ الإضافة…'
        : _at != null
            ? 'جدولة التحميل · ${fmtClock(_at!)}'
            : isPost
                ? 'تحميل المحدد (${_picked.length})'
                : opt == null
                    ? 'تحميل بالجودة المفضلة'
                    : opt.audio ? 'تحميل الصوت' : 'تحميل الفيديو';
    return Container(
      padding: EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.lg, Sp.md + MediaQuery.of(context).viewPadding.bottom),
      decoration: BoxDecoration(color: vk.surface, border: Border(top: BorderSide(color: vk.separator, width: 0.5))),
      child: VkButton(
        key: const ValueKey('format-download'),
        label: label,
        icon: _at == null ? VI.download_rounded : VI.schedule_rounded,
        onPressed: enabled && !_busy ? _download : null,
      ),
    );
  }

  // ---------------------------------------------------------------- playlist

  Widget _playlistView() {
    final vk = context.vk;
    return FutureBuilder<PlaylistInfo>(
      future: _playlist,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.lg, Sp.xl),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              VkSkeleton(height: 48, radius: Rd.lg),
              SizedBox(height: Sp.md),
              VkSkeleton(height: 40, radius: Rd.lg),
              SizedBox(height: Sp.md),
              VkSkeleton(height: 40, radius: Rd.lg),
            ]),
          );
        }
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.lg, Sp.lg),
            child: SingleChildScrollView(child: _errorBody(snap.error!, _openPlaylist)),
          );
        }
        final pl = snap.data!;
        if (pl.entries.isEmpty) {
          return Padding(padding: const EdgeInsets.all(Sp.lg), child: _errorBody('القائمة فاضية', null));
        }
        final chosen = pl.entries.length - _excluded.length;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: CustomScrollView(shrinkWrap: true, slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    Row(children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.lg)),
                        child: Ico(VI.queue_music_rounded, color: vk.accent),
                      ),
                      const SizedBox(width: Sp.md),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(pl.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall),
                          Text('${pl.entries.length} عنصر · بيتحملوا بالترتيب وتقدر تكمّلهم في أي وقت', style: context.tt.bodySmall),
                        ]),
                      ),
                    ]),
                    const SizedBox(height: Sp.lg),
                    Wrap(spacing: Sp.sm, runSpacing: Sp.sm, children: [
                      for (var i = 0; i < _playlistOptions.length; i++)
                        VkChip(
                          label: _playlistOptions[i].label,
                          icon: _playlistOptions[i].audio ? VI.music_note_rounded : VI.videocam_rounded,
                          selected: i == _plQuality,
                          onTap: () => setState(() => _plQuality = i),
                        ),
                    ]),
                    const SizedBox(height: Sp.sm),
                    Row(children: [
                      Expanded(
                        child: Text(
                          'محدد $chosen من ${pl.entries.length}${_estimate(pl, _playlistOptions[_plQuality])}',
                          style: context.tt.labelMedium,
                        ),
                      ),
                      TextButton(onPressed: () => _pickRange(pl.entries.length), child: const Text('من - إلى')),
                      TextButton(
                        onPressed: () => setState(() {
                          if (_excluded.isEmpty) {
                            _excluded.addAll(List<int>.generate(pl.entries.length, (i) => i));
                          } else {
                            _excluded.clear();
                          }
                        }),
                        child: Text(_excluded.isEmpty ? 'إلغاء الكل' : 'تحديد الكل'),
                      ),
                    ]),
                  ]),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
                sliver: SliverList.builder(
                  itemCount: pl.entries.length,
                  itemBuilder: (_, i) {
                    final e = pl.entries[i];
                    final d = fmtDuration(e.duration);
                    return CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      secondary: MediaThumb(url: e.thumbnail, width: 72, height: 42, badge: d.isEmpty ? null : d),
                      title: Text('${i + 1}. ${e.title}', maxLines: 2, overflow: TextOverflow.ellipsis),
                      value: !_excluded.contains(i),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _excluded.remove(i);
                        } else {
                          _excluded.add(i);
                        }
                      }),
                    );
                  },
                ),
              ),
            ]),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.md + MediaQuery.of(context).viewPadding.bottom),
            decoration: BoxDecoration(color: vk.surface, border: Border(top: BorderSide(color: vk.separator, width: 0.5))),
            child: Row(children: [
              IconButton.filledTonal(
                tooltip: 'حفظ القائمة كمجموعة',
                icon: const Ico(VI.bookmark_add_outlined),
                onPressed: () async {
                  final notifier = ref.read(collectionsProvider.notifier);
                  final messenger = ScaffoldMessenger.of(context);
                  final id = notifier.create(pl.title);
                  final n = notifier.addMany(id, [
                    for (var i = 0; i < pl.entries.length; i++)
                      if (!_excluded.contains(i)) (pl.entries[i].title, pl.entries[i].url, pl.entries[i].thumbnail),
                  ]);
                  messenger.showSnackBar(SnackBar(content: Text('تم حفظ $n عنصر في مجموعة «${pl.title}»')));
                },
              ),
              const SizedBox(width: Sp.xs),
              IconButton.filledTonal(
                tooltip: 'تحميل تلقائي للجديد',
                icon: const Ico(VI.schedule_rounded),
                onPressed: () => showAutoDownloadSheet(context, url: widget.url, title: pl.title, initialQuality: _plQuality),
              ),
              const SizedBox(width: Sp.md),
              Expanded(
                child: VkButton(
                  label: _busy ? 'جارٍ الإضافة…' : (chosen > _batchMax ? 'تحميل أول $_batchMax من المحدد' : 'تحميل المحدد ($chosen)'),
                  icon: VI.download_rounded,
                  onPressed: chosen == 0 || _busy
                      ? null
                      : () async {
                          if (!await _wifiOk() || !mounted) return;
                          setState(() => _busy = true);
                          try {
                            final n = ref.read(downloadsProvider.notifier);
                            final picked = [for (var i = 0; i < pl.entries.length; i++) if (!_excluded.contains(i)) i];
                            final batch = picked.take(_batchMax).toList();
                            final count = await n.enqueueMany(
                              [for (final i in batch) pl.entries[i]],
                              _playlistOptions[_plQuality],
                              group: pl.title,
                            );
                            if (picked.length > _batchMax) {
                              // keep the sheet open: the pieces already queued are unticked, so the next tap continues
                              setState(() => _excluded.addAll(batch));
                              _snack('تمت إضافة $count عنصر. باقي ${picked.length - batch.length}، اضغط تاني لإضافتهم');
                            } else {
                              _done(count == 0 ? 'العناصر دي موجودة بالفعل في التحميلات' : 'تمت إضافة $count عنصر · تابعهم من التحميلات');
                            }
                          } catch (e) {
                            _snack(friendlyError(e));
                          } finally {
                            if (mounted) setState(() => _busy = false);
                          }
                        },
                ),
              ),
            ]),
          ),
        ]);
      },
    );
  }

  /// "≈ 1.2 GB" for the chosen items, from their durations (empty when none has a known length).
  String _estimate(PlaylistInfo pl, DownloadOption o) {
    var bytes = 0, known = 0;
    for (var i = 0; i < pl.entries.length; i++) {
      final d = pl.entries[i].duration;
      if (_excluded.contains(i) || d == null) continue;
      bytes += estimateBytes(d, o);
      known++;
    }
    return known == 0 ? '' : ' · ≈ ${fmtBytes(bytes)}';
  }

  /// Selects a continuous range, handy for long courses and series.
  Future<void> _pickRange(int total) async {
    var range = RangeValues(1, total.toDouble());
    if (total < 2) return;
    final picked = await showDialog<RangeValues>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('من ${range.start.round()} إلى ${range.end.round()}'),
          content: RangeSlider(
            min: 1,
            max: total.toDouble(),
            divisions: total - 1,
            values: range,
            labels: RangeLabels('${range.start.round()}', '${range.end.round()}'),
            onChanged: (v) => setLocal(() => range = v),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, range), child: const Text('تحديد')),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _excluded.clear();
      for (var i = 0; i < total; i++) {
        if (i + 1 < picked.start.round() || i + 1 > picked.end.round()) _excluded.add(i);
      }
    });
  }

  Widget _errorBody(Object e, VoidCallback? retry) {
    final vk = context.vk;
    return FadeSlideIn(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(color: vk.danger.withAlpha(30), shape: BoxShape.circle),
          child: Ico(VI.link_off_rounded, size: 28, color: vk.danger),
        ),
        const SizedBox(height: Sp.md),
        Text(friendlyError(e), textAlign: TextAlign.center, style: context.tt.titleMedium),
        const SizedBox(height: Sp.xs),
        Text(_hostOf(widget.url), textDirection: TextDirection.ltr, style: context.tt.bodySmall),
        const SizedBox(height: Sp.md),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(Sp.md),
          decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.xl)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('جرّب كده:', style: context.tt.labelLarge),
            for (final tip in problemTips(e))
              Padding(
                padding: const EdgeInsets.only(top: Sp.sm),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Ico(VI.check_circle_outline_rounded, size: 18, color: vk.accent),
                  const SizedBox(width: Sp.sm),
                  Expanded(child: Text(tip, style: context.tt.bodyMedium)),
                ]),
              ),
          ]),
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          shape: const Border(),
          title: Text('تفاصيل تقنية', style: context.tt.labelMedium?.copyWith(color: vk.textSecondary)),
          children: [
            SelectableText(rawError(e), maxLines: 8, textDirection: TextDirection.ltr, style: context.tt.bodySmall?.copyWith(fontSize: 11)),
          ],
        ),
        const SizedBox(height: Sp.sm),
        if (retry != null) VkButton(label: 'إعادة المحاولة', icon: VI.refresh_rounded, onPressed: retry),
        const SizedBox(height: Sp.sm),
        VkButton(
          label: 'افتحه في المتصفح',
          icon: VI.public_rounded,
          mode: VkButtonMode.secondary,
          onPressed: () {
            final url = widget.url;
            Navigator.pop(context);
            openInBrowser(url);
          },
        ),
      ]),
    );
  }
}
