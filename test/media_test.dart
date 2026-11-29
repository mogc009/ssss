import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/core/engine/engine.dart';
import 'package:vidora/core/engine/links.dart';

void main() {
  test('extracts a shared URL from Arabic text', () {
    expect(extractMediaLink('شوف ده https://example.com/a?v=1، دلوقتي'), 'https://example.com/a?v=1');
    expect(extractMediaLink('كلام عادي'), isNull);
    expect(extractMediaLink('https://'), isNull);
  });
  test('orders distinct video heights and includes audio', () {
    final info=MediaInfo.fromJson({'formats':[
      {'height':360,'vcodec':'h264'}, {'height':720,'vcodec':'h264'},
      {'height':360,'vcodec':'h264'}, {'vcodec':'none','acodec':'aac'}]},'https://example.com');
    expect(info.options.map((o)=>o.label),['720p','360p','MP3 صوت']);
  });
}
