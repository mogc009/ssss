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
      );

  Map<String, dynamic> toJson() => {
        'id': id, 'title': title, 'url': url, 'label': label, 'selector': selector, 'audio': audio,
        'createdAt': createdAt, 'thumbnail': thumbnail, 'path': path, 'error': error,
        'status': status.name, 'progress': progress,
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
        progress: (j['progress'] as num?)?.toDouble() ?? 0,
      );
}

class DownloadsNotifier extends StateNotifier<List<DownloadItem>> {
  final Ref ref;
  DownloadsNotifier(this.ref) : super(const []) {
    _load();
    _sub = Engine.progress.listen(_onEvent, onError: (_) {});
  }

  static const _key = 'downloads_v2';
  StreamSubscription<EngineEvent>? _sub;
  int _seq = 0;

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw == null) return;
    final list = (jsonDecode(raw) as List)
        .map((e) => DownloadItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    state = [
      for (final d in list)
        (d.status == DlStatus.running || d.status == DlStatus.queued) ? d.copyWith(status: DlStatus.paused) : d,
    ];
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(state.map((e) => e.toJson()).toList()));
  }

  DownloadItem _apply(DownloadItem d, EngineEvent e) {
    if (e.type == 'progress') {
      if (d.status == DlStatus.paused) return d;
      return d.copyWith(status: DlStatus.running, progress: e.progress, eta: e.eta);
    }
    if (e.type == 'done') return d.copyWith(status: DlStatus.done, progress: 1, path: e.path, clearError: true);
    if (d.status == DlStatus.paused) return d;
    return d.copyWith(status: DlStatus.error, error: e.message ?? 'فشل التحميل');
  }

  void _onEvent(EngineEvent e) {
    state = [for (final d in state) d.id == e.id ? _apply(d, e) : d];
    if (e.type != 'progress') {
      _save();
      _pump();
    }
  }

  /// Starts queued items while respecting the "max concurrent downloads" setting.
  void _pump() {
    final max = ref.read(settingsProvider).maxConcurrent;
    var running = state.where((d) => d.status == DlStatus.running).length;
    final queued = state.where((d) => d.status == DlStatus.queued).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    for (final d in queued) {
      if (running >= max) break;
      running++;
      _launch(d);
    }
  }

  void _launch(DownloadItem d) {
    state = [for (final x in state) x.id == d.id ? x.copyWith(status: DlStatus.running, clearError: true) : x];
    Engine.download(
      id: d.id,
      url: d.url,
      title: d.title,
      option: DownloadOption(d.label, d.audio, d.selector),
    ).catchError((Object e) {
      _onEvent(EngineEvent(d.id, 'error', 0, 0, null, rawError(e)));
    });
  }

  void enqueue({
    required String title,
    required String url,
    String? thumbnail,
    required DownloadOption option,
  }) {
    final created = DateTime.now().microsecondsSinceEpoch + (_seq++);
    final item = DownloadItem(
      id: created.toString(),
      title: title.isEmpty ? url : title,
      url: url,
      label: option.label,
      selector: option.selector,
      audio: option.audio,
      thumbnail: thumbnail,
      createdAt: created,
    );
    state = [item, ...state];
    _save();
    _pump();
  }

  Future<void> pause(String id) async {
    state = [for (final d in state) d.id == id ? d.copyWith(status: DlStatus.paused) : d];
    _save();
    try {
      await Engine.cancel(id);
    } catch (_) {}
    _pump();
  }

  void resume(String id) {
    state = [for (final d in state) d.id == id ? d.copyWith(status: DlStatus.queued, clearError: true) : d];
    _save();
    _pump();
  }

  Future<void> remove(DownloadItem d, {bool deleteFile = false}) async {
    if (d.status == DlStatus.running) {
      try {
        await Engine.cancel(d.id);
      } catch (_) {}
    }
    if (d.status != DlStatus.done) {
      try {
        await Engine.discard(d.id);
      } catch (_) {}
    } else if (deleteFile && d.path != null) {
      try {
        await Engine.delete(d.path!);
      } catch (_) {}
    }
    state = state.where((x) => x.id != d.id).toList();
    _save();
    _pump();
  }

  /// Removes the entry only (the file was moved elsewhere, e.g. the vault).
  void forget(String id) {
    state = state.where((x) => x.id != id).toList();
    _save();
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
