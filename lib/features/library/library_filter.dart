import '../downloads/downloads_provider.dart';

enum LibraryOrder { newest, oldest, title, largest }

const _variants = {
  'أ': 'ا',
  'إ': 'ا',
  'آ': 'ا',
  'ٱ': 'ا',
  'ى': 'ي',
  'ی': 'ي',
  'ک': 'ك',
  '٠': '0',
  '١': '1',
  '٢': '2',
  '٣': '3',
  '٤': '4',
  '٥': '5',
  '٦': '6',
  '٧': '7',
  '٨': '8',
  '٩': '9',
  '۰': '0',
  '۱': '1',
  '۲': '2',
  '۳': '3',
  '۴': '4',
  '۵': '5',
  '۶': '6',
  '۷': '7',
  '۸': '8',
  '۹': '9',
};
final _variantsPattern = RegExp('[${_variants.keys.join()}]');
final _diacritics = RegExp(r'[\u0640\u064b-\u065f\u0670]');
final _separators = RegExp(r'[\s._\-·]+');
final _searchCache = Expando<String>();
final _titleCache = Expando<String>();

/// Keeps common Arabic spelling/keyboard variants, Arabic digits and filename separators searchable.
String normalizeLibrarySearch(String value) => value
    .toLowerCase()
    .replaceAll(_diacritics, '')
    .replaceAllMapped(_variantsPattern, (m) => _variants[m[0]]!)
    .replaceAll(_separators, ' ')
    .trim();

bool isLibraryMedia(DownloadItem item) =>
    !item.isFile &&
    item.status == DlStatus.done &&
    (item.path?.isNotEmpty ?? false);

String _mediaLeaf(String? path) {
  if (path == null || path.isEmpty) return '';
  if (path.startsWith('/')) return path.split('/').last;
  final parsed = Uri.tryParse(path);
  if (parsed?.scheme == 'content')
    return ''; // URI path points to an Android ID, not the actual filename.
  final parts = parsed?.pathSegments;
  if (parts != null && parts.isNotEmpty) return parts.last;
  return path.split('/').last;
}

extension LibraryMediaInfo on DownloadItem {
  String get _searchText => _searchCache[this] ??= normalizeLibrarySearch(
    [
      title,
      name,
      group,
      label,
      _mediaLeaf(path),
      Uri.tryParse(url)?.host ?? '',
      mime,
      audio ? 'صوت موسيقى audio' : 'فيديو video',
    ].join(' '),
  );
  String get _normalizedTitle =>
      _titleCache[this] ??= normalizeLibrarySearch(title);
}

/// [tab] uses the library's 0=all, 1=video, 2=audio tabs. The history tab has its own source.
List<DownloadItem> filterLibraryMedia(
  List<DownloadItem> all, {
  required int tab,
  required LibraryOrder order,
  required String query,
  Set<String>? matchingPaths,
}) {
  final terms = normalizeLibrarySearch(
    query,
  ).split(' ').where((word) => word.isNotEmpty).toList();
  final items = all.where((item) {
    if (!isLibraryMedia(item)) return false;
    if (tab == 1 && item.audio || tab == 2 && !item.audio) return false;
    if (matchingPaths != null && !matchingPaths.contains(item.path))
      return false;
    if (terms.isEmpty) return true;
    final haystack = item._searchText;
    return terms.every(haystack.contains);
  }).toList();
  items.sort((a, b) {
    final compared = switch (order) {
      LibraryOrder.newest => b.createdAt.compareTo(a.createdAt),
      LibraryOrder.oldest => a.createdAt.compareTo(b.createdAt),
      LibraryOrder.title => a._normalizedTitle.compareTo(b._normalizedTitle),
      LibraryOrder.largest => b.bytes.compareTo(a.bytes),
    };
    return compared == 0 ? a.id.compareTo(b.id) : compared;
  });
  return items;
}
