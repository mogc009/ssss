// Built-in lists for the in-app ad blocker: advertising, popunder and tracking domains
// (matched by suffix), and hosts that must never be blocked.

import 'ad_hosts_extra.dart';

const Set<String> kAdHosts = {
  // Google / big ad networks,
  'doubleclick.net', 'googlesyndication.com', 'googleadservices.com', 'adservice.google.com', 'googletagservices.com',
  'google-analytics.com', 'googletagmanager.com', 'adsense.google.com', 'pagead2.googlesyndication.com', 'admob.com',
  'adnxs.com', 'adsrvr.org', 'amazon-adsystem.com', 'advertising.com', 'adform.net', 'criteo.com', 'criteo.net',
  'rubiconproject.com', 'pubmatic.com', 'openx.net', 'casalemedia.com', 'indexww.com', 'smartadserver.com',
  'sharethrough.com', 'triplelift.com', 'teads.tv', 'media.net', 'bidswitch.net', 'contextweb.com', 'lijit.com',
  'sovrn.com', 'yieldmo.com', 'gumgum.com', '33across.com', 'sonobi.com', 'spotxchange.com', 'springserve.com',
  'adition.com', 'adscale.de', 'improvedigital.com', 'bidtheatre.com', 'yieldlab.net', 'mathtag.com', 'turn.com',
  'exelator.com', 'bluekai.com', 'krxd.net', 'demdex.net', 'rlcdn.com', 'agkn.com', 'adsymptotic.com', 'tapad.com',
  'scorecardresearch.com', 'quantserve.com', 'quantcount.com', 'chartbeat.net', 'chartbeat.com', 'newrelic.com',
  'moatads.com', 'adsafeprotected.com', 'doubleverify.com', 'serving-sys.com', 'flashtalking.com', 'innovid.com',
  // native / content recommendation,
  'taboola.com', 'outbrain.com', 'mgid.com', 'revcontent.com', 'zemanta.com', 'content.ad', 'adblade.com',
  'nativeads.com', 'nativo.com', 'ligatus.com', 'plista.com', 'adskeeper.com', 'adskeeper.co.uk', 'jubna.com',
  'dable.io', 'engageya.com', 'clickio.com', 'rcmd.ru',
  // popunder / pop-up / push networks (typical of video and download sites),
  'popads.net', 'popcash.net', 'propellerads.com', 'propellerclick.com', 'onclickads.net', 'onclasrv.com',
  'onclkds.com', 'exoclick.com', 'exosrv.com', 'exdynsrv.com', 'exoticads.com', 'juicyads.com', 'adsterra.com',
  'adsterratools.com', 'clickadu.com', 'clickaine.com', 'hilltopads.net', 'hilltopads.com', 'trafficjunky.net',
  'trafficjunky.com', 'adcash.com', 'adcash-ads.com', 'a-ads.com', 'ad-maven.com', 'admaven.com', 'popmyads.com',
  'popunder.net', 'pop-under.ru', 'poperblocker.com', 'push-notification.net', 'pushwoosh.com', 'pushprofit.net',
  'pushengage.com', 'pushcrew.com', 'pushnami.com', 'webpushr.com', 'izooto.com', 'subscribers.com', 'sendpulse.com',
  'notix.io', 'richpush.co', 'evadav.com', 'monetag.com', 'pushmonetization.com', 'adspyglass.com', 'adxpansion.com',
  'adtng.com', 'adtrace.org', 'bidvertiser.com', 'clicksor.com', 'clicksor.net', 'infolinks.com', 'adf.ly',
  'ad.fly', 'shorte.st', 'sh.st', 'linkbucks.com', 'bc.vc', 'adfoc.us', 'ouo.io', 'exe.io', 'exey.io',
  'ero-advertising.com', 'plugrush.com', 'tubecorporate.com', 'adxxx.com', 'realsrv.com', 'tsyndicate.com',
  'syndication.exoclick.com', 'clickmeter.com', 'trackingclick.net', 'toroadvertising.com', 'zeropark.com',
  'zeroredirect.com', 'mobtrk.com', 'rtbsystem.com', 'rtbadshubs.com', 'adexchangeprediction.com',
  'ad-delivery.net', 'adsco.re', 'adspeed.net', 'ads.com', 'advertserve.com', 'adbooth.com', 'adhese.com',
  'adnetwork.net', 'adreactor.com', 'adtech.de', 'adtechus.com', 'tracking.net', 'clkrev.com', 'clkmon.com',
  'bannerflow.com', 'bannersnack.com', 'bnserving.com', 'displayads.com', 'displaymarketplace.com',
  'cpmstar.com', 'cpalead.com', 'cpagrip.com', 'cpx.to', 'clickdealer.com', 'clickwork7.com', 'adk2.com',
  'adk2x.com', 'adrta.com', 'aff-ad.com', 'affiliate-b.com', 'afftrack.com', 'adgoi.com', 'adgoal.net',
  'yllix.com', 'ylx-1.com', 'ylx-2.com', 'ylx-3.com', 'ylx-4.com', 'clickfuse.com', 'clickfuel.com',
  'smartyads.com', 'adsupply.com', 'dsp.com', 'dspmega.com', 'adbit.co', 'adbinaries.com',
  'bitads.net', 'coinzilla.com', 'coinzillatag.com', 'a-ads.net', 'cointraffic.io', 'bitmedia.io',
  // redirectors and tracking that hijack clicks,
  'go2jump.org', 'go2cloud.org', 'go2affise.com', 'trk.link', 'trkn.us', 'trck.me', 'tkmk.net', 'prfct.cc',
  'trafficfactory.biz', 'trafficstars.com', 'tsyndicate.net', 'adverticum.net', 'oclasrv.com', 'ojrq.net',
  'redirectingat.com', 'viglink.com', 'skimresources.com', 'linksynergy.com', 'awin1.com', 'shareasale.com',
  'dpbolvw.net', 'jdoqocy.com', 'tkqlhce.com', 'anrdoezrs.net', 'kqzyfj.com', 'clickbank.net', 'jvzoo.com',
  // analytics / session tracking,
  'histats.com', 'statcounter.com', 'hotjar.com', 'hotjar.io', 'mouseflow.com', 'crazyegg.com', 'fullstory.com',
  'luckyorange.com', 'inspectlet.com', 'clicky.com', 'mixpanel.com', 'segment.io', 'segment.com', 'amplitude.com',
  'heapanalytics.com', 'matomo.cloud', 'mc.yandex.ru', 'counter.yadro.ru', 'top.mail.ru',
  'liveinternet.ru', 'cnzz.com', 'umeng.com', 'mediaplex.com', 'revsci.net', 'omtrdc.net', '2o7.net',
  'facebook.net', 'connect.facebook.net', 'analytics.twitter.com', 'ads-twitter.com', 'ads.linkedin.com',
  'px.ads.linkedin.com', 'analytics.tiktok.com', 'ads.tiktok.com', 'business-api.tiktok.com',
  'bat.bing.com', 'clarity.ms', 'ads.pinterest.com', 'snap.licdn.com', 'sc-static.net',
  'branch.io', 'appsflyer.com', 'adjust.com', 'kochava.com', 'singular.net',
  // misc ad and scam hosts commonly injected into free video sites,
  'adspixiangon.com', 'cdn.adsafeprotected.com', 'adsbygoogle.com', 'adserverplus.com', 'adtelligent.com',
  'adnium.com', 'adocean.pl', 'gemius.pl', 'gemius.com', 'adriver.ru', 'between.digital', 'otm-r.com',
  'ad-score.com', 'hb.adscale.de', 'cdn.tapjoy.com', 'tapjoy.com', 'applovin.com', 'ironsrc.com',
  'unityads.unity3d.com', 'vungle.com', 'chartboost.com', 'inmobi.com', 'mopub.com', 'startapp.com',
  'smaato.net', 'smaato.com', 'mobfox.com', 'millennialmedia.com', 'adcolony.com', 'fyber.com',
  'pushails.com', 'pushmewow.com', 'thecoolads.com', 'bestadbid.com', 'adsmeasurement.com',
  'onesignal.com', 'adprovider.net', 'imasdk.googleapis.com',
  'betweendigital.com', 'wwads.cn', 'vidoomy.com', 'vidazoo.com', 'vidcrunch.com', 'videoo.tv',
  'lkqd.net', 'lkqd.com', 'spotible.com', 'tremorhub.com', 'tremormedia.com', 'adaptv.advertising.com',
  'brightcove-ads.com', 'jwpltx.com', 'jwpsrv.com', 'ssp.yahoo.com', 'gemini.yahoo.com', 'ads.yahoo.com',
  'analytics.yahoo.com', 'pixel.quantserve.com', 'sb.scorecardresearch.com', 'beacon.krxd.net',
  'ib.adnxs.com', 'secure.adnxs.com', 'cdn.taboola.com', 'trc.taboola.com', 'widgets.outbrain.com',
  'jsc.mgid.com', 'servicer.mgid.com', 'c.mgid.com', 'rtb.com', 'adsrvmedia.net', 'adsrvmedia.com',
  'betrad.com', 'evidon.com', 'trustarc.com', 'cookielaw.org', 'cookiepro.com',
};

/// Hosts that are never blocked: video playback, the supported sites' own domains and
/// sign-in providers. Checked before the block list so a wrong entry cannot break a site.
const Set<String> kAllowHosts = {
  'youtube.com', 'youtu.be', 'googlevideo.com', 'ytimg.com', 'ggpht.com', 'youtube-nocookie.com',
  'googleusercontent.com', 'gstatic.com', 'google.com', 'accounts.google.com', 'googleapis.com', 'gvt1.com',
  'tiktok.com', 'tiktokcdn.com', 'tiktokcdn-us.com', 'tiktokv.com', 'byteoversea.com', 'ibytedtos.com', 'muscdn.com',
  'facebook.com', 'fbcdn.net', 'fb.com', 'fbsbx.com', 'instagram.com', 'cdninstagram.com',
  'twitter.com', 'x.com', 'twimg.com', 't.co',
  'vimeo.com', 'vimeocdn.com', 'soundcloud.com', 'sndcdn.com', 'twitch.tv', 'ttvnw.net', 'jtvnw.net',
  'dailymotion.com', 'dmcdn.net', 'reddit.com', 'redd.it', 'redditmedia.com', 'redditstatic.com',
  'cloudflare.com', 'cloudflarestream.com', 'cloudfront.net', 'akamaihd.net', 'akamaized.net', 'fastly.net',
  'jsdelivr.net', 'unpkg.com', 'cdnjs.cloudflare.com', 'bootstrapcdn.com', 'fontawesome.com',
  'apple.com', 'microsoft.com', 'live.com', 'github.com', 'wikipedia.org', 'archive.org',
  'paypal.com', 'stripe.com', 'recaptcha.net',
  // sign-in providers ("Sign in with ..."): their pages and the redirect back are never ad redirects
  'microsoftonline.com', 'okta.com', 'auth0.com', 'linkedin.com', 'discord.com',
};

/// Sites with their own anti-ad machinery and complex players: only the light rules
/// (pop-up guard) run there, so playback is never touched.
const Set<String> kSoftProfileHosts = {
  'youtube.com', 'youtu.be', 'tiktok.com', 'facebook.com', 'fb.com', 'instagram.com', 'twitter.com', 'x.com',
  'vimeo.com', 'soundcloud.com', 'twitch.tv', 'dailymotion.com', 'reddit.com', 'google.com', 'github.com',
  'wikipedia.org', 'archive.org', 'apple.com', 'microsoft.com', 'live.com', 'paypal.com',
  'microsoftonline.com', 'okta.com', 'auth0.com', 'linkedin.com', 'discord.com',
};

/// Walks the host up its parent domains (a.b.example.com -> b.example.com -> example.com) and
/// returns how many labels were stripped before [set] matched, or -1 when it never does.
int _depth(String host, Set<String> set) {
  var h = host.toLowerCase();
  var d = 0;
  while (true) {
    if (set.contains(h)) return d;
    final i = h.indexOf('.');
    if (i < 0) return -1;
    h = h.substring(i + 1);
    d++;
  }
}

bool _inSet(String host, Set<String> set) => _depth(host, set) >= 0;

bool isAllowedHost(String host) => _inSet(host, kAllowHosts);

/// True for an advertising or tracking host. The most specific entry wins, so
/// adservice.google.com is blocked even though google.com is allowed, and a tie goes to the allow list.
bool isBlockedAdHost(String host) {
  if (host.isEmpty) return false;
  var ad = _depth(host, kAdHosts);
  for (final extra in const [kAdultAdHosts, kGamblingAdHosts]) {
    final d = _depth(host, extra);
    if (d >= 0 && (ad < 0 || d < ad)) ad = d;
  }
  if (ad < 0) return false;
  final allow = _depth(host, kAllowHosts);
  return allow < 0 || ad < allow;
}

bool isSoftProfileHost(String host) => _inSet(host, kSoftProfileHosts);

/// Approximate registrable domain (example.com, example.co.uk) without a public-suffix list.
String registrableDomain(String host) {
  final parts = host.toLowerCase().split('.');
  if (parts.length <= 2) return host.toLowerCase();
  const second = {'co', 'com', 'org', 'net', 'gov', 'edu', 'ac'};
  final last = parts.last;
  if (last.length == 2 && second.contains(parts[parts.length - 2]) && parts.length >= 3) {
    return parts.sublist(parts.length - 3).join('.');
  }
  return parts.sublist(parts.length - 2).join('.');
}
