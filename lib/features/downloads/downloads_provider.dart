import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/engine/engine.dart';

enum DlStatus { running, done, error, cancelled }

class DownloadItem {
  final String id, title, url, label;
  final String? thumbnail, path, error;
  final bool audio;
  final DlStatus status;
  final double progress;
  final int eta, createdAt;

  const DownloadItem({
    required this.id,
    required this.title,
    required this.url,
    required this.label,
    required this.audio,
    required this.createdAt,
    this.thumbnail,
    this.path,
    this.error,
    this.status = DlStatus.running,
    this.progress = 0,
    this.eta = 0,
  });

  DownloadItem copyWith({DlStatus? status, double? progress, int? eta, String? path, String? error}) => DownloadItem(
        id: id,
        title: title,
        url: url,
        label: label,
        audio: audio,
        createdAt: createdAt,
        thumbnail: thumbnail,
        path: path ?? this.path,
        error: error ?? this.error,
        status: status ?? this.status,
        progress: progress ?? this.progress,
        eta: eta ?? this.eta,
      );

  Map<String, dynamic> toJson() => {
        'id': id, 'title': title, 'url': url, 'label': label, 'audio': audio, 'createdAt': createdAt,
        'thumbnail': thumbnail, 'path': path, 'error': error, 'status': status.name, 'progress': progress,
      };

  factory DownloadItem.fromJson(Map<String, dynamic> j) => DownloadItem(
        id: j['id'] as String,
        title: j['title'] as String,
        url: j['url'] as String,
        label: j['label'] as String,
        audio: j['audio'] as bool,
        createdAt: j['createdAt'] as int,
        thumbnail: j['thumbnail'] as String?,
        path: j['path'] as String?,
        error: j['error'] as String?,
        status: DlStatus.values.firstWhere((s) => s.name == j['status'], orElse: () => DlStatus.error),
        progress: (j['progress'] as num?)?.toDouble() ?? 0,
      );
}

class DownloadsNotifier extends StateNotifier<List<DownloadItem>> {
  DownloadsNotifier() : super(const []) {
    _load();
    _sub = Engine.progress.listen(_onEvent, onError: (_) {});
  }

  static const _key = 'downloads_v1';
  StreamSubscription<EngineEvent>? _sub;

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw == null) return;
    final list = (jsonDecode(raw) as List)
        .map((e) => DownloadItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    state = [
      for (final d in list)
        d.status == DlStatus.running ? d.copyWith(status: DlStatus.error, error: 'تم إيقاف التحميل') : d,
    ];
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(state.map((e) => e.toJson()).toList()));
  }

  DownloadItem _apply(DownloadItem d, EngineEvent e) {
    if (e.type == 'progress') return d.copyWith(progress: e.progress, eta: e.eta);
    if (e.type == 'done') return d.copyWith(status: DlStatus.done, progress: 1, path: e.path);
    return d.copyWith(status: DlStatus.error, error: e.message ?? 'فشل التحميل');
  }

  void _onEvent(EngineEvent e) {
    state = [
      for (final d in state)
        (d.id != e.id || d.status == DlStatus.cancelled) ? d : _apply(d, e),
    ];
    if (e.type != 'progress') _save();
  }

  Future<void> start(MediaInfo info, DownloadOption o) async {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final item = DownloadItem(
      id: id,
      title: info.title,
      url: info.url,
      label: o.label,
      audio: o.audio,
      thumbnail: info.thumbnail,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    state = [item, ...state];
    try {
      await Engine.download(id: id, url: info.url, option: o);
    } catch (e) {
      _onEvent(EngineEvent(id, 'error', 0, 0, null, e.toString()));
    }
  }

  Future<void> cancel(String id) async {
    state = [for (final d in state) d.id == id ? d.copyWith(status: DlStatus.cancelled) : d];
    _save();
    try {
      await Engine.cancel(id);
    } catch (_) {}
  }

  Future<void> retry(DownloadItem d) async {
    state = state.where((x) => x.id != d.id).toList();
    final info = MediaInfo(d.url, d.title, d.thumbnail, null, null, const []);
    await start(info, DownloadOption(d.label, d.audio, d.audio ? 'ba/b' : 'bv*+ba/b'));
  }

  Future<void> remove(DownloadItem d, {bool deleteFile = false}) async {
    if (deleteFile && d.path != null) {
      try {
        await Engine.delete(d.path!);
      } catch (_) {}
    }
    state = state.where((x) => x.id != d.id).toList();
    _save();
  }

  Future<void> open(DownloadItem d) async {
    if (d.path != null) await Engine.open(d.path!);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

final downloadsProvider =
    StateNotifierProvider<DownloadsNotifier, List<DownloadItem>>((ref) => DownloadsNotifier());
