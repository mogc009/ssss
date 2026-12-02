import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/core/safety/adult_guard.dart';

void main() {
  // First on purpose: warn() keeps a static 3-second throttle.
  test('warn shows the notice once for layered checks', () {
    var shown = 0;
    AdultGuard.onBlock = () => shown++;
    AdultGuard.warn();
    AdultGuard.warn();
    expect(shown, 1);
    AdultGuard.onBlock = null;
    AdultGuard.warn(); // no handler: must not throw
  });

  test('known adult sites and TLDs are blocked', () {
    expect(AdultGuard.isAdultUrl('https://www.pornhub.com/view_video.php?viewkey=ph123'), isTrue);
    expect(AdultGuard.isAdultUrl('https://xvideos.com/video123'), isTrue);
    expect(AdultGuard.isAdultUrl('https://m.xnxx.com/'), isTrue);
    expect(AdultGuard.isAdultUrl('pornhub.com'), isTrue);
    expect(AdultGuard.isAdultUrl('https://example.xxx/page'), isTrue);
    expect(AdultGuard.isAdultHost('pornhub.com'), isTrue);
    expect(AdultGuard.isAdultHost('cdn.xvideos.com'), isTrue);
  });

  test('a search page for adult words is blocked', () {
    expect(AdultGuard.isAdultUrl('https://www.google.com/search?q=porn'), isTrue);
    expect(AdultGuard.extractUrlIsAdult('look https://www.xvideos.com/x and more'), isTrue);
  });

  test('normal sites and pages stay open', () {
    expect(AdultGuard.isAdultUrl('https://www.youtube.com/watch?v=dQw4w9WgXcQ'), isFalse);
    expect(AdultGuard.isAdultUrl('https://www.google.com/search?q=flutter+tutorial'), isFalse);
    expect(AdultGuard.isAdultUrl('https://en.wikipedia.org/wiki/Middlesex'), isFalse);
    expect(AdultGuard.isAdultUrl(''), isFalse);
    expect(AdultGuard.isAdultHost('example.com'), isFalse);
    expect(AdultGuard.extractUrlIsAdult('see https://example.com and nothing else'), isFalse);
  });

  test('place names that contain "sex" are not blocked', () {
    expect(AdultGuard.isAdultUrl('https://www.sussex.ac.uk/'), isFalse);
    expect(AdultGuard.isAdultUrl('https://www.essex.ac.uk/'), isFalse);
    expect(AdultGuard.isAdultHost('www.sussex.ac.uk'), isFalse);
    expect(AdultGuard.isAdultQuery('Sussex'), isFalse);
    expect(AdultGuard.isAdultQuery('Essex county'), isFalse);
    expect(AdultGuard.isAdultQuery('Middlesex'), isFalse);
    expect(AdultGuard.isAdultQuery('sextant navigation'), isFalse);
  });

  test('adult search words are blocked in Latin script and with tricks', () {
    expect(AdultGuard.isAdultQuery('porn'), isTrue);
    expect(AdultGuard.isAdultQuery('free porn videos'), isTrue);
    expect(AdultGuard.isAdultQuery('PORN'), isTrue);
    expect(AdultGuard.isAdultQuery('p0rn'), isTrue);
    expect(AdultGuard.isAdultQuery('p o r n'), isTrue);
    expect(AdultGuard.isAdultQuery('hentai'), isTrue);
    expect(AdultGuard.isAdultQuery('xxx'), isTrue);
  });

  test('adult search words are blocked in Arabic with letter variants', () {
    expect(AdultGuard.isAdultQuery('سكس'), isTrue);
    expect(AdultGuard.isAdultQuery('أفلام سكس'), isTrue);
    expect(AdultGuard.isAdultQuery('السكس'), isTrue);
    expect(AdultGuard.isAdultQuery('سكسسسس'), isTrue);
    expect(AdultGuard.isAdultQuery('بورن'), isTrue);
    expect(AdultGuard.isAdultQuery('إباحي'), isTrue);
  });

  test('ordinary searches are not blocked', () {
    expect(AdultGuard.isAdultQuery(''), isFalse);
    expect(AdultGuard.isAdultQuery('how to cook rice'), isFalse);
    expect(AdultGuard.isAdultQuery('data analysis course'), isFalse);
    expect(AdultGuard.isAdultQuery('cocktail recipes'), isFalse);
    expect(AdultGuard.isAdultQuery('minecraft tutorial'), isFalse);
    expect(AdultGuard.isAdultQuery('قرآن كريم'), isFalse);
    expect(AdultGuard.isAdultQuery('مباريات اليوم'), isFalse);
  });

  test('titles are checked with the stricter rule', () {
    expect(AdultGuard.isAdultText('best porn videos'), isTrue);
    expect(AdultGuard.isAdultText('Cooking pasta at home'), isFalse);
    expect(AdultGuard.isAdultText('Sex Education season 1'), isFalse);
    expect(AdultGuard.isAdultText(null), isFalse);
    expect(AdultGuard.isAdultResult(title: 'Cats', uploader: 'Pets', url: 'https://www.youtube.com/watch?v=abc'), isFalse);
    expect(AdultGuard.isAdultResult(title: 'x', url: 'https://www.pornhub.com/v'), isTrue);
  });

  test('yt-dlp metadata is checked', () {
    expect(AdultGuard.isAdultInfo({'extractor_key': 'PornHub', 'title': 'x'}), isTrue);
    expect(AdultGuard.isAdultInfo({'extractor_key': 'Youtube', 'title': 'Cats'}), isFalse);
    expect(AdultGuard.isAdultInfo({'title': 'News', 'age_limit': 0}), isFalse);
    expect(AdultGuard.isAdultInfo({'title': 'Cooking', 'age_limit': 18}), isFalse);
    expect(AdultGuard.isAdultInfo({'title': 'x', 'webpage_url': 'https://xvideos.com/a'}), isTrue);
  });

  test('the exception carries a readable message', () {
    expect(const AdultBlockedException().toString(), contains('ممنوع'));
  });

  test('data for the in-page shield is available', () {
    expect(AdultGuard.domainList.length, greaterThan(100));
    expect(AdultGuard.domainList, contains('pornhub.com'));
    expect(AdultGuard.tldList, contains('xxx'));
    expect(AdultGuard.hostStemList, isNotEmpty);
  });
}
