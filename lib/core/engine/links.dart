String? extractMediaLink(String? text) {
  for (final match in RegExp(r'https?://[^\s<>"»،]+',caseSensitive:false).allMatches(text ?? '')) {
    final url = match.group(0)!.replaceFirst(RegExp(r'[.,!?؟؛)\]]+$'), '');
    final uri = Uri.tryParse(url);
    if (uri != null && uri.host.isNotEmpty && uri.userInfo.isEmpty) return url;
  }
  return null;
}
