import 'dart:convert';

/// File names and share-link rules for direct downloads. The download itself runs natively
/// (android_overrides/FileSaver.kt has the same rules); this copy names rows instantly and is unit tested.
class FileNames {
  FileNames._();

  static const _mime = {
    'apk': 'application/vnd.android.package-archive',
    'rar': 'application/vnd.rar',
    '7z': 'application/x-7z-compressed',
    'zip': 'application/zip',
    'pdf': 'application/pdf',
    'epub': 'application/epub+zip',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'txt': 'text/plain',
    'csv': 'text/csv',
    'json': 'application/json',
    'mp3': 'audio/mpeg',
    'mp4': 'video/mp4',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'gif': 'image/gif',
    'webp': 'image/webp',
  };

  /// RFC 6266 / 5987: `filename*=UTF-8''%D8%..` wins over `filename="..."`. Null when the header names no file.
  static String? fromDisposition(String? header) {
    if (header == null || header.trim().isEmpty) return null;
    final star = RegExp(r'filename\*\s*=\s*([^;]+)', caseSensitive: false).firstMatch(header)?.group(1)?.trim();
    if (star != null) {
      final unquoted = star.length >= 2 && star.startsWith('"') && star.endsWith('"') ? star.substring(1, star.length - 1) : star;
      final m = RegExp(r"^([A-Za-z0-9._-]+)'[^']*'(.*)$").firstMatch(unquoted);
      if (m != null) {
        final decoded = _percentDecode(m.group(2)!, m.group(1)!);
        if (decoded != null && decoded.trim().isNotEmpty) {
          final c = clean(decoded);
          if (c.isNotEmpty) return c;
        }
      }
    }
    final quoted = RegExp(r'filename\s*=\s*"((?:[^"\\]|\\.)*)"', caseSensitive: false).firstMatch(header)?.group(1);
    final plain = RegExp(r'filename\s*=\s*([^;"]+)', caseSensitive: false).firstMatch(header)?.group(1)?.trim();
    var raw = quoted != null ? quoted.replaceAllMapped(RegExp(r'\\(["\\])'), (m) => m.group(1)!) : plain;
    if (raw == null) return null;
    if (RegExp(r'%[0-9A-Fa-f]{2}').hasMatch(raw)) raw = _percentDecode(raw, 'utf-8') ?? raw;
    final c = clean(_fixLatin1(raw));
    return c.isEmpty ? null : c;
  }

  static String? _percentDecode(String s, String charset) {
    final bytes = <int>[];
    final text = s.replaceAll('+', '%2B');
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (ch == '%' && i + 2 < text.length && RegExp(r'^[0-9A-Fa-f]{2}$').hasMatch(text.substring(i + 1, i + 3))) {
        bytes.add(int.parse(text.substring(i + 1, i + 3), radix: 16));
        i += 2;
      } else {
        bytes.addAll(utf8.encode(ch));
      }
    }
    try {
      final cs = charset.toLowerCase();
      if (cs == 'iso-8859-1' || cs == 'latin1') return latin1.decode(bytes);
      return utf8.decode(bytes);
    } on FormatException {
      return null;
    }
  }

  /// Servers often send UTF-8 bytes that were read as Latin-1: undo that when the result is valid UTF-8.
  static String _fixLatin1(String s) {
    if (s.codeUnits.every((c) => c < 0x80) || s.codeUnits.any((c) => c > 0xFF)) return s;
    try {
      return utf8.decode(latin1.encode(s));
    } on FormatException {
      return s;
    }
  }

  /// Last path segment of an address, or a name carried in the query (?filename=...). Empty when nothing sensible is there.
  static String fromUrl(String url) {
    final u = Uri.tryParse(url.trim());
    if (u == null) return '';
    Map<String, List<String>> query;
    try {
      query = u.queryParametersAll;
    } catch (_) {
      query = const {};
    }
    for (final key in const ['filename', 'file_name', 'fname', 'file', 'name']) {
      for (final e in query.entries) {
        if (e.key.toLowerCase() != key || e.value.isEmpty) continue;
        final v = e.value.first;
        if (v.contains('.') && !v.startsWith('http')) return clean(v);
      }
    }
    final segs = u.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segs.isEmpty) return '';
    return clean(segs.last);
  }

  static String clean(String raw) {
    var n = raw.split('/').last.split(r'\').last;
    n = n.replaceAll(RegExp(r'[\u0000-\u001F\u007F<>:"|?*]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    n = n.replaceAll(RegExp(r'^\.+|\.+$'), '').trim();
    if (n.length > 120) {
      final dot = n.lastIndexOf('.');
      final ext = dot >= 0 ? n.substring(dot + 1) : '';
      n = ext.isNotEmpty && ext.length <= 8 ? '${n.substring(0, 110).replaceAll(RegExp(r'[. ]+$'), '')}.$ext' : n.substring(0, 120);
    }
    return n;
  }

  /// Lower-case extension without the dot, or '' when the name has none.
  static String extOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0) return '';
    final e = name.substring(dot + 1);
    return e.isNotEmpty && e.length <= 8 && RegExp(r'^[A-Za-z0-9]+$').hasMatch(e) ? e.toLowerCase() : '';
  }

  /// Short label shown on the row: PDF, ZIP, APK...
  static String labelFor(String name) {
    final e = extOf(name);
    return e.isEmpty ? 'ملف' : e.toUpperCase();
  }

  static String mimeFor(String name) => _mime[extOf(name)] ?? 'application/octet-stream';

  /// Adds the extension the mime type implies when the name has none.
  static String ensureExt(String name, String mime) {
    if (extOf(name).isNotEmpty) return name;
    final m = mime.split(';').first.trim().toLowerCase();
    for (final e in _mime.entries) {
      if (e.value == m) return '${name.replaceAll(RegExp(r'\.+$'), '')}.${e.key}';
    }
    return name;
  }
}

/// Google Drive, Dropbox and MediaFire share links: the direct address and the "can't scan for viruses" page.
class DriveLink {
  DriveLink._();

  static final _fileId = RegExp(r'drive\.google\.com/(?:file/d/|open\?id=|uc\?(?:[^#]*&)?id=)([A-Za-z0-9_-]{10,})');

  static String normalize(String url) {
    final u = url.trim();
    final host = Uri.tryParse(u)?.host.toLowerCase() ?? '';
    if (host.isEmpty) return u;
    if (host == 'drive.google.com' && !u.contains('confirm=')) {
      final m = _fileId.firstMatch(u);
      if (m != null) return 'https://drive.usercontent.google.com/download?id=${m.group(1)}&export=download&confirm=t';
    }
    if (host.endsWith('dropbox.com') && !RegExp(r'[?&]dl=1').hasMatch(u) && !host.startsWith('dl.')) {
      if (RegExp(r'[?&]dl=0').hasMatch(u)) return u.replaceAllMapped(RegExp(r'([?&])dl=0'), (m) => '${m.group(1)}dl=1');
      return u.contains('?') ? '$u&dl=1' : '$u?dl=1';
    }
    return u;
  }

  static String? _attr(String tag, String name) {
    final m = RegExp('\\b$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')', caseSensitive: false).firstMatch(tag);
    if (m == null) return null;
    final v = m.group(1) ?? m.group(2) ?? '';
    return _unescape(v);
  }

  static String _unescape(String s) =>
      s.replaceAll('&amp;', '&').replaceAll('&quot;', '"').replaceAll('&#39;', "'").replaceAll('&lt;', '<').replaceAll('&gt;', '>');

  /// The address that really starts the download, found in the warning page the host serves instead of the file.
  static String? parseConfirm(String html, String baseUrl) {
    final tag = RegExp(r'''<form[^>]*id=["']download-form["'][^>]*>''', caseSensitive: false).firstMatch(html);
    if (tag != null) {
      final body = html.substring(tag.end).split('</form>').first;
      final action = _attr(tag.group(0)!, 'action') ?? baseUrl;
      final params = <MapEntry<String, String>>[];
      for (final input in RegExp(r'<input[^>]*>', caseSensitive: false).allMatches(body)) {
        final name = _attr(input.group(0)!, 'name');
        if (name == null) continue;
        params.add(MapEntry(name, _attr(input.group(0)!, 'value') ?? ''));
      }
      if (params.isNotEmpty) {
        final target = Uri.parse(baseUrl).resolve(action).toString();
        final query = params.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&');
        return '$target${target.contains('?') ? '&' : '?'}$query';
      }
    }
    final old = RegExp(r'''href=["'](/uc\?export=download[^"']+)["']''').firstMatch(html);
    if (old != null) return Uri.parse(baseUrl).resolve(_unescape(old.group(1)!)).toString();
    final mf = RegExp(r'''href=["'](https?://download[0-9]*\.mediafire\.com/[^"']+)["']''').firstMatch(html);
    if (mf != null) return _unescape(mf.group(1)!);
    return null;
  }
}
