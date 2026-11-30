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
  });

  DownloadItem copyWith({DlStatus? status, double? progress, int? eta, String? path, String? error, bool clearError = false}) =>
      DownloadItem(
        id: id,
        title: title,
        url: url,
        label: label,
        selector: selector,
        audio: audio,
        createdAt: createdAt,
        thumbnail: thumbnail,
        path: path ?? this.path,
        error: clearError ? null : (error ?? this.error),
        status: status ?? this.status,
        progress: progress ?? this.progress,
        eta: eta ?? this.eta,
        afmt: afmt,
        abr: abr,
        item: item,
      );

  Map<String, dynamic> toJson() => {
        'id': id, 'title': title, 'url': url, 'label': label, 'selector': selector, 'audio': audio,
        'createdAt': createdAt, 'thumbnail': thumbnail, 'path': path, 'error': error,
        'status': status.name, 'progress': progress, 'afmt': afmt, 'abr': abr, 'item': item,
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
      );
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
  String _row(String title, String url, String? thumbnail, DownloadOption option, int item, String id, int created) =>
      jsonEncode(DownloadItem(
        id: id,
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
      ).toJson());

  Future<int> enqueueMany(List<SearchItem> items, DownloadOption option) async {
    await ready;
    final batch = <String>[];
    for (final e in items) {
      final created = DateTime.now().microsecondsSinceEpoch + _seq++;
      batch.add(_row(e.title, e.url, e.thumbnail, option, 0, '$created', created));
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
  }) async {
    await ready;
    final created = DateTime.now().microsecondsSinceEpoch + _seq++;
    final added = await channel.invokeMethod<int>('insert', {
      'rows': [_row(title, url, thumbnail, option, item, '$created', created)],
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
