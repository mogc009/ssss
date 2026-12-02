import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/browser/browser_logic.dart';
import 'package:vidora/features/browser/gecko/gecko_engine.dart';
import 'package:vidora/features/browser/gecko/gecko_scripts.dart';

GeckoEvent ev(String type, [Map<String, dynamic> data = const {}]) => GeckoEvent('t1', type, {'type': type, 'tabId': 't1', ...data});

void main() {
  group('address bar', () {
    test('addresses open, anything else searches', () {
      expect(parseBrowserInput('example.com/a').toString(), 'https://example.com/a');
      expect(parseBrowserInput('http://x.org').host, 'x.org');
      expect(parseBrowserInput('hello world').host, 'www.google.com');
      expect(parseBrowserInput('hello world').queryParameters['q'], 'hello world');
      expect(parseBrowserInput('javascript://alert(1)').host, 'www.google.com');
      expect(parseBrowserInput('file:///etc/passwd').host, 'www.google.com');
    });
  });

  group('page messages', () {
    test('the TikTok button only sends real video addresses', () {
      expect(tiktokVideoUrl('{"url":"https://www.tiktok.com/@a.b/video/123?x=1"}'), 'https://www.tiktok.com/@a.b/video/123');
      expect(tiktokVideoUrl({'url': 'https://tiktok.com/@u/video/9'}), 'https://tiktok.com/@u/video/9');
      expect(tiktokVideoUrl('{"url":"https://evil.com/@u/video/9"}'), isNull);
      expect(tiktokVideoUrl('{"url":"https://www.tiktok.com/foryou"}'), isNull);
      expect(tiktokVideoUrl('nope'), isNull);
      expect(tiktokVideoUrl(null), isNull);
    });

    test('decodePageData accepts text and maps', () {
      expect(decodePageData('{"type":"scroll","hide":true}')!['hide'], true);
      expect(decodePageData({'type': 'x'})!['type'], 'x');
      expect(decodePageData(5), isNull);
    });

    test('decodeEvalString unquotes JSON text', () {
      expect(decodeEvalString('"https://a.com/v"'), 'https://a.com/v');
      expect(decodeEvalString('https://a.com/v'), 'https://a.com/v');
      expect(decodeEvalString('null'), '');
      expect(decodeEvalString(null), '');
    });
  });

  group('media events', () {
    test('files are kept by kind, segments and junk are dropped', () {
      expect(sniffedFromEvent({'url': 'https://a.com/v.mp4', 'mime': 'video/mp4'})!.kind, 'v');
      expect(sniffedFromEvent({'url': 'https://a.com/s.mp3', 'mime': ''})!.kind, 'a');
      expect(sniffedFromEvent({'url': 'https://a.com/p.jpg', 'mime': ''})!.kind, 'i');
      expect(sniffedFromEvent({'url': 'ftp://a.com/v.mp4'}), isNull);
      expect(sniffedFromEvent({'url': 5}), isNull);
    });
  });

  group('sign-in', () {
    test('a cookie header counts as signed in only with a Google session cookie', () {
      expect(isSignedInCookieHeader('VISITOR_INFO1_LIVE=a; PREF=b'), isFalse);
      expect(isSignedInCookieHeader('PREF=b; SID=abc; HSID=d'), isTrue);
      expect(isSignedInCookieHeader('__Secure-3PSID=x'), isTrue);
    });

    test('YouTube pages end the sign-in, Google account pages do not', () {
      expect(isYoutubeSignedInUrl('https://m.youtube.com/'), isTrue);
      expect(isYoutubeSignedInUrl('https://accounts.google.com/signin'), isFalse);
    });

    test('cookie header merges lists without repeating names', () {
      final h = buildCookieHeader([
        {'name': 'SID', 'value': '1'},
        {'name': 'A', 'value': '2'},
        {'name': 'SID', 'value': '3'},
        {'name': '', 'value': 'x'},
      ]);
      expect(h, 'SID=1; A=2');
      expect(parseCookieString('a=1; b=2=3; junk').map((c) => '${c['name']}:${c['value']}').toList(), ['a:1', 'b:2=3']);
    });
  });

  group('image names', () {
    test('keeps image names and adds an extension otherwise', () {
      expect(imageFileName('https://a.com/x/cat.png'), 'cat.png');
      expect(imageFileName('https://a.com/x/photo'), 'photo.jpg');
      expect(imageFileName('https://a.com/x/photo', 'image/webp'), 'photo.webp');
      expect(imageFileName('https://a.com/'), 'image.jpg');
    });
  });

  group('tab state from engine events', () {
    test('loading, url, nav, progress, blocked and errors update the tab', () {
      final t = GeckoTab('t1', isPrivate: false);
      t.apply(ev('loading', {'loading': true, 'url': 'https://a.com/'}));
      expect(t.loading.value, isTrue);
      expect(t.url.value, 'https://a.com/');
      expect(t.secure.value, isTrue);
      t.apply(ev('progress', {'progress': 40}));
      expect(t.progress.value, closeTo(0.4, 0.001));
      t.apply(ev('nav', {'canGoBack': true, 'canGoForward': false}));
      expect(t.canGoBack.value, isTrue);
      t.apply(ev('blocked', {'count': 7}));
      expect(t.trackingBlocked.value, 7);
      t.apply(ev('error', {'url': 'https://a.com/', 'code': 5, 'category': 'CATEGORY_NETWORK'}));
      expect(t.error.value, isNotNull);
      expect(t.loading.value, isFalse);
      t.apply(ev('loading', {'loading': true, 'url': 'https://b.com/'}));
      expect(t.error.value, isNull);
      expect(t.trackingBlocked.value, 0);
      t.apply(ev('loading', {'loading': false, 'success': true}));
      expect(t.progress.value, 1);
      t.apply(ev('find', {'current': 2, 'total': 5}));
      expect(t.findTotal.value, 5);
      t.dispose();
    });

    test('events parse with string tab ids and ignore junk', () {
      expect(GeckoEvent.tryParse({'type': 'title', 'tabId': 'x', 'title': 'T'})!.tabId, 'x');
      expect(GeckoEvent.tryParse({'type': 'adblock', 'state': 'ready'})!.tabId, '');
      expect(GeckoEvent.tryParse('no'), isNull);
      expect(GeckoEvent.tryParse({'tabId': 'x'}), isNull);
    });

    test('progress accepts percent and fraction', () {
      expect(normalizeProgress(100), 1);
      expect(normalizeProgress(0.5), 0.5);
      expect(normalizeProgress('x'), 0);
    });
  });

  group('registered scripts', () {
    test('every standard script has the fields the engine needs', () {
      for (final s in standardScripts()) {
        expect(s['id'], isA<String>());
        expect((s['matches'] as List).isNotEmpty, isTrue);
        expect((s['js'] as String).isNotEmpty, isTrue);
        expect(const {'document_start', 'document_end', 'document_idle'}.contains(s['runAt']), isTrue);
      }
      expect(standardScripts().any((s) => s['id'] == kScriptTiktok), isTrue);
      expect(kTiktokDlScript.contains("__ibPost('tiktok_dl'"), isTrue);
      expect(kBridgeShim.contains('window.__ibPost'), isTrue);
    });
  });
}
