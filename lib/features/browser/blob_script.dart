import 'dart:convert';

/// JS channel name the blob script posts to.
const String kBlobChannel = 'IbetooBlob';

/// Largest message the browser accepts from the page: one 384 KB piece is about 512 KB of base64.
const int kMaxBlobMessage = 900000;

/// A blob: address only exists inside its page. This script runs there, reads the blob and
/// posts it back in pieces of 384 KB (about 512 KB as base64), so no message is ever huge.
String blobFetchScript({required String url, required String id, required String name, String? mime}) {
  const body = r'''
(async function () {
  var U = __URL__, ID = __ID__, NAME = __NAME__, MIME = __MIME__;
  function send(o) { try { IbetooBlob.postMessage(JSON.stringify(o)); } catch (e) {} }
  try {
    var r = await fetch(U);
    var b = await r.blob();
    var mime = b.type || MIME || 'application/octet-stream';
    var STEP = 393216, n = Math.max(1, Math.ceil(b.size / STEP));
    for (var i = 0; i < n; i++) {
      var part = b.slice(i * STEP, Math.min(b.size, (i + 1) * STEP));
      var b64 = await new Promise(function (res, rej) {
        var fr = new FileReader();
        fr.onload = function () { var s = String(fr.result); res(s.slice(s.indexOf(',') + 1)); };
        fr.onerror = function () { rej(fr.error); };
        fr.readAsDataURL(part);
      });
      send({ t: 'chunk', id: ID, name: NAME, mime: mime, i: i, n: n, b64: b64, last: i === n - 1 });
    }
  } catch (e) { send({ t: 'err', id: ID, msg: String((e && e.message) || e) }); }
})();
''';
  return body
      .replaceFirst('__URL__', jsonEncode(url))
      .replaceFirst('__ID__', jsonEncode(id))
      .replaceFirst('__NAME__', jsonEncode(name))
      .replaceFirst('__MIME__', jsonEncode(mime ?? ''));
}

/// One message from the blob script: a piece of the file, or an error.
class BlobMessage {
  final String type; // chunk | err
  final String id, name, mime, b64, msg;
  final int index, count;
  final bool last;
  const BlobMessage({required this.type, this.id = '', this.name = '', this.mime = '', this.b64 = '', this.msg = '', this.index = 0, this.count = 1, this.last = false});

  static BlobMessage? tryParse(String message) {
    if (message.length > kMaxBlobMessage) return null;
    try {
      final d = jsonDecode(message);
      if (d is! Map) return null;
      final t = d['t'];
      if (t == 'err') return BlobMessage(type: 'err', id: '${d['id'] ?? ''}', msg: '${d['msg'] ?? ''}');
      if (t != 'chunk') return null;
      final b64 = d['b64'];
      final i = d['i'];
      if (b64 is! String || i is! int) return null;
      return BlobMessage(
        type: 'chunk',
        id: '${d['id'] ?? ''}',
        name: '${d['name'] ?? ''}',
        mime: '${d['mime'] ?? ''}',
        b64: b64,
        index: i,
        count: d['n'] is int ? d['n'] as int : 1,
        last: d['last'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}
