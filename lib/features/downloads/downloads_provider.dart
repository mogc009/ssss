import '../../core/safety/adult_guard.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/engine/engine.dart';
import '../../core/settings/settings_provider.dart';

enum DlStatus { queued, running, paused, done, error }

class DownloadItem {
  final String id, title, url, label, selector;
  final String? thumbnail, path, error;
  final bool audio;
  final DlStatus status;
  final double progress;
  final int eta, createdAt;
  final String afmt; // mp3 | m4a
  final int abr; // kbps, 0 = best
  final int item; // 1-based entry inside a multi-file post, 0 = whole link
  final String group; // playlist title, empty for a single download
  final String name; // custom file name chosen by the user
  final String referer, ua; // set for media captured in the built-in browser
  final bool? subs; // per-download subtitles choice, null = follow settings
  final String speed, size, stage; // live values reported by the engine
  final int bytes; // final file size
  final String kind; // '' = media from yt-dlp, 'file' = direct download of any file (pdf, zip, apk...)
  final String mime; // mime type of a direct file download

  const DownloadItem({
    required this.id,
    required this.title,
    required this.url,
    required this.label,
    required this.selector,
    required this.audio,
    required this.createdAt,
    this.thumbnail,
    this.path,
    this.error,
    this.status = DlStatus.queued,
    this.progress = 0,
    this.eta = 0,
    this.afmt = 'mp3',
    this.abr = 0,
    this.item = 0,
    this.group = '',
    this.name = '',
    this.referer = '',
    this.ua = '',
    this.subs,
    this.speed = '',
    this.size = '',
    this.stage = '',
    this.bytes = 0,
    this.kind = '',
    this.mime = '',
  });

  /// A direct file download (not video/audio): shown with a file badge, opened with the system, never played.
  bool get isFile => kind == 'file';

  Map<String, dynamic> toJson() => {
        'id': id, 'title': title, 'url': url, 'label': label, 'selector': selector, 'audio': audio,
        'createdAt': createdAt, 'thumbnail': thumbnail, 'path': path, 'error': error,
        'status': status.name, 'progress': progress, 'afmt': afmt, 'abr': abr, 'item': item,
        if (group.isNotEmpty) 'group': group,
        if (name.isNotEmpty) 'name': name,
        if (referer.isNotEmpty) 'referer': referer,
        if (ua.isNotEmpty) 'ua': ua,
        if (subs != null) 'subs': subs,
        if (kind.isNotEmpty) 'kind': kind,
        if (mime.isNotEmpty) 'mime': mime,
      };

  factory DownloadItem.fromJson(Map<String, dynamic> j) => DownloadItem(
        id: j['id'] as String,
        title: j['title'] as String,
        url: j['url'] as String,
        label: j['label'] as String,
        selector: (j['selector'] as String?) ?? 'bv*+ba/b',
        audio: j['audio'] as bool,
        createdAt: j['createdAt'] as int,
        thumbnail: j['thumbnail'] as String?,
        path: j['path'] as String?,
        error: j['error'] as String?,
        status: DlStatus.values.firstWhere((s) => s.name == j['status'], orElse: () => DlStatus.paused),
        eta: (j['eta'] as num?)?.toInt() ?? 0,
        progress: (j['progress'] as num?)?.toDouble() ?? 0,
        afmt: (j['afmt'] as String?) ?? 'mp3',
        abr: (j['abr'] as num?)?.toInt() ?? 0,
        item: (j['item'] as num?)?.toInt() ?? 0,
        group: (j['group'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        referer: (j['referer'] as String?) ?? '',
        ua: (j['ua'] as String?) ?? '',
        subs: j['subs'] as bool?,
        speed: (j['speed'] as String?) ?? '',
        size: (j['size'] as String?) ?? '',
        stage: (j['stage'] as String?) ?? '',
        bytes: (j['bytes'] as num?)?.toInt() ?? 0,
        kind: (j['kind'] as String?) ?? '',
        mime: (j['mime'] as String?) ?? '',
      );
}

extension DownloadListMedia on List<DownloadItem> {
  /// Only video/audio downloads: library, recent lists and counters use this so direct files (pdf, zip...) stay out of them.
  List<DownloadItem> get media => where((d) => !d.isFile).toList();
}

class DownloadsNotifier extends StateNotifier<List<DownloadItem>> {
  final Ref ref;
  DownloadsNotifier(this.ref) : super(const []) {
    ready = _load();
    ref.listen<AppSettings>(settingsProvider, (old, next) {
      if (old?.wifiOnly != next.wifiOnly || old?.maxConcurrent != next.maxConcurrent) _limits(next);
    });
  }
  static const channel = MethodChannel('vidora/engine');
  late final Future<void> ready;
  StreamSubscription<dynamic>? _sub;
  int _seq = 0;

  Future<void> _limits(AppSettings s) => channel.invokeMethod('limits', {'max': s.maxConcurrent, 'wifi': s.wifiOnly});
  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final legacy = p.getString('downloads_v2');
    if (legacy != null) {
      await channel.invokeMethod('insert', {'rows': (jsonDecode(legacy) as List).map(jsonEncode).toList(), 'migration': true});
      await p.remove('downloads_v2');
    }
    _sub = const EventChannel('vidora/progress').receiveBroadcastStream().listen((raw) {
      if(raw is List) {
        final byId={for(final d in state) d.id:d};
        for(final entry in raw) { final d=DownloadItem.fromJson(jsonDecode(entry as String)); byId[d.id]=d; }
        state=byId.values.toList()..sort((a,b)=>b.createdAt.compareTo(a.createdAt));
        return;
      }
      if(raw is Map) { state=state.where((d)=>d.id!=raw['removed']).toList(); return; }
      final d = DownloadItem.fromJson(jsonDecode(raw as String));
      final existing = state.indexWhere((x) => x.id == d.id);
      if (existing < 0) { state = [d,...state]; } else { state = [...state]..[existing] = d; }
    });
    await refresh();
    await _limits(ref.read(settingsProvider));
    await channel.invokeMethod("clean");
    await inspect();
  }
  Future<Map<String,int>> inspect() async {
    final sizes=await channel.invokeMapMethod<String,int>('inspect') ?? {};
    for(final entry in sizes.entries.where((e)=>e.value<0)) {await forget(entry.key);}
    return sizes;
  }
  Future<void> refresh() async {
    final rows = await channel.invokeListMethod<String>('snapshot') ?? [];
    state = rows.map((s) => DownloadItem.fromJson(jsonDecode(s))).toList()
      ..sort((a,b) => b.createdAt.compareTo(a.createdAt));
  }
  Future<int> enqueueMany(List<SearchItem> items, DownloadOption option, {String group = '', bool? subs}) async {
    await ready;
    final batch = <String>[];
    for (final e in items) {
      if (AdultGuard.isAdultResult(title: e.title, uploader: e.uploader, url: e.url)) {
        AdultGuard.warn();
        continue;
      }
      final created = DateTime.now().microsecondsSinceEpoch + _seq++;
      batch.add(jsonEncode(DownloadItem(
        id: '$created',
        createdAt: created,
        title: e.title,
        url: e.url,
        thumbnail: e.thumbnail,
        audio: option.audio,
        selector: option.selector,
        label: option.label,
        afmt: option.afmt,
        abr: option.abr,
        group: group,
        subs: subs,
      ).toJson()));
    }
    return await channel.invokeMethod<int>('insert', {'rows': batch}) ?? 0;
  }

  /// Queues one download and returns its id, or null if an identical one already exists.
  Future<String?> enqueueOne({
    required String title,
    required String url,
    String? thumbnail,
    required DownloadOption option,
    int item = 0,
    String name = '',
    String referer = '',
    String ua = '',
    bool? subs,
  }) async {
    if (AdultGuard.isAdultResult(title: title, url: url)) {
      AdultGuard.warn();
      return null;
    }
    await ready;
    final created = DateTime.now().microsecondsSinceEpoch + _seq++;
    final row = DownloadItem(
      id: '$created',
      createdAt: created,
      title: title,
      url: url,
      thumbnail: thumbnail,
      audio: option.audio,
      selector: option.selector,
      label: option.label,
      afmt: option.afmt,
      abr: option.abr,
      item: item,
      name: name,
      referer: referer,
      ua: ua,
      subs: subs,
    );
    final added = await channel.invokeMethod<int>('insert', {
      'rows': [jsonEncode(row.toJson())],
    });
    return (added ?? 0) > 0 ? '$created' : null;
  }

  Future<int> enqueue({
    required String title,
    required String url,
    String? thumbnail,
    required DownloadOption option,
    int item = 0,
  }) async => (await enqueueOne(title: title, url: url, thumbnail: thumbnail, option: option, item: item)) == null ? 0 : 1;

  /// Updates the title/thumbnail of a queued row once the real metadata is known.
  Future<void> retitle(String id, String title, String? thumbnail) async {
    try {
      await Engine.retitle(id, title, thumbnail);
    } catch (_) {}
  }

  Future<void> pause(String id) => Engine.cancel(id);
  Future<void> resume(String id) => channel.invokeMethod('resume',{'id':id});
  /// op: pause | resume | remove, applied to many downloads at once.
  Future<void> bulk(Iterable<DownloadItem> items, String op) =>
      channel.invokeMethod('bulk', {'ids': [for (final d in items) d.id], 'op': op});
  Future<void> prioritize(String id) => channel.invokeMethod('prioritize', {'id': id});
  Future<void> remove(DownloadItem d,{bool deleteFile=false}) async {
    if(deleteFile && d.path!=null) await Engine.delete(d.path!);
    await forget(d.id);
  }
  Future<void> forget(String id) async {
    await Engine.discard(id);
    state = state.where((d)=>d.id!=id).toList();
  }
  Future<void> openExternally(DownloadItem d) async {
    if (d.path != null) await Engine.open(d.path!);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

final downloadsProvider =
    StateNotifierProvider<DownloadsNotifier, List<DownloadItem>>((ref) => DownloadsNotifier(ref));

/// Number of unfinished downloads; watching this does not rebuild on every progress tick.
final activeDownloadsProvider = Provider<int>((ref) => ref.watch(downloadsProvider
    .select((l) => l.where((d) => d.status == DlStatus.running || d.status == DlStatus.queued).length)));
