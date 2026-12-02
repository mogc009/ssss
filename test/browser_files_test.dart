import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/browser/adblock/ad_block.dart';
import 'package:vidora/features/browser/adblock/ad_script.dart';
import 'package:vidora/features/browser/blob_script.dart';
import 'package:vidora/features/browser/browser_library_screen.dart';
import 'package:vidora/features/browser/browser_store.dart';
import 'package:vidora/features/browser/file_detect.dart';
import 'package:vidora/features/browser/password_js.dart';

void main() {
  group('file names', () {
    test('Content-Disposition: plain, quoted and UTF-8 forms', () {
      expect(fileNameFromDisposition('attachment; filename=report.pdf'), 'report.pdf');
      expect(fileNameFromDisposition('attachment; filename="my file.zip"'), 'my file.zip');
      expect(fileNameFromDisposition("attachment; filename*=UTF-8''%D9%85%D9%84%D9%81.pdf"), 'ملف.pdf');
      expect(fileNameFromDisposition('attachment; filename="a.txt"; filename*=UTF-8\'\'b%20c.txt'), 'b c.txt');
      expect(fileNameFromDisposition('inline'), isNull);
      expect(fileNameFromDisposition(null), isNull);
    });

    test('guessFileName: header, then path, then mime', () {
      expect(guessFileName(url: 'https://x.com/dl?id=1', disposition: 'attachment; filename="tool.apk"'), 'tool.apk');
      expect(guessFileName(url: 'https://x.com/files/Book%20One.pdf'), 'Book One.pdf');
      expect(guessFileName(url: 'https://x.com/get', mime: 'application/zip'), 'get.zip');
      expect(guessFileName(url: 'https://x.com/uc?export=download&id=abc', mime: 'application/pdf'), 'ملف.pdf');
      expect(guessFileName(url: 'https://x.com/d?filename=song.mp3'), 'song.mp3');
      expect(guessFileName(url: '', mime: null), 'ملف');
    });

    test('sanitizeFileName removes path characters and leading dots', () {
      expect(sanitizeFileName('a/b:c*d.zip'), 'a_b_c_d.zip');
      expect(sanitizeFileName('..hidden.txt'), 'hidden.txt');
      expect(sanitizeFileName('x' * 300 + '.pdf').length, lessThanOrEqualTo(120));
      expect(sanitizeFileName('x' * 300 + '.pdf').endsWith('.pdf'), isTrue);
    });
  });

  group('kinds and links', () {
    test('kindOf by extension, then by mime', () {
      expect(kindOf('a.apk'), FileKind.apk);
      expect(kindOf('a.PDF'), FileKind.pdf);
      expect(kindOf('a.7z'), FileKind.archive);
      expect(kindOf('a.xlsx'), FileKind.sheet);
      expect(kindOf('a.mp3'), FileKind.audio);
      expect(kindOf('noext', 'application/pdf'), FileKind.pdf);
      expect(kindOf('noext', 'video/mp4'), FileKind.video);
      expect(kindOf('noext'), FileKind.other);
    });

    test('files by extension are downloads; pages, videos and pictures are not', () {
      expect(isDownloadableUrl('https://x.com/a/b.zip'), isTrue);
      expect(isDownloadableUrl('https://x.com/a/b.PDF?x=1'), isTrue);
      expect(isDownloadableUrl('https://x.com/a/setup.apk'), isTrue);
      expect(isDownloadableUrl('https://x.com/song.mp3'), isTrue);
      expect(isDownloadableUrl('https://x.com/page.html'), isFalse);
      expect(isDownloadableUrl('https://x.com/video.mp4'), isFalse);
      expect(isDownloadableUrl('https://x.com/photo.jpg'), isFalse);
      expect(isDownloadableUrl('https://x.com/watch'), isFalse);
      expect(isDownloadableUrl('ftp://x.com/a.zip'), isFalse);
      expect(isDownloadableUrl('not a url'), isFalse);
    });

    test('direct-download links of Drive, Dropbox, Mediafire, GitHub, SourceForge', () {
      expect(isDirectDownloadPattern('https://drive.google.com/uc?export=download&id=1AbC'), isTrue);
      expect(isDirectDownloadPattern('https://drive.usercontent.google.com/download?id=1AbC&export=download'), isTrue);
      expect(isDirectDownloadPattern('https://docs.google.com/uc?export=download&id=1AbC'), isTrue);
      expect(isDirectDownloadPattern('https://www.dropbox.com/s/abc/file?dl=1'), isTrue);
      expect(isDirectDownloadPattern('https://www.dropbox.com/s/abc/file?dl=0'), isFalse);
      expect(isDirectDownloadPattern('https://download1234.mediafire.com/xyz/file'), isTrue);
      expect(isDirectDownloadPattern('https://www.mediafire.com/file/abc/file/file'), isFalse);
      expect(isDirectDownloadPattern('https://github.com/o/r/releases/download/v1/app'), isTrue);
      expect(isDirectDownloadPattern('https://sourceforge.net/projects/x/files/y/download'), isTrue);
      expect(isDirectDownloadPattern('https://drive.google.com/file/d/1AbC/view'), isFalse);
      expect(isFileNavigation('https://drive.google.com/uc?export=download&id=1'), isTrue);
      expect(isFileNavigation('https://example.com/'), isFalse);
    });

    test('formatFileSize', () {
      expect(formatFileSize(null), '');
      expect(formatFileSize(0), '');
      expect(formatFileSize(512), '512 B');
      expect(formatFileSize(1536), '1.5 KB');
      expect(formatFileSize(5 * 1024 * 1024), '5.0 MB');
      expect(formatFileSize(300 * 1024 * 1024), '300 MB');
    });
  });

  group('web download event', () {
    test('fromEvent reads the native map', () {
      final d = WebDownload.fromEvent({
        'url': 'https://x.com/get?id=1',
        'userAgent': 'UA',
        'contentDisposition': 'attachment; filename="doc.docx"',
        'mimeType': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'contentLength': 2048,
        'referer': 'https://x.com/',
      })!;
      expect(d.suggestedName, 'doc.docx');
      expect(d.kind, FileKind.doc);
      expect(d.contentLength, 2048);
      expect(d.host, 'x.com');
      expect(d.isWeb, isTrue);
      expect(WebDownload.fromEvent({'url': ''}), isNull);
      expect(WebDownload.fromEvent({'nope': 1}), isNull);
    });

    test('a length that is -1, a string or missing becomes unknown / number', () {
      expect(WebDownload.fromEvent({'url': 'https://x.com/a.zip', 'contentLength': -1})!.contentLength, isNull);
      expect(WebDownload.fromEvent({'url': 'https://x.com/a.zip', 'contentLength': '99'})!.contentLength, 99);
      expect(WebDownload.fromEvent({'url': 'https://x.com/a.zip'})!.contentLength, isNull);
    });

    test('blob and data addresses', () {
      const b = WebDownload(url: 'blob:https://x.com/1234-abcd', contentDisposition: 'attachment; filename="r.csv"');
      expect(b.isBlob, isTrue);
      expect(b.host, 'x.com');
      expect(b.suggestedName, 'r.csv');
      expect(const WebDownload(url: 'data:text/plain;base64,aGk=').isData, isTrue);
    });

    test('streaming playlists are left to the sniffer', () {
      expect(const WebDownload(url: 'https://x.com/a.m3u8').isStreamManifest, isTrue);
      expect(const WebDownload(url: 'https://x.com/a', mimeType: 'application/vnd.apple.mpegurl').isStreamManifest, isTrue);
      expect(const WebDownload(url: 'https://x.com/a.zip').isStreamManifest, isFalse);
    });
  });

  group('data urls and chunks', () {
    test('base64 and percent-encoded data urls', () {
      final a = parseDataUrl('data:text/plain;base64,aGVsbG8=')!;
      expect(a.mime, 'text/plain');
      expect(utf8.decode(base64Decode(a.b64)), 'hello');
      final b = parseDataUrl('data:text/csv,a%2Cb%0A1%2C2')!;
      expect(b.mime, 'text/csv');
      expect(utf8.decode(base64Decode(b.b64)), 'a,b\n1,2');
      expect(parseDataUrl('https://x.com'), isNull);
      expect(parseDataUrl('data:nocomma'), isNull);
    });

    test('chunkBase64 pieces decode on their own and rebuild the whole', () {
      final bytes = List<int>.generate(2000, (i) => i % 251);
      final b64 = base64Encode(bytes);
      final parts = chunkBase64(b64, size: 100);
      expect(parts.length, greaterThan(1));
      final back = <int>[for (final p in parts) ...base64Decode(p)];
      expect(back, bytes);
      expect(chunkBase64('AAAA'), ['AAAA']);
    });
  });

  group('blob script and messages', () {
    test('the script carries the url, id and name as safe JSON strings', () {
      final js = blobFetchScript(url: 'blob:https://x.com/a"b', id: '7', name: 'a"b\n.pdf', mime: 'application/pdf');
      expect(js.contains(jsonEncode('blob:https://x.com/a"b')), isTrue);
      expect(js.contains(jsonEncode('a"b\n.pdf')), isTrue);
      expect(js.contains('__URL__'), isFalse);
      expect(js.contains('IbetooBlob.postMessage'), isTrue);
    });

    test('BlobMessage parses a chunk, an error, and refuses junk and huge messages', () {
      final c = BlobMessage.tryParse(jsonEncode({'t': 'chunk', 'id': '1', 'name': 'a.pdf', 'mime': 'application/pdf', 'i': 2, 'n': 3, 'b64': 'QUJD', 'last': true}))!;
      expect(c.type, 'chunk');
      expect(c.index, 2);
      expect(c.count, 3);
      expect(c.last, isTrue);
      expect(c.b64, 'QUJD');
      final e = BlobMessage.tryParse(jsonEncode({'t': 'err', 'id': '1', 'msg': 'boom'}))!;
      expect(e.type, 'err');
      expect(e.msg, 'boom');
      expect(BlobMessage.tryParse('nope'), isNull);
      expect(BlobMessage.tryParse(jsonEncode({'t': 'chunk', 'b64': 1, 'i': 0})), isNull);
      expect(BlobMessage.tryParse(jsonEncode({'t': 'x'})), isNull);
      expect(BlobMessage.tryParse('x' * (kMaxBlobMessage + 1)), isNull);
    });
  });

  group('password messages', () {
    test('a pwsave message uses the address-bar host, never the page claim', () {
      final c = parsePasswordMessage({'type': 'pwsave', 'host': 'evil.com', 'user': ' me@x.com ', 'pass': 's3cret'}, 'WWW.Shop.example.com')!;
      expect(c.host, 'shop.example.com');
      expect(c.user, 'me@x.com');
      expect(c.pass, 's3cret');
    });

    test('empty password, wrong type, no host and huge values are refused', () {
      expect(parsePasswordMessage({'type': 'pwsave', 'user': 'a', 'pass': ''}, 'x.com'), isNull);
      expect(parsePasswordMessage({'type': 'tap', 'pass': 'a'}, 'x.com'), isNull);
      expect(parsePasswordMessage({'type': 'pwsave', 'pass': 'a'}, ''), isNull);
      expect(parsePasswordMessage({'type': 'pwsave', 'pass': 'a' * 300}, 'x.com'), isNull);
      expect(parsePasswordMessage({'type': 'pwsave', 'pass': 'a', 'user': 'u' * 300}, 'x.com'), isNull);
      expect(parsePasswordMessage({'type': 'pwsave', 'pass': 5}, 'x.com'), isNull);
    });

    test('a missing user name is allowed (multi-step logins)', () {
      final c = parsePasswordMessage({'type': 'pwsave', 'pass': 'abc'}, 'x.com')!;
      expect(c.user, '');
    });

    test('passwordHostOf and the fill script', () {
      expect(passwordHostOf('https://www.Site.com/login?x=1'), 'site.com');
      expect(passwordHostOf(null), '');
      final js = passwordFillScript('a"b', "p'\\w");
      expect(js.contains(jsonEncode('a"b')), isTrue);
      expect(js.contains(jsonEncode("p'\\w")), isTrue);
      expect(js.startsWith('window.__ibFill'), isTrue);
    });

    test('the injected script posts both message types and defines the filler', () {
      expect(kPasswordScript.contains("type: 'pwsave'"), isTrue);
      expect(kPasswordScript.contains("type: 'pwfield'"), isTrue);
      expect(kPasswordScript.contains('window.__ibFill'), isTrue);
    });
  });

  group('sign-in providers', () {
    test('the page script treats identity providers as sign-in, not pop-up ads', () {
      final js = buildAdBlockScript(soft: false);
      expect(js.contains('function isIdp'), isTrue);
      expect(js.contains('accounts.google.com'), isTrue);
      expect(buildAdBlockScript(soft: true).contains('isIdp(u)'), isTrue);
    });

    test('redirects to a sign-in provider and back are not ad redirects', () {
      AdBlock.master = true;
      final g = AdGuard();
      const site = 'https://some-movie-site.example.org/login';
      expect(g.check('https://accounts.google.com/o/oauth2/v2/auth?client_id=1', site), isNull);
      expect(g.check('https://login.microsoftonline.com/common/oauth2/authorize', site), isNull);
      expect(g.check('https://appleid.apple.com/auth/authorize', site), isNull);
      // coming back from the provider to the site, with no touch at all
      expect(g.check('https://some-movie-site.example.org/callback?code=1', 'https://login.microsoftonline.com/common/login'), isNull);
      expect(g.check('https://some-movie-site.example.org/callback?code=1', 'https://accounts.google.com/signin/oauth'), isNull);
    });
  });

  group('history and bookmarks search', () {
    const list = [WebEntry('https://a.com/x', 'Alpha page'), WebEntry('https://b.com/y', 'Beta')];
    test('filterWebEntries matches title or address, ignoring case', () {
      expect(filterWebEntries(list, '').length, 2);
      expect(filterWebEntries(list, 'alpha').single.url, 'https://a.com/x');
      expect(filterWebEntries(list, 'B.COM').single.title, 'Beta');
      expect(filterWebEntries(list, 'zzz'), isEmpty);
    });
  });
}
