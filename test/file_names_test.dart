import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/core/engine/file_names.dart';
import 'package:vidora/features/downloads/downloads_provider.dart';

void main() {
  group('Content-Disposition', () {
    test('plain and quoted filenames', () {
      expect(FileNames.fromDisposition('attachment; filename="report.pdf"'), 'report.pdf');
      expect(FileNames.fromDisposition('attachment; filename=report.pdf'), 'report.pdf');
      expect(FileNames.fromDisposition('inline; FILENAME="a b.zip"; size=3'), 'a b.zip');
      expect(FileNames.fromDisposition(r'attachment; filename="say \"hi\".txt"'), 'say hi .txt');
    });

    test('filename* (RFC 5987) wins and is percent-decoded as UTF-8', () {
      expect(
        FileNames.fromDisposition("attachment; filename=\"fallback.pdf\"; filename*=UTF-8''%D9%85%D9%84%D9%81%20%D9%85%D9%87%D9%85.pdf"),
        'ملف مهم.pdf',
      );
      expect(FileNames.fromDisposition("attachment; filename*=iso-8859-1''caf%E9.txt"), 'café.txt');
    });

    test('percent-encoded plain names and UTF-8 read as Latin-1', () {
      expect(FileNames.fromDisposition('attachment; filename="%D9%85%D9%84%D9%81.pdf"'), 'ملف.pdf');
      // "é" sent as UTF-8 bytes (C3 A9) but read as two Latin-1 characters
      expect(FileNames.fromDisposition('attachment; filename="caf\u00C3\u00A9.txt"'), 'café.txt');
    });

    test('no file name, or one that is only a path, gives null / the last segment', () {
      expect(FileNames.fromDisposition(null), isNull);
      expect(FileNames.fromDisposition(''), isNull);
      expect(FileNames.fromDisposition('attachment'), isNull);
      expect(FileNames.fromDisposition('attachment; filename="../../etc/passwd"'), 'passwd');
      expect(FileNames.fromDisposition(r'attachment; filename="C:\dir\file.zip"'), 'file.zip');
    });
  });

  group('names from addresses', () {
    test('last path segment, decoded', () {
      expect(FileNames.fromUrl('https://example.com/files/book.pdf?token=1'), 'book.pdf');
      expect(FileNames.fromUrl('https://example.com/a/%D9%85%D9%84%D9%81.zip'), 'ملف.zip');
      expect(FileNames.fromUrl('https://example.com/'), '');
    });

    test('a name carried in the query is preferred', () {
      expect(FileNames.fromUrl('https://example.com/download?id=7&filename=setup.exe'), 'setup.exe');
      expect(FileNames.fromUrl('https://example.com/get?file=https://x.y/z'), 'get');
    });

    test('clean removes unsafe characters and long names keep their extension', () {
      expect(FileNames.clean('a<b>:c|d?.txt'), 'a b c d .txt');
      expect(FileNames.clean('...hidden...'), 'hidden');
      final long = '${'x' * 200}.pdf';
      final c = FileNames.clean(long);
      expect(c.length, lessThanOrEqualTo(120));
      expect(c.endsWith('.pdf'), isTrue);
    });

    test('extension helpers', () {
      expect(FileNames.extOf('a.tar.gz'), 'gz');
      expect(FileNames.extOf('noext'), '');
      expect(FileNames.extOf('weird.ext name'), '');
      expect(FileNames.labelFor('x.APK'), 'APK');
      expect(FileNames.labelFor('x'), 'ملف');
      expect(FileNames.ensureExt('report', 'application/pdf'), 'report.pdf');
      expect(FileNames.ensureExt('report.docx', 'application/pdf'), 'report.docx');
      expect(FileNames.mimeFor('app.apk'), 'application/vnd.android.package-archive');
      expect(FileNames.mimeFor('data.unknown'), 'application/octet-stream');
    });
  });

  group('share links', () {
    test('Google Drive file links become direct download links', () {
      const id = '1AbCdEfGhIjKlMnOpQrStUvWxYz012345';
      const direct = 'https://drive.usercontent.google.com/download?id=$id&export=download&confirm=t';
      expect(DriveLink.normalize('https://drive.google.com/file/d/$id/view?usp=sharing'), direct);
      expect(DriveLink.normalize('https://drive.google.com/open?id=$id'), direct);
      expect(DriveLink.normalize('https://drive.google.com/uc?export=download&id=$id'), direct);
      // an address that already carries a confirm token is left alone
      const confirmed = 'https://drive.google.com/uc?export=download&confirm=abcd&id=$id';
      expect(DriveLink.normalize(confirmed), confirmed);
      expect(DriveLink.normalize('https://example.com/a.zip'), 'https://example.com/a.zip');
    });

    test('Dropbox previews become downloads', () {
      expect(DriveLink.normalize('https://www.dropbox.com/s/abc/file.pdf?dl=0'), 'https://www.dropbox.com/s/abc/file.pdf?dl=1');
      expect(DriveLink.normalize('https://www.dropbox.com/s/abc/file.pdf'), 'https://www.dropbox.com/s/abc/file.pdf?dl=1');
      expect(DriveLink.normalize('https://www.dropbox.com/s/abc/file.pdf?dl=1'), 'https://www.dropbox.com/s/abc/file.pdf?dl=1');
    });

    test('Drive virus-scan warning page: the download form is rebuilt as an address', () {
      const html = '''
<html><body><p>Google Drive can't scan this file for viruses.</p>
<form id="download-form" action="https://drive.usercontent.google.com/download" method="get">
<input type="hidden" name="id" value="FILEID123">
<input type="hidden" name="export" value="download">
<input type="hidden" name="confirm" value="t">
<input type="hidden" name="uuid" value="a&amp;b-1">
<input type="submit" value="Download anyway">
</form></body></html>''';
      expect(
        DriveLink.parseConfirm(html, 'https://drive.google.com/uc?export=download&id=FILEID123'),
        'https://drive.usercontent.google.com/download?id=FILEID123&export=download&confirm=t&uuid=a%26b-1',
      );
    });

    test('older warning page: a relative confirm link', () {
      const html = '<a href="/uc?export=download&amp;confirm=Xy12&amp;id=FILEID123">Download anyway</a>';
      expect(
        DriveLink.parseConfirm(html, 'https://drive.google.com/uc?export=download&id=FILEID123'),
        'https://drive.google.com/uc?export=download&confirm=Xy12&id=FILEID123',
      );
    });

    test('MediaFire page and unknown pages', () {
      const mf = '<a class="input popsok" href="https://download1234.mediafire.com/abc/file.zip" id="downloadButton">Download</a>';
      expect(DriveLink.parseConfirm(mf, 'https://www.mediafire.com/file/x/file.zip/file'), 'https://download1234.mediafire.com/abc/file.zip');
      expect(DriveLink.parseConfirm('<html>no link here</html>', 'https://example.com'), isNull);
    });
  });

  group('download rows', () {
    test('a direct file row round-trips and is kept out of the media list', () {
      final file = DownloadItem.fromJson({
        'id': '1',
        'title': 'report.pdf',
        'url': 'https://example.com/report.pdf',
        'label': 'PDF',
        'selector': 'file:1',
        'audio': false,
        'createdAt': 1,
        'status': 'done',
        'kind': 'file',
        'mime': 'application/pdf',
        'path': 'content://media/external/downloads/9',
      });
      final video = DownloadItem.fromJson({
        'id': '2',
        'title': 'clip',
        'url': 'https://example.com/v',
        'label': '720p',
        'selector': 'b',
        'audio': false,
        'createdAt': 2,
        'status': 'done',
      });
      expect(file.isFile, isTrue);
      expect(file.toJson()['kind'], 'file');
      expect(file.toJson()['mime'], 'application/pdf');
      expect(video.isFile, isFalse);
      expect(video.toJson().containsKey('kind'), isFalse);
      expect([file, video].media.map((d) => d.id), ['2']);
    });
  });
}
