import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/browser/copy_link_guide.dart';

void main() {
  CopyLinkRoute r(String u) => classifyCopyLink(u);

  test('ordinary sites and YouTube stay in the browser', () {
    expect(r('https://example.com/'), CopyLinkRoute.browser);
    expect(r('https://www.google.com/search?q=x'), CopyLinkRoute.browser);
    expect(r('https://m.youtube.com/'), CopyLinkRoute.browser);
    expect(r('https://youtu.be/dQw4w9WgXcQ'), CopyLinkRoute.browser);
    expect(r('not a url'), CopyLinkRoute.browser);
  });

  test('platform home pages show the guide', () {
    for (final u in [
      'https://www.tiktok.com/',
      'https://www.instagram.com/',
      'https://m.facebook.com/',
      'https://x.com/',
      'https://www.reddit.com/',
      'https://www.tiktok.com/@someone',
      'https://www.instagram.com/someone/',
      'https://x.com/someone',
    ]) {
      expect(r(u), CopyLinkRoute.guide, reason: u);
    }
  });

  test('links to one video or post go to the download sheet', () {
    for (final u in [
      'https://www.tiktok.com/@u/video/7123456789012345678',
      'https://vm.tiktok.com/ZMabcdef/',
      'https://www.instagram.com/reel/Cabc123/',
      'https://www.instagram.com/p/Cabc123/',
      'https://www.facebook.com/watch/?v=123456',
      'https://fb.watch/abcd/',
      'https://x.com/u/status/1234567890',
      'https://twitter.com/u/status/1234567890',
      'https://www.reddit.com/r/x/comments/abc/title/',
      'https://vimeo.com/123456789',
      'https://soundcloud.com/artist/track',
    ]) {
      expect(r(u), CopyLinkRoute.download, reason: u);
    }
  });

  test('guideSiteFor knows hosts and subdomains only', () {
    expect(guideSiteFor('https://vm.tiktok.com/x')?.id, 'tiktok');
    expect(guideSiteFor('https://nottiktok.com/x'), isNull);
  });
}
