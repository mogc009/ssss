import 'dart:convert';
import 'sniffer.dart';

/// Where "open my Google account" goes: signed in, the chooser shows the account with one tap.
const String kGoogleAccountUrl = 'https://accounts.google.com/AccountChooser?continue=https%3A%2F%2Fmyaccount.google.com%2F';

/// Google sign-in for YouTube: lands on m.youtube.com when it is done.
const String kYoutubeLoginUrl = 'https://accounts.google.com/ServiceLogin?service=youtube&hl=ar&continue=https%3A%2F%2Fm.youtube.com%2F';

/// What the address bar means: an address (with or without the scheme) or a Google search.
/// Only http and https are opened; any other scheme is searched for as text.
Uri parseBrowserInput(String input) {
  final t = input.trim();
  Uri? uri;
  if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(t)) {
    uri = Uri.tryParse(t);
    if (uri != null && uri.scheme != 'http' && uri.scheme != 'https') uri = null;
  } else if (!t.contains(' ') && t.contains('.')) {
    uri = Uri.tryParse('https://$t');
  }
  if (uri != null && uri.host.isEmpty) uri = null;
  return uri ?? Uri.https('www.google.com', '/search', {'q': t});
}

/// A page script message: the engine delivers a JSON text or an already decoded map.
Map<String, dynamic>? decodePageData(Object? data) {
  if (data is Map) return {for (final e in data.entries) '${e.key}': e.value};
  if (data is String) return decodeBridgeMessage(data);
  return null;
}

final _ttCanonical = RegExp(r'^https://(www\.)?tiktok\.com/@[^/?#\s]+/video/\d+$');

/// The video address the TikTok button sent, only when it is a real TikTok video link.
String? tiktokVideoUrl(Object? data) {
  final m = decodePageData(data);
  final u = m?['url'];
  if (u is! String) return null;
  final clean = u.split('?').first.split('#').first;
  return _ttCanonical.hasMatch(clean) ? clean : null;
}

/// A media file the engine saw on the network, as an entry for the detected-media sheet.
/// Streaming segments and junk are dropped; the kind comes from the mime type.
SniffedMedia? sniffedFromEvent(Map<String, dynamic> e) {
  final url = e['url'];
  if (url is! String || url.length > 4000) return null;
  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http') || uri.host.isEmpty) return null;
  final c = classifyUrl(url);
  if (c == SniffClass.junk || c == SniffClass.segment) return null;
  final mime = (e['mime'] is String ? e['mime'] as String : '').toLowerCase();
  var kind = mime.startsWith('audio/') ? 'a' : (mime.startsWith('image/') ? 'i' : 'v');
  if (mime.isEmpty) {
    // The page scanner gives no mime type: tell the kind from the file extension.
    final ext = SniffedMedia(url, 'v').extension;
    if (const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'avif'}.contains(ext)) kind = 'i';
    if (const {'mp3', 'm4a', 'aac', 'ogg', 'opus', 'wav', 'flac'}.contains(ext)) kind = 'a';
  }
  return SniffedMedia(url, kind);
}

/// True once a Google sign-in ended on a YouTube page.
bool isYoutubeSignedInUrl(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return false;
  final h = u.host.toLowerCase();
  return h == 'youtube.com' || h.endsWith('.youtube.com');
}

/// A saved image name: keeps a known image extension, otherwise adds .jpg.
String imageFileName(String url, [String? mime]) {
  final seg = Uri.tryParse(url)?.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? '';
  final clean = seg.replaceAll(RegExp(r'[^\w.\-]+'), '_');
  final dot = clean.lastIndexOf('.');
  final ext = dot < 0 ? '' : clean.substring(dot + 1).toLowerCase();
  const known = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'avif', 'heic'};
  if (clean.isNotEmpty && known.contains(ext)) return clean;
  final m = (mime ?? '').toLowerCase();
  final add = m.contains('png') ? 'png' : (m.contains('webp') ? 'webp' : (m.contains('gif') ? 'gif' : 'jpg'));
  final base = clean.isEmpty ? 'image' : (dot > 0 ? clean.substring(0, dot) : clean);
  return '$base.$add';
}

/// Decodes the text a script returned from the page (a quoted JSON string or plain text).
String decodeEvalString(String? raw) {
  if (raw == null) return '';
  var s = raw.trim();
  if (s.startsWith('"')) {
    try {
      final d = jsonDecode(s);
      if (d is String) s = d;
    } catch (_) {}
  }
  return s == 'null' || s == 'undefined' ? '' : s;
}

/// True when a Cookie header holds a Google session (the SID cookies exist only after sign-in).
bool isSignedInCookieHeader(String header) {
  final names = header.split(';').map((p) => p.split('=').first.trim()).toSet();
  return names.contains('SID') || names.contains('__Secure-3PSID') || names.contains('SAPISID');
}
