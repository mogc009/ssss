import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/browser/adblock/ad_block.dart';
import 'package:vidora/features/browser/site_profiles.dart';

void main() {
  late DateTime now;
  late AdGuard g;
  const page = 'https://directyp.org/movie/1';

  setUp(() {
    AdBlock.master = true;
    now = DateTime(2026, 1, 1, 12);
    g = AdGuard(clock: () => now);
  });

  void wait(int ms) => now = now.add(Duration(milliseconds: ms));

  test('ad hosts are always refused', () {
    expect(g.check('https://ads.doubleclick.net/x', page), NavBlock.adHost);
  });

  test('a jump to another site with no touch at all is a script: refused', () {
    expect(g.check('https://dead-host.example.xyz/landing', page), NavBlock.scriptJump);
    expect(g.shouldBlock('https://dead-host.example.xyz/landing', page), isTrue);
    expect(g.navBlocked, 1);
    expect(g.lastReason, NavBlock.scriptJump);
  });

  test('a tap on the player followed by a cross-site jump is refused', () {
    g.pageTap(player: true);
    wait(600);
    expect(g.check('https://promo.example.net/win', page), NavBlock.playerTap);
  });

  test('after the player window a plain tap with a normal host is let through', () {
    g.pageTap(player: true);
    wait(3000);
    expect(g.check('https://somewhere.example.net/page', page), isNull);
  });

  test('a tap on a real link to a site is allowed, with its redirect chain', () {
    g.pageTap(linkHost: 'www.other-site.com');
    expect(g.check('https://www.other-site.com/a', page), isNull);
    wait(1500);
    expect(g.check('https://cdn-redirect.other.org/b', page), isNull);
    expect(g.check('https://click.tracker.example/b?clickid=9', page), NavBlock.adPattern);
  });

  test('a typed address and what it redirects to are allowed for a while, then not', () {
    g.userAction();
    wait(3000);
    expect(g.check('https://new-domain.example.org/', page), isNull);
    wait(9000);
    expect(g.check('https://new-domain.example.org/', page), NavBlock.scriptJump);
  });

  test('same site, sign-in providers and the supported sites are never refused', () {
    expect(g.check('https://directyp.org/other', page), isNull);
    expect(g.check('https://www.directyp.org/other', page), isNull);
    expect(g.check('https://accounts.google.com/signin', page), isNull);
    expect(g.check('https://www.youtube.com/watch?v=abcdefghijk', page), isNull);
  });

  test('supported sites and non-http addresses are not touched', () {
    expect(g.check('https://dead-host.example.xyz/', 'https://www.tiktok.com/@a/video/1'), isNull);
    expect(g.check('intent://x', page), isNull);
    expect(g.check('https://dead-host.example.xyz/', page, mainFrame: false), isNull);
  });

  test('blocking off for the site lets everything through', () {
    AdBlock.master = false;
    expect(g.check('https://dead-host.example.xyz/', page), isNull);
  });

  test('a failed load right after a script jump counts as a redirect, after typing or a link tap it does not', () {
    expect(g.failureLooksLikeRedirect, isTrue);
    g.userAction();
    expect(g.failureLooksLikeRedirect, isFalse);
    wait(5000);
    expect(g.failureLooksLikeRedirect, isTrue);
    g.pageTap(linkHost: 'a.example.com');
    expect(g.failureLooksLikeRedirect, isFalse);
  });

  test('TikTok addresses are recognised', () {
    expect(isTiktokUrl('https://www.tiktok.com/@a/video/1'), isTrue);
    expect(isTiktokUrl('https://vm.tiktok.com/abc'), isTrue);
    expect(isTiktokUrl('https://example.com/tiktok.com'), isFalse);
    expect(isTiktokUrl(null), isFalse);
  });
}
