import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/core/safety/adult_guard.dart';
import 'package:vidora/features/browser/adblock/ad_hosts.dart';

void main() {
  test('the host sets exist and are not empty (a duplicate would not compile)', () {
    expect(kAdHosts.length, greaterThan(100));
    expect(kAllowHosts, isNotEmpty);
    expect(kSoftProfileHosts, isNotEmpty);
  });

  test('every host in the lists is lower case and has no scheme or path', () {
    for (final set in [kAdHosts, kAllowHosts, kSoftProfileHosts]) {
      for (final h in set) {
        expect(h, h.toLowerCase(), reason: h);
        expect(h.contains('/'), isFalse, reason: h);
        expect(h.contains(' '), isFalse, reason: h);
        expect(h.contains('.'), isTrue, reason: h);
      }
    }
  });

  test('the allow list never contains an adult host', () {
    for (final h in kAllowHosts) {
      expect(AdultGuard.isAdultHost(h), isFalse, reason: h);
    }
  });

  test('ad hosts are blocked, also their sub-domains', () {
    expect(isBlockedAdHost('doubleclick.net'), isTrue);
    expect(isBlockedAdHost('ads.doubleclick.net'), isTrue);
    expect(isBlockedAdHost('taboola.com'), isTrue);
    expect(isBlockedAdHost(''), isFalse);
  });

  test('the most specific entry wins over the allow list', () {
    expect(isBlockedAdHost('adservice.google.com'), isTrue);
    expect(isBlockedAdHost('www.google.com'), isFalse);
    expect(isBlockedAdHost('www.youtube.com'), isFalse);
    expect(isBlockedAdHost('r1---sn-abc.googlevideo.com'), isFalse);
    expect(isBlockedAdHost('example.com'), isFalse);
  });

  test('allow and soft profile lookups use parent domains', () {
    expect(isAllowedHost('m.youtube.com'), isTrue);
    expect(isAllowedHost('example.com'), isFalse);
    expect(isSoftProfileHost('m.youtube.com'), isTrue);
    expect(isSoftProfileHost('www.tiktok.com'), isTrue);
    expect(isSoftProfileHost('akwam.example'), isFalse);
  });

  test('registrableDomain handles common shapes', () {
    expect(registrableDomain('example.com'), 'example.com');
    expect(registrableDomain('a.b.example.com'), 'example.com');
    expect(registrableDomain('x.example.co.uk'), 'example.co.uk');
    expect(registrableDomain('WWW.Example.COM'), 'example.com');
  });
}
