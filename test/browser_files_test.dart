import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/browser/browser_library_screen.dart';
import 'package:vidora/features/browser/browser_store.dart';
import 'package:vidora/features/browser/file_detect.dart';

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

  group('web download hold ids', () {
    test('the event carries the download id and tab id', () {
      final d = WebDownload.fromEvent({'url': 'https://a.com/f.zip', 'downloadId': 7, 'tabId': 't3', 'filename': 'f.zip', 'size': 99, 'mime': 'application/zip'})!;
      expect(d.downloadId, '7');
      expect(d.tabId, 't3');
      expect(d.suggestedName, 'f.zip');
      expect(d.contentLength, 99);
      expect(d.mimeType, 'application/zip');
      expect(WebDownload.fromEvent({'url': 'https://a.com/f.zip'})!.downloadId, isNull);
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
