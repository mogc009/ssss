import '../safety/adult_guard.dart';

String? extractMediaLink(String? text) {
  for (final match in RegExp(r'https?://[^\s<>"»،]+',caseSensitive:false).allMatches(text ?? '')) {
    final url = match.group(0)!.replaceFirst(RegExp(r'[.,!?؟؛)\]]+$'), '');
    final uri = Uri.tryParse(url);
    if (uri != null && uri.host.isNotEmpty && uri.userInfo.isEmpty) return url;
  }
  return null;
}

/// Why a pasted text cannot be analysed, written for the person (not for a developer).
class LinkProblem {
  final String title, hint;
  final bool canSearch, canBrowse;
  const LinkProblem(this.title, this.hint, {this.canSearch = false, this.canBrowse = false});
}

class LinkCheck {
  final String? url;
  final LinkProblem? problem;
  const LinkCheck.ok(String this.url) : problem = null;
  const LinkCheck.bad(LinkProblem this.problem, {this.url});
  bool get ok => problem == null;
}

/// Validates what was typed in the link box before any slow analysis starts.
LinkCheck checkLink(String input) {
  final t = input.trim();
  if (t.isEmpty) {
    return const LinkCheck.bad(LinkProblem('الخانة لسه فاضية', 'انسخ رابط الفيديو أو الأغنية والصقه هنا'));
  }
  if (AdultGuard.isAdultQuery(t) || (!t.contains(RegExp(r'\s')) && AdultGuard.isAdultUrl(t))) {
    AdultGuard.warn();
    return const LinkCheck.bad(LinkProblem('ممنوع', 'المحتوى ده محظور في التطبيق بشكل نهائي'));
  }
  var url = extractMediaLink(t);
  // "youtu.be/xyz" typed without https:// is still a perfectly good link.
  if (url == null && !t.contains(RegExp(r'\s')) && RegExp(r'^[\w-]+(\.[\w-]+)*\.[a-zA-Z]{2,}(/.*)?$').hasMatch(t)) {
    url = extractMediaLink('https://$t');
  }
  if (url == null) {
    if (t.toLowerCase().contains('http') || t.toLowerCase().contains('www.')) {
      return const LinkCheck.bad(LinkProblem('الرابط ده ناقص أو مكتوب غلط', 'انسخه تاني بالكامل من زر «مشاركة» ثم «نسخ الرابط»'));
    }
    return const LinkCheck.bad(LinkProblem('ده كلام، مش رابط', 'تحب ندورلك عليه؟ أو الصق رابط يبدأ بـ https', canSearch: true));
  }
  final uri = Uri.parse(url);
  if (!uri.host.contains('.') || uri.host.endsWith('.')) {
    return const LinkCheck.bad(LinkProblem('عنوان الموقع مش صحيح', 'راجع اسم الموقع في الرابط وجرب تاني'));
  }
  if ((uri.path.isEmpty || uri.path == '/') && uri.query.isEmpty) {
    return LinkCheck.bad(
      const LinkProblem('ده رابط الصفحة الرئيسية للموقع', 'افتحه في المتصفح واختار الفيديو اللي عايزه', canBrowse: true),
      url: url,
    );
  }
  return LinkCheck.ok(url);
}

bool _isYoutubeHost(String host) {
  final h = host.toLowerCase();
  return h == 'youtube.com' || h.endsWith('.youtube.com') || h == 'youtu.be';
}

/// True for a YouTube page that is not one video (home, search results, a channel...).
/// Such pages cannot be analysed as a video: analysing them takes minutes and then fails.
bool isYoutubeBrowsePage(String url) {
  final u = Uri.tryParse(url);
  if (u == null || !_isYoutubeHost(u.host) || u.host.toLowerCase() == 'youtu.be') return false;
  final p = u.path;
  if (p == '/watch') return !(u.queryParameters['v'] ?? '').isNotEmpty;
  if (p.startsWith('/shorts/') || p.startsWith('/live/') || p.startsWith('/embed/')) return false;
  if (p == '/playlist') return false; // a playlist is handled as a playlist
  return true;
}

/// Cleans a page address before analysis: the mobile / music hosts become the standard one and
/// tracking parameters are dropped, so the same video always maps to the same link (and cache entry).
String cleanMediaUrl(String url) {
  final u = Uri.tryParse(url);
  if (u == null || !_isYoutubeHost(u.host)) return url;
  final host = u.host.toLowerCase();
  if (host == 'youtu.be') {
    final id = u.pathSegments.isEmpty ? '' : u.pathSegments.first;
    return id.isEmpty ? url : 'https://www.youtube.com/watch?v=$id';
  }
  final v = u.queryParameters['v'];
  final list = u.queryParameters['list'];
  if (u.path == '/watch' && v != null && v.isNotEmpty) {
    return 'https://www.youtube.com/watch?v=$v${list != null && list.isNotEmpty ? '&list=$list' : ''}';
  }
  if (u.path == '/playlist' && list != null && list.isNotEmpty) return 'https://www.youtube.com/playlist?list=$list';
  if (host != 'www.youtube.com') return u.replace(host: 'www.youtube.com').toString();
  return url;
}
