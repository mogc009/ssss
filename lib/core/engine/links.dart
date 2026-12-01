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
