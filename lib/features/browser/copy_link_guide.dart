import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/engine/links.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/safety/adult_guard.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/brand_icons.dart';
import '../../core/widgets/components.dart';
import '../formats/format_sheet.dart';
import '../youtube/yt_channel_api.dart';

/// What the app does with an address: open it in the in-app browser, explain "copy the link", or go straight to the
/// quality sheet (the address is already one video / post).
enum CopyLinkRoute { browser, guide, download }

/// Social and video platforms are not opened in the in-app browser: their video is downloaded from its copied link.
class GuideSite {
  final String id, name, home;
  final List<String> hosts;
  final Color color;
  const GuideSite(this.id, this.name, this.home, this.hosts, this.color);
}

const kGuideSites = <GuideSite>[
  GuideSite('tiktok', 'TikTok', 'https://www.tiktok.com/', ['tiktok.com'], Color(0xFF111111)),
  GuideSite('facebook', 'Facebook', 'https://www.facebook.com/', ['facebook.com', 'fb.watch', 'fb.com'], Color(0xFF1877F2)),
  GuideSite('instagram', 'Instagram', 'https://www.instagram.com/', ['instagram.com'], Color(0xFFE1306C)),
  GuideSite('x', 'X', 'https://x.com/', ['x.com', 'twitter.com'], Color(0xFF14171A)),
  GuideSite('reddit', 'Reddit', 'https://www.reddit.com/', ['reddit.com', 'redd.it'], Color(0xFFFF4500)),
  GuideSite('snapchat', 'Snapchat', 'https://www.snapchat.com/', ['snapchat.com'], Color(0xFFF7C600)),
  GuideSite('pinterest', 'Pinterest', 'https://www.pinterest.com/', ['pinterest.com', 'pin.it'], Color(0xFFE60023)),
  GuideSite('threads', 'Threads', 'https://www.threads.net/', ['threads.net', 'threads.com'], Color(0xFF111111)),
  GuideSite('likee', 'Likee', 'https://likee.video/', ['likee.video', 'likee.com'], Color(0xFFB237FF)),
  GuideSite('twitch', 'Twitch', 'https://www.twitch.tv/', ['twitch.tv'], Color(0xFF9146FF)),
  GuideSite('dailymotion', 'Dailymotion', 'https://www.dailymotion.com/', ['dailymotion.com', 'dai.ly'], Color(0xFF0066DC)),
  GuideSite('vimeo', 'Vimeo', 'https://vimeo.com/', ['vimeo.com'], Color(0xFF1AB7EA)),
  GuideSite('soundcloud', 'SoundCloud', 'https://soundcloud.com/', ['soundcloud.com'], Color(0xFFFF5500)),
];

/// The guided site an address belongs to, or null (YouTube and every ordinary website).
GuideSite? guideSiteFor(String? url) {
  final h = Uri.tryParse((url ?? '').trim())?.host.toLowerCase() ?? '';
  if (h.isEmpty) return null;
  for (final s in kGuideSites) {
    for (final d in s.hosts) {
      if (h == d || h.endsWith('.$d')) return s;
    }
  }
  return null;
}

bool _isPost(GuideSite s, Uri u) {
  final h = u.host.toLowerCase();
  final segs = u.pathSegments.where((e) => e.isNotEmpty).toList();
  final p = '/${segs.join('/')}'.toLowerCase();
  switch (s.id) {
    case 'tiktok':
      if (h.startsWith('vm.') || h.startsWith('vt.')) return segs.isNotEmpty;
      return p.contains('/video/') || p.contains('/photo/') || (segs.isNotEmpty && segs.first == 't') || p.startsWith('/embed/');
    case 'instagram':
      return RegExp(r'^/(?:[^/]+/)?(reel|reels|p|tv|stories)/').hasMatch('$p/') && segs.length >= 2;
    case 'facebook':
      if (h == 'fb.watch' || h.endsWith('.fb.watch')) return segs.isNotEmpty;
      return p.startsWith('/watch') && u.queryParameters.containsKey('v') ||
          p.contains('/videos/') ||
          p.startsWith('/reel/') ||
          p.startsWith('/share/') ||
          p.contains('/posts/') ||
          p == '/photo' ||
          p == '/photo.php' ||
          p == '/permalink.php' ||
          p == '/story.php';
    case 'x':
      return p.contains('/status/');
    case 'reddit':
      if (h == 'redd.it' || h.endsWith('.redd.it')) return segs.isNotEmpty;
      return p.contains('/comments/') || p.contains('/s/');
    case 'snapchat':
      return p.contains('/spotlight/') || p.startsWith('/t/') || p.contains('/story/');
    case 'pinterest':
      if (h == 'pin.it' || h.endsWith('.pin.it')) return segs.isNotEmpty;
      return p.startsWith('/pin/');
    case 'threads':
      return p.contains('/post/');
    case 'likee':
      return p.contains('/v/') || p.contains('/video/');
    case 'twitch':
      if (h.startsWith('clips.')) return segs.isNotEmpty;
      return p.startsWith('/videos/') || p.contains('/clip/');
    case 'dailymotion':
      if (h == 'dai.ly' || h.endsWith('.dai.ly')) return segs.isNotEmpty;
      return p.startsWith('/video/');
    case 'vimeo':
      return RegExp(r'/\d{5,}').hasMatch(p);
    case 'soundcloud':
      return segs.length >= 2 && !const {'discover', 'you', 'search', 'stream', 'upload', 'charts'}.contains(segs.first);
  }
  return false;
}

/// Decides what to do with [url]: ordinary sites stay in the browser, a platform's home / profile page shows the
/// "copy the link" guide, and a link to one video or post goes straight to the download sheet.
CopyLinkRoute classifyCopyLink(String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null) return CopyLinkRoute.browser;
  final s = guideSiteFor(url);
  if (s == null) return CopyLinkRoute.browser;
  return _isPost(s, u) ? CopyLinkRoute.download : CopyLinkRoute.guide;
}

/// Routes [url] for a place that has a [context]: returns true when it handled the address itself
/// (guide or download sheet), false when the in-app browser should load it.
bool handleGuidedUrl(BuildContext context, String url) {
  final route = classifyCopyLink(url);
  if (route == CopyLinkRoute.browser) return false;
  final site = guideSiteFor(url)!;
  if (route == CopyLinkRoute.download) {
    showFormatSheet(context, url);
  } else {
    showCopyLinkGuide(context, site, url: url);
  }
  return true;
}

Future<void> showCopyLinkGuide(BuildContext context, GuideSite site, {String? url}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CopyLinkGuide(site: site, url: url),
  );
}

class _CopyLinkGuide extends StatefulWidget {
  final GuideSite site;
  final String? url;
  const _CopyLinkGuide({required this.site, this.url});
  @override
  State<_CopyLinkGuide> createState() => _CopyLinkGuideState();
}

class _CopyLinkGuideState extends State<_CopyLinkGuide> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 650))..forward();
  String? _hint;
  bool _opened = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _in.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the other app: the copied link is probably ready.
    if (state == AppLifecycleState.resumed && _opened) {
      _opened = false;
      _paste(auto: true);
    }
  }

  Future<void> _launch() async {
    _opened = true;
    await YtChannelApi.openLink(widget.site.home);
  }

  Future<void> _paste({bool auto = false}) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final check = checkLink(data?.text ?? '');
    final link = check.url;
    if (link != null && check.ok && !AdultGuard.isAdultUrl(link) && guideSiteFor(link) != null && classifyCopyLink(link) == CopyLinkRoute.download) {
      final nav = Navigator.of(context);
      final host = nav.context;
      nav.pop();
      showFormatSheet(host, link);
      return;
    }
    if (link != null && check.ok && !AdultGuard.isAdultUrl(link) && guideSiteFor(link) == null) {
      // any other valid media link also works
      final nav = Navigator.of(context);
      final host = nav.context;
      nav.pop();
      showFormatSheet(host, link);
      return;
    }
    if (auto) return;
    setState(() => _hint = (data?.text ?? '').trim().isEmpty
        ? 'الحافظة فاضية. انسخ رابط الفيديو الأول'
        : 'اللي في الحافظة مش رابط فيديو. افتح الفيديو واضغط «مشاركة» ثم «نسخ الرابط»');
  }

  Widget _step(int i, VIcon icon, String title, String sub, {Widget? action}) {
    final vk = context.vk;
    final begin = 0.12 * i;
    final anim = CurvedAnimation(parent: _in, curve: Interval(begin, (begin + 0.55).clamp(0.0, 1.0), curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: anim,
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 0.25), end: Offset.zero).animate(anim),
        child: Container(
          margin: const EdgeInsets.only(bottom: Sp.sm),
          padding: const EdgeInsets.all(Sp.md),
          decoration: BoxDecoration(
            color: vk.surfaceAlt,
            borderRadius: BorderRadius.circular(Rd.xl),
            border: Border.all(color: vk.separator),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: vk.primary, shape: BoxShape.circle),
              child: Text('$i', style: TextStyle(color: vk.onPrimary, fontWeight: FontWeight.w800, fontSize: 15)),
            ),
            const SizedBox(width: Sp.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Ico(icon, size: 18, color: vk.accent),
                  const SizedBox(width: Sp.xs + 2),
                  Expanded(child: Text(title, style: context.tt.titleSmall)),
                ]),
                const SizedBox(height: 2),
                Text(sub, style: context.tt.bodySmall?.copyWith(color: vk.textSecondary, height: 1.45)),
                if (action != null) ...[const SizedBox(height: Sp.sm), action],
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final s = widget.site;
    final known = const {'tiktok', 'facebook', 'instagram', 'x', 'reddit', 'soundcloud', 'vimeo', 'dailymotion', 'twitch'}.contains(s.id);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        decoration: BoxDecoration(
          color: vk.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(context).viewInsets.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(
                child: Container(width: 40, height: 4, decoration: BoxDecoration(color: vk.separator, borderRadius: BorderRadius.circular(2))),
              ),
              const SizedBox(height: Sp.lg),
              ScaleTransition(
                scale: CurvedAnimation(parent: _in, curve: const Interval(0, 0.5, curve: Curves.elasticOut)),
                child: Center(
                  child: known
                      ? SiteLogo(s.id, size: 64)
                      : Container(
                          width: 64,
                          height: 64,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: s.color, borderRadius: BorderRadius.circular(18)),
                          child: Text(s.name.characters.first, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
                        ),
                ),
              ),
              const SizedBox(height: Sp.md),
              Text('حمّل من ${s.name} بالنسخ واللصق', textAlign: TextAlign.center, style: context.tt.titleLarge),
              const SizedBox(height: Sp.xs),
              Text('${s.name} مبيشتغلش جوه المتصفح. انسخ رابط الفيديو وإحنا نكمّل',
                  textAlign: TextAlign.center, style: context.tt.bodyMedium?.copyWith(color: vk.textSecondary)),
              const SizedBox(height: Sp.lg),
              _step(
                1,
                VI.open_in_new_rounded,
                'افتح ${s.name}',
                'من تطبيقه لو متسطّب، أو من موقعه.',
                action: VkButton(label: 'افتح ${s.name}', icon: VI.open_in_new_rounded, mode: VkButtonMode.secondary, expand: false, height: 38, onPressed: _launch),
              ),
              _step(2, VI.share_rounded, 'انسخ رابط الفيديو', 'على الفيديو اضغط «مشاركة» ثم «نسخ الرابط».'),
              _step(3, VI.download_rounded, 'ارجع لـ ibetoo', 'هتلاقي الرابط جاهز، وبنفتحلك شاشة التحميل تلقائيًا.'),
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                child: _hint == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(bottom: Sp.sm),
                        child: Row(children: [
                          Ico(VI.info_outline_rounded, size: 18, color: vk.warning),
                          const SizedBox(width: Sp.sm),
                          Expanded(child: Text(_hint!, style: context.tt.bodySmall?.copyWith(color: vk.warning))),
                        ]),
                      ),
              ),
              const SizedBox(height: Sp.xs),
              VkButton(label: 'ألصق الرابط من الحافظة', icon: VI.content_paste_rounded, onPressed: _paste),
            ]),
          ),
        ),
      ),
    );
  }
}
