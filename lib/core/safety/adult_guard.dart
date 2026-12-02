/// Permanent, non-optional protection: adult/pornographic sites, searches and downloads are blocked
/// everywhere in the app. Pure logic (no UI): the warning sheet lives in adult_warning.dart and is
/// attached through [AdultGuard.onBlock] at start-up.
library;

import 'gambling_data.dart';

/// Thrown by the engine layer when a request is refused because the content is adult.
class AdultBlockedException implements Exception {
  const AdultBlockedException();
  @override
  String toString() => 'ممنوع: المحتوى ده محظور في التطبيق';
}

/// Why the last block happened, so the warning sheet can speak about the right thing.
enum BlockKind { adult, gambling }

class AdultGuard {
  AdultGuard._();

  /// Set whenever a check returns true; read by the warning sheet.
  static BlockKind lastKind = BlockKind.adult;

  /// Set at start-up to show the warning sheet.
  static void Function()? onBlock;
  static DateTime _lastWarn = DateTime.fromMillisecondsSinceEpoch(0);

  /// Shows the warning (at most once every 3 seconds, so layered checks do not stack sheets).
  static void warn() {
    final now = DateTime.now();
    if (now.difference(_lastWarn) < const Duration(seconds: 3)) return;
    _lastWarn = now;
    onBlock?.call();
  }

  // ------------------------------------------------------------------ data for the in-page shield

  static List<String> get domainList => [..._domains, ...GamblingData.domains];
  static List<String> get hostStemList => _hostStems;
  static List<String> get tldList => _tlds.toList(growable: false);

  // ------------------------------------------------------------------ URLs

  static final Map<String, bool> _urlCache = <String, bool>{};
  static final Map<String, BlockKind> _kindCache = <String, BlockKind>{};

  /// True when the address belongs to an adult site, or its path/query is clearly adult.
  static bool isAdultUrl(String url) {
    final u = url.trim();
    if (u.isEmpty) return false;
    final hit = _urlCache[u];
    if (hit != null) {
      if (hit) lastKind = _kindCache[u] ?? BlockKind.adult;
      return hit;
    }
    final r = _isAdultUrl(u);
    if (_urlCache.length > 400) {
      final k = _urlCache.keys.first;
      _urlCache.remove(k);
      _kindCache.remove(k);
    }
    _urlCache[u] = r;
    if (r) _kindCache[u] = lastKind;
    return r;
  }

  static bool _isAdultUrl(String raw) {
    Uri? uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) uri = Uri.tryParse('https://$raw');
    if (uri == null || uri.host.isEmpty) return false;
    final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^www\d*\.'), '');
    if (GamblingData.isGamblingHost(host)) {
      lastKind = BlockKind.gambling;
      return true;
    }
    if (isAdultHost(host)) {
      lastKind = BlockKind.adult;
      return true;
    }
    // A search or aggregator page for adult words (google.com/search?q=porn ...).
    for (final k in _queryKeys) {
      final v = uri.queryParameters[k];
      if (v != null && v.isNotEmpty && isAdultQuery(v)) return true; // sets lastKind
    }
    // Strong words in the path (never the loose ones, so Wikipedia pages about health still work).
    final path = Uri.decodeComponent(uri.path.toLowerCase());
    if (path.length > 1) {
      for (final t in path.split(RegExp(r'[/\-_.+ ]+'))) {
        if (t.isNotEmpty && _pathStrong.contains(t)) return true;
      }
    }
    return false;
  }

  static const _queryKeys = <String>['q', 'query', 'search', 'search_query', 's', 'k', 'keyword', 'keywords', 'text', 'wd', 'p', 'term', 'w'];

  /// Host-only check (suffix match on known domains, TLDs, and hostname keywords).
  static bool isAdultHost(String host) {
    final h = host.toLowerCase();
    if (h.isEmpty) return false;
    final parts = h.split('.');
    // suffix match: a.b.c -> a.b.c, b.c, c
    for (var i = 0; i < parts.length - 1; i++) {
      if (_domains.contains(parts.sublist(i).join('.'))) return true;
    }
    final tld = parts.last;
    if (_tlds.contains(tld)) return true;
    // keywords inside the registrable part and subdomains
    for (var i = 0; i < parts.length - 1; i++) {
      if (_hostLabelAdult(parts[i])) return true;
    }
    return false;
  }

  static bool _hostLabelAdult(String label) {
    if (label.length < 3) return false;
    if (_hostSafe.contains(label)) return false;
    for (final k in _hostStems) {
      if (label.contains(k)) return true;
    }
    // 'sex' only as its own word or with typical adult companions (never essex/sussex/sexton).
    final tokens = label.split(RegExp(r'[-_]'));
    for (final t in tokens) {
      if (_hostSexTokens.contains(t)) return true;
    }
    return _hostSexJoined.hasMatch(label);
  }

  // ------------------------------------------------------------------ queries and text

  /// True for a search phrase asking for adult content (Latin or Arabic, with common obfuscations).
  static bool isAdultQuery(String q) {
    final s = q.trim();
    if (s.isEmpty) return false;
    if (extractUrlIsAdult(s)) return true;
    if (GamblingData.isGamblingQuery(s)) {
      lastKind = BlockKind.gambling;
      return true;
    }
    final adult = _matchWords(s, strict: false);
    if (adult) lastKind = BlockKind.adult;
    return adult;
  }

  /// True when a title/uploader/description of a result is clearly adult (used to drop results).
  static bool isAdultText(String? text) {
    final s = text?.trim() ?? '';
    if (s.isEmpty) return false;
    return _matchWords(s, strict: true);
  }

  /// True for a pasted text that contains an adult link.
  static bool extractUrlIsAdult(String s) {
    for (final m in _urlRe.allMatches(s)) {
      if (isAdultUrl(m.group(0)!)) return true;
    }
    return false;
  }

  static final _urlRe = RegExp(r'https?://[^\s<>"]+', caseSensitive: false);

  static bool isAdultResult({String? title, String? uploader, String? url}) {
    if (url != null && url.isNotEmpty && isAdultUrl(url)) return true;
    return isAdultText('${title ?? ''} ${uploader ?? ''}');
  }

  /// Metadata returned by yt-dlp: extractor name, age limit, categories and tags.
  static bool isAdultInfo(Map<String, dynamic> j) {
    final ex = '${j['extractor_key'] ?? j['extractor'] ?? ''}'.toLowerCase();
    if (ex.isNotEmpty && _extractorRe.hasMatch(ex)) return true;
    for (final k in const ['webpage_url', 'original_url']) {
      final u = j[k]?.toString();
      if (u != null && u.startsWith('http') && isAdultUrl(u)) return true;
    }
    final text = StringBuffer('${j['title'] ?? ''} ${j['uploader'] ?? ''} ${j['channel'] ?? ''}');
    for (final k in const ['categories', 'tags']) {
      final v = j[k];
      if (v is List) {
        for (final e in v) {
          text.write(' $e');
        }
      }
    }
    final t = text.toString();
    if (isAdultText(t)) return true;
    final age = (j['age_limit'] as num?)?.toInt() ?? 0;
    // Age-restricted AND carrying an adult word anywhere in the loose check.
    if (age >= 18 && _matchWords(t, strict: false)) return true;
    return false;
  }

  static final _extractorRe = RegExp(
      r'porn|xxx|hentai|xhamster|xvideos|xnxx|redtube|youporn|tube8|spankbang|eporner|beeg|tnaflix|motherless|xtube|sexu|thisav|nuvid|slutload|drtuber|keezmovies|extremetube|fux|hclips|txxx|upornia|vporn|camwhores|chaturbate|stripchat|cam4|bongacams|myfreecams|onlyfans|fansly|rule34|e-?hentai|nhentai|erome|fapello|pornhd|hdporn|sunporno|pornone|empflix|manyvids|clips4sale|pornbox|tubegalore|brazzers|bangbros|realitykings|naughtyamerica|playboy|xtapes|xhand|xmovies|javhd|jav|18\+|adult|nsfw');

  // ---------------------------------------------------------------- normalisation + matching

  static final _diacritics = RegExp('[ً-ٰٟـۖ-ۭ]');
  static final _arabicLetters = <String, String>{
    'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ٱ': 'ا', 'ة': 'ه', 'ى': 'ي', 'ئ': 'ي', 'ؤ': 'و', 'گ': 'ك', 'ک': 'ك', 'ی': 'ي', 'ڤ': 'ف', 'پ': 'ب',
  };
  static const _leet = <String, String>{'0': 'o', '1': 'i', '3': 'e', '4': 'a', '5': 's', '7': 't', '@': 'a', r'$': 's', '!': 'i', '*': ''};
  static final _spaced = RegExp(r'(?<![a-z0-9])(?:[a-z][\s.\-_*]){2,}[a-z](?![a-z0-9])');
  static final _split = RegExp(r'[^a-z0-9ء-ي]+');

  static final Map<String, bool> _textCache = <String, bool>{};

  static bool _matchWords(String input, {required bool strict}) {
    final key = '${strict ? 1 : 0}|$input';
    final c = _textCache[key];
    if (c != null) return c;
    final r = _matchWordsUncached(input, strict);
    if (_textCache.length > 600) _textCache.remove(_textCache.keys.first);
    _textCache[key] = r;
    return r;
  }

  static bool _matchWordsUncached(String input, bool strict) {
    var s = input.toLowerCase().replaceAll(_diacritics, '');
    final sb = StringBuffer();
    for (final ch in s.split('')) {
      sb.write(_arabicLetters[ch] ?? ch);
    }
    s = sb.toString();
    final variants = <String>{s};
    // leetspeak only when digits/symbols sit inside a word (s3x, p0rn), so plain numbers are left alone
    final leet = StringBuffer();
    final chars = s.split('');
    for (var i = 0; i < chars.length; i++) {
      final ch = chars[i];
      final m = _leet[ch];
      final prevL = i > 0 && RegExp('[a-z]').hasMatch(chars[i - 1]);
      final nextL = i + 1 < chars.length && RegExp('[a-z]').hasMatch(chars[i + 1]);
      if (m != null && (prevL || nextL) && !(ch == '!' && !prevL)) {
        leet.write(m);
      } else {
        leet.write(ch);
      }
    }
    variants.add(leet.toString());
    // "p o r n" / "p.o.r.n"
    for (final v in List<String>.from(variants)) {
      final joined = v.replaceAllMapped(_spaced, (m) => m.group(0)!.replaceAll(RegExp(r'[\s.\-_*]'), ''));
      if (joined != v) variants.add(joined);
    }
    // letters stretched ("pornnnn", "سكسسسس"): collapse runs of 3+ to one, keep 'xxx'
    for (final v in List<String>.from(variants)) {
      final collapsed = v.replaceAllMapped(RegExp(r'(.)\1{2,}'), (m) => m.group(1) == 'x' ? 'xxx' : m.group(1)!);
      if (collapsed != v) variants.add(collapsed);
    }
    for (final v in variants) {
      final tokens = v.split(_split).where((t) => t.isNotEmpty).toList();
      if (tokens.isEmpty) continue;
      if (_tokensAdult(tokens, strict)) return true;
      if (!strict && _phraseAdult(v)) return true;
    }
    return false;
  }

  static bool _tokensAdult(List<String> tokens, bool strict) {
    final stems = strict ? _latinStemsStrict : _latinStems;
    final exact = strict ? _latinExactStrict : _latinExact;
    final lower = tokens.join(' ');
    // benign phrases that contain a flagged word
    if (!strict) {
      for (final p in _benign) {
        if (lower.contains(p)) {
          return _tokensAdultSkipping(tokens, p);
        }
      }
    }
    for (final t in tokens) {
      if (_isArabic(t)) {
        if (_arabicAdult(t)) return true;
        continue;
      }
      if (exact.contains(t)) return true;
      for (final st in stems) {
        if (t.startsWith(st)) return true;
      }
    }
    return false;
  }

  static bool _tokensAdultSkipping(List<String> tokens, String benignPhrase) {
    final skip = benignPhrase.split(' ').toSet();
    final rest = tokens.where((t) => !skip.contains(t)).toList();
    return rest.isNotEmpty && _tokensAdult(rest, false);
  }

  static bool _phraseAdult(String v) {
    final spaced = v.split(_split).where((t) => t.isNotEmpty).join(' ');
    for (final p in _phrases) {
      if (spaced.contains(p)) return true;
    }
    return false;
  }

  static bool _isArabic(String t) => RegExp('[ء-ي]').hasMatch(t);

  static bool _arabicAdult(String token) {
    if (_arExact.contains(token)) return true;
    // one-letter or "ال" prefixes: والسكس، بالنيك، السكس
    for (final pre in const ['ال', 'و', 'ب', 'ل', 'ف', 'ك', 'وال', 'بال', 'لل', 'فال', 'كال']) {
      final base = token.startsWith(pre) ? token.substring(pre.length) : '';
      if (base.length >= 3 && _arExact.contains(base)) return true;
    }
    for (final st in _arStems) {
      if (token.startsWith(st)) return true;
    }
    return false;
  }

  // -------------------------------------------------------------------------- word lists

  // Latin tokens that are adult by themselves.
  static const _latinExact = <String>{
    'sex', 'sexy', 'sexo', 'sexe', 'sexx', 'sexxx', 'sexcam', 'sexvideo', 'sexvideos', 'sexvid', 'sexchat', 'sextape', 'sexting',
    'nude', 'nudes', 'naked', 'nudity', 'topless', 'nsfw', 'xxx', 'xxxx', 'porn', 'porno', 'pornos', 'pornstar', 'pornstars',
    'anal', 'milf', 'milfs', 'dildo', 'dildos', 'boobs', 'tits', 'titties', 'cock', 'cocks', 'pussy', 'pussies', 'cumshot',
    'cumshots', 'creampie', 'gangbang', 'bukkake', 'handjob', 'blowjob', 'blowjobs', 'rimjob', 'deepthroat', 'threesome', 'orgy',
    'bdsm', 'fetish', 'hentai', 'ecchi', 'camgirl', 'camgirls', 'camwhore', 'onlyfans', 'fansly', 'incest', 'lesbo', 'shemale',
    'tranny', 'slut', 'sluts', 'whore', 'whores', 'orgasm', 'orgasms', 'masturbate', 'masturbation', 'masturbating',
    'erotic', 'erotica', 'stripper', 'strippers', 'striptease', 'camsex', 'livesex', 
    'horny', '18plus', 'rule34', 'jav', 
  };

  // Latin tokens flagged when they only START with these (safe stems: nothing common starts with them).
  static const _latinStems = <String>[
    'porn', 'xvideo', 'xnxx', 'xhamster', 'redtube', 'youporn', 'pornhub', 'hentai', 'masturbat', 'blowjob', 'handjob', 'cumshot',
    'nsfw', 'bdsm', 'camgirl', 'onlyfans', 'gangbang', 'creampie', 'erotic', 'nudist', 'nudism',
    'sexcam', 'sexvid', 'sexchat', 'sexmovie', 'sexfilm', 'sexstor', 'sextube', 'spankbang', 'brazzers', 'bangbros',
    'chaturbate', 'stripchat', 'bongacams', 'livejasmin', 'xxxx',
  ];

  // Stricter set used on titles/uploaders: avoids "Naked Gun", "Sex Education", names, sports.
  static const _latinExactStrict = <String>{
    'porn', 'porno', 'pornos', 'pornstar', 'pornstars', 'xxx', 'xxxx', 'nsfw', 'hentai', 'blowjob', 'blowjobs', 'handjob', 'cumshot',
    'creampie', 'gangbang', 'bukkake', 'deepthroat', 'milf', 'milfs', 'camgirl', 'camgirls', 'onlyfans', 'fansly', 'shemale',
    'masturbation', 'masturbate', 'masturbating', 'sexcam', 'sextape', 'camsex', 'livesex', 'dildo', 'dildos', 'rule34', 'bdsm',
    'orgasm', 'orgasms', 'nudes', 'strippers', 'striptease', 'sexvideo', 'sexvideos', 'sexvid', 'sexchat',
  };

  static const _latinStemsStrict = <String>[
    'porn', 'xvideo', 'xnxx', 'xhamster', 'redtube', 'youporn', 'pornhub', 'hentai', 'masturbat', 'blowjob', 'handjob', 'cumshot',
    'nsfw', 'camgirl', 'onlyfans', 'gangbang', 'creampie', 'spankbang', 'brazzers', 'bangbros', 'chaturbate', 'stripchat',
    'bongacams', 'livejasmin',
  ];

  // Multi-word phrases (checked on the normalised text, loose mode only).
  static const _phrases = <String>[
    'sex video', 'sex videos', 'sex movie', 'sex movies', 'sex film', 'sex films', 'sex scene', 'sex scenes', 'sex tape', 'adult video',
    'adult videos', 'adult movie', 'adult movies', 'adult film', 'adult content', 'adult site', 'adult sites', 'hot girls', 'hot girl',
    'naked girls', 'naked girl', 'naked women', 'nude girls', 'nude women', 'nude model', 'strip club', 'live cam', 'cam girl',
    'cam girls', 'free sex', 'hardcore sex', 'sex chat', 'sex stories', 'sex story', 'sex toys', 'xxx video', 'xxx videos', 'leaked nudes',
    'onlyfans leak', 'onlyfans leaks', 'blue film', 'blue films', 'bf video', 'desi sex', 'arab sex', 'arabic sex', 'sex arab',
    'افلام سكس', 'فيديو سكس', 'فيديوهات سكس', 'مقاطع سكس', 'افلام اباحيه', 'افلام للكبار', 'محتوي للكبار', 'محتوي اباحي', 'صور عاريه',
    'بنات عاريات', 'نساء عاريات', 'جنس عنيف', 'قصص جنس', 'قصص سكس', 'فيديو جنس', 'افلام جنس',
  ];

  // Harmless phrases that contain a flagged word (loose check only).
  static const _benign = <String>['sex and the city', 'sex education', 'sex ed', 'sex discrimination', 'sex offender', 'sex trafficking'];

  // Arabic tokens (already normalised: ا for أإآ, ه for ة, ي for ى).
  static const _arExact = <String>{
    'سكس', 'سكسي', 'سكسيه', 'سيكس', 'نيك', 'ينيك', 'نيكه', 'نياكه', 'نيكني', 'نيكها', 'نيكو', 'بورن', 'بورنو', 'بورنوغرافي', 'بورنوجرافي',
    'اباحي', 'اباحيه', 'اباحيات', 'اباحيين', 'اباحية', 'عاري', 'عاريه', 'عاريات', 'شرموطه', 'شرموط', 'شراميط', 'قحبه', 'قحاب',
    'عاهره', 'عاهرات', 'محارم', 'سحاق', 'سحاقيات', 'طيز', 'طيزها', 'كس', 'كسها', 'كسك', 'زب', 'زبي', 'متناك', 'متناكه',
    'منيوك', 'منيوكه', 'استمناء', 'ممحونه', 
    'بزاز', 'بزازها', 'سكسيات', 'نودز', 'نيود',
  };

  // Words that are only adult as a stem (nothing innocent starts with these).
  static const _arStems = <String>['سكس', 'شرموط', 'بورن', 'اباحي', 'نياك', 'منيوك', 'سحاق', 'قحب', 'استمناء'];

  // Path words that are strong enough on their own.
  static const _pathStrong = <String>{
    'porn', 'porno', 'pornos', 'xxx', 'hentai', 'nsfw', 'pornstar', 'pornstars', 'blowjob', 'nudes', 'milf', 'camgirls', 'onlyfans',
    'xvideos', 'xnxx', 'pornhub', 'xhamster', 'redtube', 'youporn', 'spankbang', 'rule34', 'sexvideos', 'sex-videos', 'sexcam', 'livesex',
    'سكس', 'بورن', 'اباحي', 'نيك',
  };

  // Hostname fragments (substring of one label).
  static const _hostStems = <String>[
    'porn', 'xxx', 'hentai', 'nsfw', 'xvideo', 'xnxx', 'xhamster', 'redtube', 'youporn', 'camgirl', 'camwhore', 'bdsm',
    'blowjob', 'bukkake', 'creampie', 'gangbang', 'fuckbook', 'nudevista', 'nudography', 'erotic', 'erotica', 'escortsgirl',
    'sexcam', 'livesex', 'sexvid', 'sextube', 'sexmovie', 'sexfilm', 'sexchat', 'sexstor', 'camsex', 'cams4', 'livejasmin', 'bongacams',
    'stripchat', 'chaturbate', 'onlyfans', 'fansly', 'brazzers', 'bangbros', 'realitykings', 'naughtyamerica', 'spankbang',
  ];

  static const _hostSexTokens = <String>{'sex', 'sexy', 'sexo', 'sexe', 'sexx', 'sexxx', 'sexcam', 'seks', 'seks18'};
  static final _hostSexJoined = RegExp(
      r'^(free|live|arab\w{0,5}|hot|gay|teen|desi|wild|real|best|top|my|the|only|fun|easy|direct|mega|super|hd|bbw|mom|big|black|asian)?sex(cam|video|videos|vid|tube|chat|movie|movies|film|films|story|stories|pic|pics|photo|photos|ar|arab|live|club|zone|world|hd|clip|clips|toy|toys|shop|cartoon|gratis|tv|dir|tape|xx)?$');
  static const _hostSafe = <String>{'essex', 'sussex', 'middlesex', 'wessex', 'sexton', 'sextant'};

  // Top-level domains that are adult by definition.
  static const _tlds = <String>{'xxx', 'porn', 'adult', 'sex', 'sexy'};

  // Known adult domains (suffix match). Mirrors included.
  static const Set<String> _domains = {
    // tubes
    'pornhub.com', 'pornhub.org', 'pornhub.net', 'pornhubpremium.com', 'xvideos.com', 'xvideos2.com', 'xvideos3.com', 'xvideos-cdn.com',
    'xvideos.es', 'xvideos.xxx', 'xvideos.red', 'xnxx.com', 'xnxx.tv', 'xnxx-cdn.com', 'xnxx.health', 'xhamster.com', 'xhamster.desi',
    'xhamster2.com', 'xhamster3.com', 'xhamster.one', 'xhamsterlive.com', 'xhcdn.com', 'redtube.com', 'redtube.net', 'rdtcdn.com',
    'youporn.com', 'youporngay.com', 'youpornru.com', 'tube8.com', 'tube8.fr', 'tube8.es', 'spankbang.com', 'spankbang.party', 'sb-cd.com',
    'eporner.com', 'tnaflix.com', 'empflix.com', 'beeg.com', 'xtube.com', 'motherless.com', 'thumbzilla.com', 'porntrex.com',
    'pornone.com', 'pornhd.com', 'pornhd8k.com', 'pornhat.com', 'porn300.com', 'porn00.org', 'porn7.xxx', 'pornktube.tv', 'porndig.com',
    'pornzog.com', 'pornoxo.com', 'pornorips.com', 'pornflip.com', 'pornmz.com', 'porngo.com', 'pornid.xxx', 'pornjam.com',
    'pornhits.com', 'pornobae.com', 'pornoeggs.com', 'pornfaves.com', 'pornpics.com', 'porngem.com', 'pornwhite.com', 'pornrewind.com',
    'pornlib.com', 'pornkai.com', 'pornfd.com', 'pornhoarder.tv', 'pornsos.com', 'pornmaki.com', 'pornhub.tv',
    'hqporner.com', 'hdporn.net', 'hdporn92.com', 'hdpornvideo.xxx', 'sunporno.com', 'nuvid.com', 'slutload.com', 'drtuber.com',
    'keezmovies.com', 'extremetube.com', 'fux.com', 'hclips.com', 'txxx.com', 'txxx.tube', 'upornia.com', 'vporn.com',
    'vjav.com', 'hotmovs.com', 'voyeurhit.com', 'sxyprn.com', 'sxyprn.net', 'yespornplease.com', 'yourporn.sexy', 'daftsex.com',
    'daftsex.biz', 'ixxx.com', 'ixxx.net', '4tube.com', 'fuq.com', 'fuqer.com', 'tubegalore.com', 'tubepornclassic.com', 'tubesafari.com',
    'tubev.sex', 'tubxporn.com', 'xmegadrive.com', 'xmoviesforyou.com', 'xxxbunker.com', 'xxxstreams.org', 'xxxvideos247.com',
    'xxxdan.com', 'xxxmovies.org', 'bravotube.net', 'bravoporn.com', 'befuck.com', 'badjojo.com', 'analdin.com', 'anysex.com', 'alphaporno.com',
    'asianporn.com', 'camwhores.tv', 'camwhoreshd.com', 'cumlouder.com', 'cliphunter.com', 'crocotube.com', 'dinotube.com', 'ebony8.com',
    'fapality.com', 'fapdu.com', 'fapnado.com', 'fapster.xxx', 'fapvid.com', 'fetishshrine.com', 'freeones.com', 'freepornvideos.xxx',
    'gotporn.com', 'heavy-r.com', 'hellporno.com', 'hellmoms.com', 'homemoviestube.com', 'hotscope.tv', 'iceporn.com', 'inxxx.com', 'jizzbunker.com',
    'jizzhut.com', 'justporno.tv', 'kporno.com', 'latestporn.xxx', 'lobstertube.com', 'lubetube.com', 'mofosex.com', 'megatube.xxx', 'milfzr.com',
    'mylust.com', 'mydirtyhobby.com', 'nonktube.com', 'nubilefilms.com', 'okxxx.com', 'orgasm.com', 'ok.xxx', 'perfectgirls.net', 'pichunter.com',
    'playvids.com', 'pornerbros.com', 'porntube.com', 'porntry.com', 'pussyspace.com', 'rexxx.com', 'ruleporn.com', 'sexu.com', 'sexvid.xxx',
    'shameless.com', 'shesfreaky.com', 'slutroulette.com', 'sweetsinner.com', 'taboodude.com', 'teenporn.xxx', 'theporndude.com',
    'thisav.com', 'thisvid.com', 'tiava.com', 'topfreepornsites.com', 'tubeporn.xxx', 'tubsexer.com', 'vid2c.com', 'viptube.com', 'wankoz.com',
    'wankz.com', 'watchmygf.me', 'watchmygf.xxx', 'whoreshub.com', 'x-art.com', 'xbabe.com', 'xcafe.com', 'xhand.com', 'xmovies8.org',
    'xozilla.com', 'xrares.com', 'xxxfiles.com', 'xxxhdsex.com', 'yeptube.com', 'youjizz.com', 'youx.xxx', 'zbporn.com', 'zedporn.com',
    'zenporn.com', 'xanimu.com', 'xtapes.to', 'xvideos.tv', 'pervclips.com', 'pornobomba.com', 'porndr.com', 'fullporner.com', 'bestfreeporn.net',
    'ahmedporn.com', 'arabxporn.com', 'arabsex.xxx', 'arabianchicks.com', 'arabsexvid.com', 'sex-ar.com', 'sexarab.net', 'sexyarab.net',
    'nayek.com', 'nik-arab.com', 'arabporn.xxx', 'arabporn.net', 'xnxxarab.com', 'sakhr-porn.com', 'afalam-sex.com', 'aflam-sex.com',
    'aflamsex.com', 'sexafilm.com', 'sks-ar.com', 'arabxnxx.com', 'camarab.com', 'seksi.xxx', 'xarabsex.com', 'saudisex.com', 'egysex.com',
    'cairosex.com', 'masrsex.com', 'masrawy-sex.com', 'sexmasr.com', 'nikmasr.com', 'nikarab.com', 'seksmisr.com', 'aflamnik.com',
    // cams, subscription, escort
    'chaturbate.com', 'stripchat.com', 'stripchat.global', 'bongacams.com', 'livejasmin.com', 'jasmin.com', 'cam4.com', 'camsoda.com',
    'myfreecams.com', 'flirt4free.com', 'streamate.com', 'imlive.com', 'camcontacts.com', 'cams.com', 'xlovecam.com', 'camster.com',
    'cherry.tv', 'jerkmate.com', 'jerkmatelive.com', 'bimbim.com', 'sexcam.com', 'sexcamly.com', 'rabbitscams.net', 'livecamrips.com',
    'onlyfans.com', 'fansly.com', 'fancentro.com', 'manyvids.com', 'clips4sale.com', 'iwantclips.com', 'loyalfans.com', 'justfor.fans',
    'unlockd.com', 'pocketstars.com', 'admireme.vip', 'fanvue.com', 'adultwork.com', 'eroprofile.com', 'adultfriendfinder.com',
    'ashleymadison.com', 'fling.com', 'alt.com', 'xmatch.com', 'benaughty.com', 'sexsearch.com', 'fuckbook.com', 
    'skipthegames.com', 'eroticmonkey.com', 'tryst.link', 'slixa.com', 'listcrawler.com', 'bedpage.com', 'megapersonals.eu',
    // studios
    'brazzers.com', 'bangbros.com', 'realitykings.com', 'naughtyamerica.com', 'mofos.com', 'digitalplayground.com', 'twistys.com', 'babes.com',
    'blacked.com', 'tushy.com', 'vixen.com', 'deeper.com', 'nubiles.net', 'teamskeet.com', 'familystrokes.com', 'pornpros.com', 'passion-hd.com',
    'lubed.com', 'puremature.com', 'fantasyhd.com', 'exploitedcollegegirls.com', 'brattysis.com', 'mylf.com', 'sislovesme.com', 'adulttime.com',
    'evilangel.com', 'kink.com', 'burningangel.com', 'wicked.com', 'julesjordan.com', 'metart.com', 'sexart.com', 'hegre.com', 'playboy.com',
    'playboyplus.com', 'penthouse.com', 'hustler.com', 'privatesociety.com', 'vivid.com', 'jacquieetmichel.com', 
    'analvids.com', 'legalporno.com', 'gonzoxxx.com', 'seancody.com', 'falconstudios.com', 'helixstudios.com', 'iknowthatgirl.com', 'ztod.com',
    'bellesa.co', 'dorcelclub.com', 'dorcel.com', 'thatsitcomshow.com', 'scoreland.com', 'bigtitslive.com', 'ddfnetwork.com', 'tiny4k.com',
    'castingcouch-x.com', 'pornfidelity.com', 'throatpie.com', 'nubilesporn.com', 'spizoo.com', 'trueamateurs.com', 'holed.com', 'povd.com',
    'pure-xxx.com', 'wowgirls.com', 'xempire.com', 'ma-sex.com',
    // hentai, manga, anime porn, art
    'hentaihaven.xxx', 'hentaihaven.org', 'hentaihaven.com', 'hentaiheaven.com', 'hentaiplay.net', 'hentaicity.com', 'hentaistream.com',
    'hentaistream.xxx', 'hentaigasm.com', 'hentai.tv', 'hentaiworld.tv', 'hentaimama.io', 'hentaiclub.net', 'hentai-foundry.com', 'hentaifox.com',
    'hentai2read.com', 'hentaiera.com', 'hentaiforce.net', 'hentaicafe.com', 'hentaivn.net', 'hentaivn.tv', 'hentaiz.org', 'hanime.tv', 'hanime.xxx',
    'hanimetv.com', 'nhentai.net', 'nhentai.xxx', 'nhentai.to', 'e-hentai.org', 'exhentai.org', 'ehtracker.org', 'tsumino.com', 'hitomi.la', 'pururin.to',
    'fakku.net', 'fakku.com', 'luscious.net', 'doujins.com', 'doujin-moe.us', 'simply-hentai.com', 'multporn.net', '8muses.com', '8muses.io',
    'rule34.xxx', 'rule34.paheal.net', 'rule34video.com', 'r34.app', 'e621.net', 'e926.net', 'gelbooru.com', 'danbooru.donmai.us', 'safebooru.org',
    'realbooru.com', 'konachan.com', 'yande.re', 'sankakucomplex.com', 'tbib.org', 'furaffinity.net', 'inkbunny.net',
    'sex-comics.xxx', 'porncomix.info', 'porncomix.xxx', 'comicsporn.net', 'xxxcomics.org', 'hentaiporns.net', 'pornhubcomics.net', 'comicsarab.net',
    // leaks, imageboards, galleries
    'fapello.com', 'fapello.su', 'fapello.to', 'fapellos.com', 'fapomania.com', 'erome.com', 'erome.su', 'coomer.su', 'coomer.party', 'kemono.su',
    'kemono.party', 'simpcity.su', 'simpcity.cc', 'thothub.to', 'thothub.lol', 'thothd.com', 'thotslife.com', 'thotsbay.tv', 'leakedmodels.com',
    'forum.leakedmodels.com', 'socialmediagirls.com', 'forums.socialmediagirls.com', 'nudostar.com', 'nudostar.tv', 'celebjihad.com', 'celebsroulette.com',
    'mrdeepfakes.com', 'deepfakeporn.net', 'deepnude.cc', 'undress.app', 'clothoff.net', 'nudify.online', 'nsfwgenerator.com', 'pornpen.ai',
    'seduced.ai', 'candy.ai', 'dreamgf.ai', 'kupid.ai', 'herahaven.com', 'soulgen.net', 'nudevista.com', 'nudography.com', 'sexyandfunny.com', 'scrolller.com',
    'redgifs.com', 'imagefap.com', 'xhamsterpics.com', 'pornpics.de', 'pornpics.net', 'nakedgirls.xxx', 'sexygirlspics.com',
    'wikifeet.com', 'wikifeetx.com', 'booru.org', 'sex.com', 'sexcom.com', 'sexyporn.xxx', 'sexyoung.com', 'sexyflix.xxx',
    // sharing / aggregators / dating-for-sex / Telegram porn indexes
    'pornmegaload.com', 'pornfun.com', 'peekvids.com', 'pornhoarder.net', 'pornx.to', 'pornxs.com', 'hdsex.org', 'sexhd.pics',
    'freeporn.to', 'freeporn.com', 'beegporn.net', 'porndoe.com', 'pornhub-premium.net', 'xxxtik.com', 'yuvutu.com', 'tubxxxporn.com', 'nakedtube.com',
    'jav.guru', 'javhd.com', 'javmost.com', 'javfree.me', 'javlibrary.com', 'javbus.com', 'javdoe.sh', 'jav101.com', 'javgg.net', 'javtiful.com',
    'missav.com', 'missav.ws', 'missav.ai', 'supjav.com', 'jable.tv', 'hpjav.tv', 'avgle.com', 'netflav.com', 'sextb.net', 'sextb.xyz',
    'spankwire.com', 'pornhublive.com', 'hotgirlclub.com', 'worldsex.com', 'sexyhub.com', 'sexlikereal.com', 'vrporn.com', 'vrbangers.com', 'wankzvr.com',
    'badoinkvr.com', 'virtualrealporn.com', 'czechvr.com', 'naughtyamericavr.com', 'stripzvr.com', 'sexbabevr.com', 'virtualtaboo.com', 'vrconk.com',
    'lewdzone.com', 'lewdgames.com', 'f95zone.to', 'nutaku.net', 'nutaku.com', 'lewd.ninja', 'ero-labs.com', 'erolabs.com', 
    'getchu.com', 'fanza.com', 'pixiv-r18.net', 'nijie.info', 'hentaiasmr.moe', 'asmr-porn.com', 'soundgasm.net',
    'gonewild.xxx', 'nsfw.xxx', 'nsfwfeed.net', 'nsfwhub.com', 'nsfwcloud.com', 'nsfw.cam', 'nsfw.pics',
    // Arabic-market tubes and mirrors
    'sexwap.com', 'sexwap.tv', 'sexwap.me', 'arabsexxx.com', 'arabsexdb.com', 'nikarabi.com', 'arabiasex.com', 'masryaporn.com', 'sexlebanon.com',
    'xxxarab.net', 'xxxarab.com', 'sexalarabi.com', 'wasel.xxx', 'seksialgerie.com', 'aflamsexarab.com', 'afalmnek.com', 'aflamxnxx.com',
    'xnxxarabic.com', 'xvideosarab.com', 'pornarab.com', 'pornarabic.com', 'sexemaroc.com', 'mamasex.xxx', 'syriasex.com', 'iraqsex.com',
    'swalef.xxx', 'shahed4u-sex.com', 'fuckarab.com', 'arabfuck.com', 'bnat-arab.com', 'banat-sex.com', 'sexbanat.com', 'banatsex.com',
  };
}
