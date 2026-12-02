import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/core/engine/links.dart';

void main() {
  group('isYoutubeBrowsePage', () {
    test('browse pages', () {
      expect(isYoutubeBrowsePage('https://www.youtube.com/'), isTrue);
      expect(isYoutubeBrowsePage('https://www.youtube.com/results?search_query=cats'), isTrue);
      expect(isYoutubeBrowsePage('https://www.youtube.com/@somechannel'), isTrue);
      expect(isYoutubeBrowsePage('https://m.youtube.com/watch'), isTrue);
    });
    test('single videos and others', () {
      expect(isYoutubeBrowsePage('https://www.youtube.com/watch?v=abc'), isFalse);
      expect(isYoutubeBrowsePage('https://youtu.be/abc'), isFalse);
      expect(isYoutubeBrowsePage('https://www.youtube.com/shorts/abc'), isFalse);
      expect(isYoutubeBrowsePage('https://www.youtube.com/playlist?list=PL1'), isFalse);
      expect(isYoutubeBrowsePage('https://example.com/'), isFalse);
    });
  });

  group('cleanMediaUrl', () {
    test('short and mobile links become the standard form', () {
      expect(cleanMediaUrl('https://youtu.be/abc123?si=zzz'), 'https://www.youtube.com/watch?v=abc123');
      expect(cleanMediaUrl('https://m.youtube.com/watch?v=abc&feature=share'), 'https://www.youtube.com/watch?v=abc');
      expect(cleanMediaUrl('https://music.youtube.com/watch?v=abc'), 'https://www.youtube.com/watch?v=abc');
    });
    test('list parameter is kept', () {
      expect(cleanMediaUrl('https://www.youtube.com/watch?v=abc&list=PL1&si=x'), 'https://www.youtube.com/watch?v=abc&list=PL1');
    });
    test('other sites are untouched', () {
      expect(cleanMediaUrl('https://example.com/a?b=c'), 'https://example.com/a?b=c');
    });
    test('mobile non-video page goes to the standard host', () {
      expect(cleanMediaUrl('https://m.youtube.com/channel/xyz'), contains('www.youtube.com/channel/xyz'));
    });
  });

  group('extractMediaLink', () {
    test('finds a link in text and drops trailing punctuation', () {
      expect(extractMediaLink('شوف ده https://youtu.be/abc.'), 'https://youtu.be/abc');
      expect(extractMediaLink('(https://example.com/v?x=1)'), 'https://example.com/v?x=1');
    });
    test('nothing to find', () {
      expect(extractMediaLink('no link here'), isNull);
      expect(extractMediaLink(null), isNull);
      expect(extractMediaLink('https://user:pw@example.com/x'), isNull);
    });
  });

  group('checkLink', () {
    test('empty', () {
      final c = checkLink('   ');
      expect(c.ok, isFalse);
      expect(c.problem, isNotNull);
    });
    test('good links', () {
      final c = checkLink('https://youtu.be/abc');
      expect(c.ok, isTrue);
      expect(c.url, 'https://youtu.be/abc');
      expect(checkLink('youtu.be/abc').ok, isTrue);
    });
    test('plain words can be searched', () {
      final c = checkLink('hello world');
      expect(c.ok, isFalse);
      expect(c.problem!.canSearch, isTrue);
    });
    test('home page can be browsed', () {
      final c = checkLink('https://example.com/');
      expect(c.ok, isFalse);
      expect(c.problem!.canBrowse, isTrue);
    });
    test('adult words are refused', () {
      final c = checkLink('porn');
      expect(c.ok, isFalse);
      expect(c.problem!.title, 'ممنوع');
    });
  });
}
