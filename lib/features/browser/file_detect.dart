import 'dart:convert';
import '../../core/icons/vk_icons.dart';

/// What a downloaded file is, for the icon and the label in the download sheet.
enum FileKind { apk, archive, pdf, doc, sheet, slides, audio, video, image, program, other }

const _archiveExt = {'zip', 'rar', '7z', 'tar', 'gz', 'tgz', 'bz2', 'xz', 'zst', 'iso', 'cab'};
const _docExt = {'doc', 'docx', 'odt', 'rtf', 'txt', 'epub', 'mobi', 'azw3', 'md'};
const _sheetExt = {'xls', 'xlsx', 'csv', 'ods'};
const _slidesExt = {'ppt', 'pptx', 'odp', 'key'};
const _apkExt = {'apk', 'xapk', 'apks', 'aab'};
const _programExt = {'exe', 'msi', 'dmg', 'deb', 'rpm', 'pkg', 'jar'};
const _audioExt = {'mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg', 'opus', 'wma', 'amr'};
const _videoExt = {'mp4', 'mkv', 'avi', 'mov', 'webm', 'flv', 'wmv', '3gp', 'ts', 'm4v'};
const _imageExt = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'svg', 'heic', 'avif', 'tiff', 'ico'};
const _otherExt = {'torrent', 'srt', 'ass', 'vtt', 'ttf', 'otf', 'psd', 'apkm'};

/// Extensions that a plain navigation should treat as "this is a file to save", not a page to show.
/// Videos and pictures are left out on purpose: the page player, the sniffer and long-press save handle them.
final Set<String> kNavDownloadExt = {'pdf', ..._archiveExt, ..._docExt, ..._sheetExt, ..._slidesExt, ..._apkExt, ..._programExt, ..._audioExt, ..._otherExt};

String extensionOf(String name) {
  final i = name.lastIndexOf('.');
  if (i < 0 || i == name.length - 1) return '';
  return name.substring(i + 1).toLowerCase();
}

FileKind kindOf(String name, [String? mime]) {
  final e = extensionOf(name);
  if (_apkExt.contains(e)) return FileKind.apk;
  if (e == 'pdf') return FileKind.pdf;
  if (_archiveExt.contains(e)) return FileKind.archive;
  if (_docExt.contains(e)) return FileKind.doc;
  if (_sheetExt.contains(e)) return FileKind.sheet;
  if (_slidesExt.contains(e)) return FileKind.slides;
  if (_programExt.contains(e)) return FileKind.program;
  if (_audioExt.contains(e)) return FileKind.audio;
  if (_videoExt.contains(e)) return FileKind.video;
  if (_imageExt.contains(e)) return FileKind.image;
  final m = (mime ?? '').toLowerCase();
  if (m == 'application/vnd.android.package-archive') return FileKind.apk;
  if (m == 'application/pdf') return FileKind.pdf;
  if (m.contains('zip') || m.contains('rar') || m.contains('7z') || m.contains('tar') || m.contains('compressed')) return FileKind.archive;
  if (m.startsWith('audio/')) return FileKind.audio;
  if (m.startsWith('video/')) return FileKind.video;
  if (m.startsWith('image/')) return FileKind.image;
  if (m.contains('spreadsheet') || m.contains('excel')) return FileKind.sheet;
  if (m.contains('presentation') || m.contains('powerpoint')) return FileKind.slides;
  if (m.contains('word') || m.startsWith('text/')) return FileKind.doc;
  return FileKind.other;
}

String kindLabel(FileKind k) => switch (k) {
      FileKind.apk => 'تطبيق أندرويد',
      FileKind.archive => 'ملف مضغوط',
      FileKind.pdf => 'ملف PDF',
      FileKind.doc => 'مستند',
      FileKind.sheet => 'جدول بيانات',
      FileKind.slides => 'عرض تقديمي',
      FileKind.audio => 'ملف صوتي',
      FileKind.video => 'ملف فيديو',
      FileKind.image => 'صورة',
      FileKind.program => 'برنامج',
      FileKind.other => 'ملف',
    };

VIcon kindIcon(FileKind k) => switch (k) {
      FileKind.apk => VI.install_mobile_rounded,
      FileKind.archive => VI.folder_special_rounded,
      FileKind.pdf || FileKind.doc || FileKind.sheet || FileKind.slides => VI.text_fields_rounded,
      FileKind.audio => VI.music_note_rounded,
      FileKind.video => VI.movie_rounded,
      FileKind.image => VI.image_outlined,
      FileKind.program => VI.memory_rounded,
      FileKind.other => VI.download_outlined,
    };

const _mimeExt = {
  'application/pdf': 'pdf',
  'application/zip': 'zip',
  'application/x-zip-compressed': 'zip',
  'application/vnd.rar': 'rar',
  'application/x-rar-compressed': 'rar',
  'application/x-7z-compressed': '7z',
  'application/gzip': 'gz',
  'application/x-tar': 'tar',
  'application/vnd.android.package-archive': 'apk',
  'application/msword': 'doc',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document': 'docx',
  'application/vnd.ms-excel': 'xls',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'xlsx',
  'application/vnd.ms-powerpoint': 'ppt',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation': 'pptx',
  'application/epub+zip': 'epub',
  'application/x-bittorrent': 'torrent',
  'text/plain': 'txt',
  'text/csv': 'csv',
  'audio/mpeg': 'mp3',
  'audio/mp4': 'm4a',
  'audio/aac': 'aac',
  'audio/wav': 'wav',
  'audio/x-wav': 'wav',
  'audio/ogg': 'ogg',
  'audio/flac': 'flac',
  'video/mp4': 'mp4',
  'video/webm': 'webm',
  'video/x-matroska': 'mkv',
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/gif': 'gif',
  'image/webp': 'webp',
};

String extensionForMime(String? mime) {
  final m = (mime ?? '').toLowerCase().split(';').first.trim();
  return _mimeExt[m] ?? '';
}

/// The file name inside a Content-Disposition header (filename*=UTF-8''...%D8... wins over filename="...").
String? fileNameFromDisposition(String? header) {
  if (header == null || header.isEmpty) return null;
  final star = RegExp(r"filename\*\s*=\s*([^']*)'[^']*'([^;]+)", caseSensitive: false).firstMatch(header);
  if (star != null) {
    final raw = star.group(2)!.trim();
    try {
      final enc = star.group(1)!.trim().toLowerCase();
      final bytes = <int>[];
      for (var i = 0; i < raw.length; i++) {
        if (raw[i] == '%' && i + 3 <= raw.length) {
          final v = int.tryParse(raw.substring(i + 1, i + 3), radix: 16);
          if (v != null) {
            bytes.add(v);
            i += 2;
            continue;
          }
        }
        bytes.addAll(utf8.encode(raw[i]));
      }
      final name = (enc == 'iso-8859-1' || enc == 'latin1') ? String.fromCharCodes(bytes) : utf8.decode(bytes, allowMalformed: true);
      if (name.trim().isNotEmpty) return name.trim();
    } catch (_) {}
  }
  final quoted = RegExp(r'filename\s*=\s*"((?:[^"\\]|\\.)*)"', caseSensitive: false).firstMatch(header);
  if (quoted != null && quoted.group(1)!.trim().isNotEmpty) return quoted.group(1)!.replaceAll(r'\"', '"').trim();
  final plain = RegExp(r'filename\s*=\s*([^;]+)', caseSensitive: false).firstMatch(header);
  if (plain != null && plain.group(1)!.trim().isNotEmpty) return plain.group(1)!.trim();
  return null;
}

/// Removes what a file system or the download folder cannot take.
String sanitizeFileName(String name) {
  var n = name.replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001f]'), '_').trim();
  while (n.startsWith('.')) {
    n = n.substring(1);
  }
  if (n.length > 120) {
    final e = extensionOf(n);
    n = e.isEmpty || e.length > 8 ? n.substring(0, 120) : '${n.substring(0, 110)}.$e';
  }
  return n;
}

/// The best name for a download: the header, then the last path segment, then a generic name with the right extension.
String guessFileName({required String url, String? disposition, String? mime}) {
  final fromHeader = fileNameFromDisposition(disposition);
  if (fromHeader != null) {
    final n = sanitizeFileName(fromHeader);
    if (n.isNotEmpty) return _withMimeExt(n, mime);
  }
  final uri = Uri.tryParse(url);
  if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
    final q = uri.queryParameters;
    for (final k in const ['filename', 'file', 'name', 'fn', 'title']) {
      final v = q[k];
      if (v != null && extensionOf(v).isNotEmpty && extensionOf(v).length <= 5) return sanitizeFileName(v);
    }
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segs.isNotEmpty) {
      var last = segs.last;
      try {
        last = Uri.decodeComponent(last);
      } catch (_) {}
      final n = sanitizeFileName(last);
      if (n.isNotEmpty && extensionOf(n).isNotEmpty && extensionOf(n).length <= 8) return n;
      if (n.isNotEmpty && n != 'download' && n != 'uc' && n != 'file') return _withMimeExt(n, mime);
    }
  }
  final e = extensionForMime(mime);
  return 'ملف${e.isEmpty ? '' : '.$e'}';
}

String _withMimeExt(String name, String? mime) {
  if (extensionOf(name).isNotEmpty) return name;
  final e = extensionForMime(mime);
  return e.isEmpty ? name : '$name.$e';
}

/// True when a main-frame navigation to [url] is a file to save (by extension), not a web page.
bool isDownloadableUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return false;
  final path = uri.path.toLowerCase();
  final e = extensionOf(path.split('/').last);
  return e.isNotEmpty && kNavDownloadExt.contains(e);
}

/// Direct-download links of file hosts that carry no file extension (Drive, Dropbox, Mediafire, GitHub, SourceForge).
/// MEGA is not here: it decrypts in the page, so there is no address to fetch.
bool isDirectDownloadPattern(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return false;
  final h = uri.host.toLowerCase();
  final p = uri.path.toLowerCase();
  final q = uri.queryParameters;
  if ((h == 'drive.google.com' || h == 'docs.google.com') && (p == '/uc' || p.startsWith('/uc/')) && (q['export'] == 'download' || q.containsKey('id'))) return true;
  if (h == 'drive.usercontent.google.com' && p.startsWith('/download')) return true;
  if (h == 'usercontent.google.com' && p.startsWith('/download')) return true;
  if (h.endsWith('googleusercontent.com') && p.contains('/download')) return true;
  if ((h == 'dropbox.com' || h.endsWith('.dropbox.com')) && (q['dl'] == '1' || q['raw'] == '1')) return true;
  if (h == 'dl.dropboxusercontent.com' || h.endsWith('.dropboxusercontent.com')) return true;
  if (RegExp(r'^download\d*\.mediafire\.com$').hasMatch(h)) return true;
  if (h == 'github.com' && (p.contains('/releases/download/') || p.contains('/archive/refs/'))) return true;
  if (h == 'release-assets.githubusercontent.com' || h == 'objects.githubusercontent.com') return true;
  if ((h == 'sourceforge.net' || h.endsWith('.sourceforge.net')) && p.endsWith('/download')) return true;
  return false;
}

/// A navigation that should open the "download file" sheet.
bool isFileNavigation(String url) => isDownloadableUrl(url) || isDirectDownloadPattern(url);

/// "12.4 MB", "980 KB"; empty for an unknown size.
String formatFileSize(int? bytes) {
  if (bytes == null || bytes <= 0) return '';
  const u = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = bytes.toDouble();
  var i = 0;
  while (v >= 1024 && i < u.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v >= 100 || i == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(1)} ${u[i]}';
}

/// A "data:" address split into its type and its base64 payload (null when it is not one).
({String mime, String b64})? parseDataUrl(String url) {
  if (!url.startsWith('data:')) return null;
  final comma = url.indexOf(',');
  if (comma < 0) return null;
  final meta = url.substring(5, comma);
  final payload = url.substring(comma + 1);
  final parts = meta.split(';');
  final mime = parts.first.isEmpty ? 'text/plain' : parts.first;
  try {
    if (parts.contains('base64')) {
      final clean = Uri.decodeComponent(payload).replaceAll(RegExp(r'\s'), '');
      base64Decode(base64.normalize(clean));
      return (mime: mime, b64: base64.normalize(clean));
    }
    return (mime: mime, b64: base64Encode(utf8.encode(Uri.decodeComponent(payload))));
  } catch (_) {
    return null;
  }
}

/// Splits base64 text into pieces that each decode on their own (length is a multiple of 4).
List<String> chunkBase64(String b64, {int size = 524288}) {
  final step = size - (size % 4);
  if (b64.length <= step) return [b64];
  return [for (var i = 0; i < b64.length; i += step) b64.substring(i, i + step > b64.length ? b64.length : i + step)];
}

/// One download asked for by a page (a native download event or a navigation to a file).
class WebDownload {
  final String url;
  final String? userAgent, referer, contentDisposition, mimeType;
  final int? contentLength;

  /// Set when the engine holds the download until Dart accepts or rejects it.
  final String? downloadId;
  final String? tabId;
  final String? filename; // name the engine suggests
  const WebDownload({required this.url, this.userAgent, this.referer, this.contentDisposition, this.mimeType, this.contentLength, this.downloadId, this.tabId, this.filename});

  bool get isBlob => url.startsWith('blob:');
  bool get isData => url.startsWith('data:');
  bool get isWeb => url.startsWith('http://') || url.startsWith('https://');

  String get host {
    if (isBlob) return Uri.tryParse(url.substring(5))?.host ?? '';
    return Uri.tryParse(url)?.host ?? '';
  }

  String get suggestedName => (filename != null && filename!.isNotEmpty) ? filename! : guessFileName(url: isWeb ? url : '', disposition: contentDisposition, mime: mimeType);
  FileKind get kind => kindOf(suggestedName, mimeType);

  /// From the native event: url, userAgent, contentDisposition, mimeType, contentLength, referer.
  static WebDownload? fromEvent(Map<dynamic, dynamic> e) {
    final url = e['url'];
    if (url is! String || url.isEmpty) return null;
    String? str(String k) {
      final v = e[k];
      return v is String && v.isNotEmpty ? v : null;
    }

    final len = e['contentLength'] ?? e['size'];
    int? size;
    if (len is num) {
      size = len.toInt();
    } else if (len is String) {
      size = int.tryParse(len);
    }
    return WebDownload(
      url: url,
      userAgent: str('userAgent'),
      referer: str('referer'),
      contentDisposition: str('contentDisposition'),
      mimeType: str('mimeType') ?? str('mime'),
      contentLength: size != null && size > 0 ? size : null,
      downloadId: e['downloadId'] == null ? null : '${e['downloadId']}',
      tabId: e['tabId'] == null ? null : '${e['tabId']}',
      filename: str('filename'),
    );
  }

  /// Streaming playlists are the sniffer's business, not a file to save.
  bool get isStreamManifest {
    final m = (mimeType ?? '').toLowerCase();
    final p = (Uri.tryParse(url)?.path ?? '').toLowerCase();
    return m.contains('mpegurl') || m.contains('dash+xml') || p.endsWith('.m3u8') || p.endsWith('.mpd');
  }
}
