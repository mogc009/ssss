/// Betting, gambling and casino sites. Always blocked, like adult sites: navigating to, searching for or downloading
/// from them shows the warning sheet. Pure data + logic; the sheet lives in adult_warning.dart.
library;

class GamblingData {
  GamblingData._();

  /// Known betting/casino domains (suffix match). Mirrors and app-download pages included.
  static const Set<String> domains = {
  '1xbet.com', '1xbet.org', '1xbet.net', '1xbet.mobi', '1xbet.africa', '1xbet.cm', '1xbet.ci', '1xbet.sn',
  '1xbet.ug', '1xbet.ke', '1xbet.tz', '1xbet.gh', '1xbet.ng', '1xbet.ma', '1xbet.dz', '1xbet.tn', '1xbet.sa',
  '1xbet.eg', '1xbet.kz', '1xbet.by', '1xbet.ru', '1xbet.pk', '1xbet.bd', '1xbet.in', '1xbet.lk', '1xbet.az',
  '1xbet.uz', '1xbet.am', '1xbet.gr', '1xbet.pl', '1xbet.fr', '1xbet.es', '1xbet.pt', '1xbet.ro', '1xbet.bg',
  '1xbet.cd', '1xbet.mg', '1xbet.ml', '1xbet.bf', '1xbet.bj', '1xbet.tg', '1xbet.ga', '1xbet.td', '1xbet.kg',
  '1xbet.md', '1xbet.tj', '1xbet.tm', '1xbet.pe', '1xbet.mx', '1xbet.ar', '1xbet.co', '1xbet.cl', '1xbet.ec',
  '1xbet.bo', '1xbet.py', '1xbet.uy', '1xbet.ve', '1xlite.com', '1xlite.org', '1xlite.net', '1x-bet.com',
  '1xbit.com', '1xbetegypt.com', '1xbet-egypt.com', '1xbet-eg.com', '1xbetarabic.com', '1xbet-ar.com',
  '1xbetapk.com', '1xbetapp.com', '1xbet-apk.com', '1xbetdownload.com', '1xbetmobile.com', '1xbetlogin.com',
  '1xbetpromo.com', '1xbetpromocode.com', '1xbetbonus.com', '1xbetmaroc.com', '1xbet-maroc.com', '1xbetalgerie.com',
  '1xbet-algerie.com', '1xbettunisie.com', '1xbetsaudi.com', '1xcasino.com', '1xgames.com', '1xslots.com',
  '1xzone.com', '1xwin.com', '1x2bet.com', '1xstavka.ru', '1xstavka.com', '1xtoto.com', '1xbetagent.com',
  'melbet.com', 'melbet.org', 'melbet.net', 'melbet.eg', 'melbet.ma', 'melbet.dz', 'melbet.tn', 'melbet.sa',
  'melbet.ng', 'melbet.ke', 'melbet.cm', 'melbet.sn', 'melbet.ci', 'melbet.africa', 'melbet.mobi', 'melbet.in',
  'melbet.bd', 'melbet.pk', 'melbet.kz', 'melbet.ru', 'melbet.by', 'melbetegypt.com', 'melbet-egypt.com',
  'melbetapk.com', 'melbetapp.com', 'melbet-apk.com', 'melbetpromo.com', 'melbetmobile.com', 'melbetcasino.com',
  'melbet-casino.com', 'megapari.com', 'megapari.org', 'megapari.net', 'megapari.eg', 'megapari.ma',
  'megapari.africa', 'megaparia.com', 'megapari-apk.com', 'megaparipromo.com', 'linebet.com', 'linebet.org',
  'linebet.net', 'linebet.eg', 'linebet.ma', 'linebet.africa', 'linebet.bd', 'linebet.in', 'linebetapk.com',
  'linebet-apk.com', 'linebetapp.com', 'linebetpromo.com', 'betwinner.com', 'betwinner.org', 'betwinner.net',
  'betwinner1.com', 'betwinner.africa', 'betwinner.eg', 'betwinner.ma', 'betwinner.ng', 'betwinner.ke',
  'betwinner.sn', 'betwinner.cm', 'betwinner.ci', 'betwinnerapk.com', 'betwinner-apk.com', 'betwinnerapp.com',
  'betwinner.mobi', 'betwinnerpromo.com', '22bet.com', '22bet.org', '22bet.net', '22bet.co.ke', '22bet.ng',
  '22bet.ma', '22bet.eg', '22bet.africa', '22bet.mobi', '22betapk.com', '22bet-apk.com', '22betapp.com',
  'mostbet.com', 'mostbet.org', 'mostbet.net', 'mostbet.eg', 'mostbet.ma', 'mostbet.in', 'mostbet.pk', 'mostbet.bd',
  'mostbet.kz', 'mostbet.az', 'mostbet.uz', 'mostbet.africa', 'mostbet.mobi', 'mostbetapk.com', 'mostbet-apk.com',
  'mostbetapp.com', 'mostbet-eg.com', 'mostbet-casino.com', 'mostbetcasino.com', 'paripesa.com', 'paripesa.org',
  'paripesa.net', 'paripesa.eg', 'paripesa.ma', 'paripesa.africa', 'paripesa.mobi', 'paripesaapk.com',
  'paripesa-apk.com', 'parimatch.com', 'parimatch.net', 'parimatch.org', 'parimatch.in', 'parimatch.ng',
  'parimatch.ke', 'parimatch.co.tz', 'parimatch.africa', 'parimatch.kz', 'parimatch.by', 'parimatch.ru',
  'parimatch.ua', 'parimatch.bd', 'parimatch.pk', 'parimatch-eg.com', 'parimatch-in.com', 'pari-match.com',
  'betway.com', 'betway.co.za', 'betway.co.ke', 'betway.co.zm', 'betway.co.tz', 'betway.com.gh', 'betway.com.ng',
  'betway.co.ug', 'betway.in', 'betway.africa', 'bet365.com', 'bet365.es', 'bet365.it', 'bet365.dk', 'bet365.gr',
  'bet365.com.au', 'bet365.net', 'bet365.org', 'bet-365.com', 'bet365apk.com', '888casino.com', '888sport.com',
  '888poker.com', '888.com', '888.es', '888.it', '888.net', '888casino.net', '888sports.com', 'stake.com',
  'stake.us', 'stake.bet', 'stake.games', 'stake.ac', 'stake.bz', 'stake.pet', 'stake.mba', 'stake.jp', 'stake.cm',
  'stake.ng', 'stake.africa', 'stake1.com', 'stake2.com', 'stake3.com', 'stake4.com', 'stakecommunity.com',
  'stakeapp.com', 'stake-casino.com', 'bc.game', 'bcgame.com', 'bc.fun', 'bcgame.sk', 'bcgame.cc', 'bcgame.top',
  'bcgame.me', 'bc-game.com', 'bcgame-apk.com', 'bcgameapp.com', 'pin-up.com', 'pin-up.bet', 'pin-up.casino',
  'pin-up.com.tr', 'pin-up.ua', 'pin-up.in', 'pin-up.pk', 'pin-up.bd', 'pin-up.kz', 'pin-up.az', 'pin-up.uz',
  'pin-up.pe', 'pin-up.mx', 'pin-up.cl', 'pinup.bet', 'pinup.casino', 'pinup.com', 'pinup.in', 'pinup.pk',
  'pinup.kz', 'pinup.az', 'pinup.uz', 'pinup-casino.com', 'pinupcasino.com', 'pinupbet.com', 'pinup-bet.com',
  'pinup-apk.com', 'pinup-app.com', 'pinup.africa', 'pinup.eg', 'pinup.ma', 'pin-up.eg', 'pin-up.ma', '1win.com',
  '1win.org', '1win.net', '1win.in', '1win.pk', '1win.bd', '1win.eg', '1win.ma', '1win.africa', '1win.mobi',
  '1win.pro', '1win.fyi', '1win.tv', '1win.run', '1win.fun', '1win.cc', '1win.site', '1win.xyz', '1win.io',
  '1win.cm', '1win.ci', '1win.sn', '1win.ng', '1win.ke', '1win.kz', '1win.uz', '1win.az', '1win.tr', '1win.gr',
  '1win.pe', '1win.mx', '1win.cl', '1win.co', '1win.bo', '1win.br', '1win.ar', '1win-apk.com', '1winapk.com',
  '1winapp.com', '1win-app.com', '1winbet.com', '1win-bet.com', '1wincasino.com', '1win-casino.com',
  '1winofficial.com', '1winpromo.com', '1win-promo.com', '1winegypt.com', '1win-egypt.com', '1winmaroc.com',
  'betandyou.com', 'betandyou.org', 'betandyou.net', 'betandyou.eg', 'betandyou.ma', 'betandyou.africa',
  'betandyou.mobi', 'betandyouapk.com', 'helabet.com', 'helabet.org', 'helabet.net', 'helabet.africa', 'helabet.eg',
  'helabet.ma', 'helabet.mobi', 'helabetapk.com', 'helabet-apk.com', 'baji999.com', 'baji.live', 'baji.bet',
  'baji.sport', 'baji.com', 'baji-bd.com', 'bajilive.com', 'baji365.com', 'baji.vip', 'bajiapp.com', 'bajiapk.com',
  'betfair.com', 'betfair.es', 'betfair.it', 'betfair.dk', 'betfair.se', 'betfair.com.au', 'betfair.net',
  'betfairpoker.com', 'betfaircasino.com', 'unibet.com', 'unibet.co.uk', 'unibet.fr', 'unibet.it', 'unibet.se',
  'unibet.dk', 'unibet.be', 'unibet.ro', 'unibet.nl', 'unibet.eu', 'unibet.net', 'unibetsports.com', 'bwin.com',
  'bwin.es', 'bwin.it', 'bwin.fr', 'bwin.de', 'bwin.be', 'bwin.net', 'bwin.org', 'bwin.party', 'bwinpoker.com',
  'dafabet.com', 'dafabet.net', 'dafabet.org', 'dafabet.in', 'dafabet.co', 'dafabet.asia', 'dafabet.pk',
  'dafabet.bd', 'dafabet.lk', 'dafabet-in.com', 'dafabetapk.com', 'fun88.com', 'fun88.net', 'fun88.org', 'fun88.in',
  'fun88.asia', 'fun88.cn', 'fun88.co', 'fun88.vn', 'fun88-in.com', 'fun88app.com', 'fun88apk.com',
  'vulkanvegas.com', 'vulkan.bet', 'vulkanbet.com', 'vulkancasino.com', 'vulkan-casino.com', 'vulkan.casino',
  'vulkan-vegas.com', 'vulkangames.com', 'vulkan24.com', 'vulkan777.com', 'vulkanvegas.net', 'vulkanvegas.org',
  'vulkanvegas.co', 'vulkanvegas.eg', 'vulkanvegas.ma', 'vulkanvegas.in', 'slotv.com', 'slotsmillion.com',
  'slotslv.com', 'slotocash.com', 'slotsofvegas.com', 'slotland.com', 'slots.lv', 'slots.com', 'slotsheaven.com',
  'spinpalace.com', 'spincasino.com', 'spinsamurai.com', 'spinbetter.com', 'spinbetter.org', 'spinbetter.net',
  'spinbetter.africa', 'spinbetter.in', 'betsson.com', 'betsson.net', 'betsson.org', 'betsafe.com', 'nordicbet.com',
  'leovegas.com', 'leovegas.net', 'leovegasaffiliates.com', 'williamhill.com', 'williamhill.net', 'williamhill.es',
  'williamhill.it', 'williamhill.us', 'williamhillcasino.com', 'williamhillpoker.com', 'ladbrokes.com',
  'ladbrokes.be', 'ladbrokes.au', 'ladbrokes.co.uk', 'coral.co.uk', 'paddypower.com', 'paddypower.net', 'skybet.com',
  'bet9ja.com', 'bet9ja.net', 'betking.com', 'betking.ng', 'sportybet.com', 'sportybet.ng', 'sportybet.co.ke',
  'sportybet.com.gh', 'sportybet.co.tz', 'sportybet.co.ug', 'sportybet.africa', 'nairabet.com', 'nairabet.ng',
  'bangbet.com', 'bangbet.ng', 'bangbet.africa', 'bet9ja-ng.com', 'betnaija.com', 'betika.com', 'betika.co.ke',
  'betika.com.tz', 'betika.co.tz', 'betika.africa', 'odibets.com', 'odibets.co.ke', 'kwikbet.co.ke',
  'mozzartbet.com', 'mozzartbet.co.ke', 'mozzartbet.com.ng', 'mozzartbet.com.tz', 'betlion.co.ke', 'betpawa.com',
  'betpawa.co.ke', 'betpawa.ug', 'betpawa.ng', 'betpawa.com.gh', 'premierbet.com', 'premierbet.africa',
  'premierbet.ng', 'premierbet.cm', 'premierbet.cd', 'melbetcm.com', 'melbetgh.com', 'melbetuz.com', '1xbetuz.com',
  '1xbetaz.com', '1xbetsn.com', '1xbetci.com', 'betano.com', 'betano.pt', 'betano.ro', 'betano.gr', 'betano.bg',
  'betano.de', 'betano.com.br', 'betano.mx', 'betano.ng', 'betano.co.ke', 'bet-at-home.com', 'tipico.com',
  'tipico.de', 'tipico.it', 'tipsport.cz', 'tipsport.sk', 'fortuna.cz', 'fortuna.sk', 'fortuna.pl', 'sts.pl',
  'totolotek.pl', 'superbet.pl', 'superbet.ro', 'superbet.rs', 'superbet.com', 'superbet.com.br', 'betfred.com',
  'betvictor.com', '10bet.com', '10bet.co.uk', '10bet.net', '10bet.eu', '10bet.africa', '12bet.com', '12bet.net',
  '12bet.co', '188bet.com', '188bet.net', '188bet.co.uk', '188bet.asia', '188bet.org', '188-bet.com', 'm88.com',
  'm88.net', 'm88.asia', 'm88.org', 'm88mansion.com', 'w88.com', 'w88.net', 'w88.asia', 'w88club.com', 'sbobet.com',
  'sbobet.net', 'sbobet.org', 'sbobet.asia', 'sbobet-asia.com', 'sbobet888.com', 'sbo.com', 'sbotop.com',
  'ibcbet.com', 'ibc-bet.com', 'bet188.com', 'bet188.net', 'betvictor.net', 'betvictor.org', 'betmgm.com',
  'betmgm.net', 'betmgm.co.uk', 'betmgm.mx', 'betmgm.ca', 'draftkings.com', 'draftkings.net', 'fanduel.com',
  'fanduel.net', 'caesars.com', 'caesarscasino.com', 'caesarssportsbook.com', 'pointsbet.com', 'pointsbet.com.au',
  'pointsbet.net', 'pointsbet.ca', 'pointsbet.org', 'betrivers.com', 'rushstreet.com', 'barstoolsportsbook.com',
  'espnbet.com', 'thescorebet.com', 'casumo.com', 'casumo.net', 'casumo.org', 'mrgreen.com',
  'mrgreen.net', 'mrgreen.org', 'casinoeuro.com', 'casinoeuro.net', 'casinoeuro.org', 'videoslots.com',
  'videoslots.net', 'videoslots.org', 'mrq.com', 'mrq.net', 'mansion.com', 'mansioncasino.com', 'mansion.net',
  'bovada.lv', 'bovada.net', 'bovada.com', 'bodog.com', 'bodog.eu', 'bodog.net', 'betonline.ag', 'betonlineag.com',
  'betonline.net', 'betonline.org', 'mybookie.ag', 'mybookie.com', 'sportsbetting.ag', 'sportsbetting.com',
  'sportsbetting.net', 'everygame.eu', 'everygame.com', 'ignitioncasino.eu', 'ignitioncasino.net',
  'ignitioncasino.com', 'cafecasino.lv', 'cafecasino.com', 'cafecasino.net', 'slotsempire.com',
  'slotsempire.net', 'slotsempire.org', 'slotsplus.com', 'slotsplus.net', 'slotsplus.org', 'slotsandcasino.com',
  'slotsandcasino.net', 'lucky-red-casino.com', 'luckyredcasino.com', 'luckyred.net', 'luckyred.org', 'red-stag.com',
  'redstag.com', 'redstagcasino.com', 'las-atlantis.com', 'lasatlantis.com', 'lasatlantiscasino.com',
  'cherry-gold.com', 'cherrygold.com', 'cherrygoldcasino.com', 'bitstarz.com', 'bitstarz.net', 'bitstarz.org',
  'bitstarz.io', 'bitstarz.casino', 'bitstarz.me', 'bitstarz.link', 'bitstarz.top', 'bitstarz.club', 'cloudbet.com',
  'cloudbet.net', 'cloudbet.org', 'cloudbet.io', 'cloudbet.me', 'cloudbet.bet', 'cloudbet.casino', 'cloudbet.link',
  'betfury.com', 'betfury.io', 'betfury.net', 'betfury.org', 'roobet.com', 'roobet.net', 'roobet.org', 'roobet.io',
  'roobet.me', 'rollbit.com', 'rollbit.net', 'rollbit.org', 'rollbit.io', 'rollbit.me', 'duelbits.com',
  'duelbits.net', 'duelbits.org', 'gamdom.com', 'gamdom.net', 'gamdom.org', 'gamdom.io', 'csgoempire.com',
  'csgoempire.net', 'csgoempire.org', 'csgoempire.io', 'csgopolygon.com', 'csgoroll.com', 'csgoroll.net',
  'csgoroll.org', 'csgoroll.io', 'csgoatse.com', 'csgolounge.com', 'hellcase.com', 'hellcase.net', 'hellcase.org',
  'hellcase.io', 'key-drop.com', 'keydrop.com', 'keydrop.net', 'keydrop.org', 'gamblingsites.com',
  'gamblingsites.net', 'gamblingsites.org', 'gamblingsites.io', 'gamblingsites.me', 'gamblingsites.link',
  'casino.org', 'casino.net', 'casino.com', 'casino.io', 'casino.me', 'casino.link', 'casino.top', 'casino.club',
  'casino.guide', 'casinos.com', 'casinos.net', 'casinos.org', 'casinos.io', 'casinos.me', 'casinos.link',
  'casinos.top', 'casinos.club', 'casinos.guide', 'pokerstars.com', 'pokerstars.net', 'pokerstars.org',
  'pokerstars.eu', 'pokerstars.es', 'pokerstars.it', 'pokerstars.fr', 'pokerstars.de', 'pokerstars.uk',
  'partypoker.com', 'partypoker.net', 'partypoker.org', 'partypoker.eu', 'partypoker.es', 'partypoker.it',
  'partypoker.fr', 'partypoker.de', 'partypoker.uk', 'ggpoker.com', 'ggpoker.net', 'ggpoker.org', 'ggpoker.eu',
  'ggpoker.es', 'ggpoker.it', 'ggpoker.fr', 'ggpoker.de', 'ggpoker.uk', 'acr.poker', 'americas-cardroom.com',
  'americascardroom.com', 'americascardroom.net', 'americascardroom.org', 'winamax.fr', 'winamax.es', 'winamax.it',
  'winamax.net', 'winamax.org', 'betclic.com', 'betclic.fr', 'betclic.es', 'betclic.it', 'betclic.pt', 'betclic.pl',
  'netbet.com', 'netbet.fr', 'netbet.es', 'netbet.it', 'netbet.pt', 'netbet.ro', 'netbet.gr', 'netbet.dk',
  'netbet.se', 'mostbetmaroc.com', 'mostbetalgerie.com', 'mostbettunisie.com', 'mostbetegypt.com',
  'mostbetsaudi.com', 'mostbetkuwait.com', 'mostbetqatar.com', '1xbetkuwait.com', '1xbetqatar.com', '1xbetuae.com',
  '1xbetbahrain.com', '1xbetoman.com', '1xbetjordan.com', '1xbetlebanon.com', '1xbetiraq.com', 'melbetkuwait.com',
  'melbetqatar.com', 'melbetuae.com', 'melbetbahrain.com', 'melbetoman.com', 'melbetjordan.com', 'melbetlebanon.com',
  'melbetiraq.com',
  };

  /// Words that mark a hostname as a betting site (matched inside any label of the host).
  static const List<String> hostStems = <String>[
  '1xbet', '1xlite', 'melbet', 'megapari', 'linebet', 'betwinner', 'mostbet', 'paripesa', 'parimatch', 'betandyou',
  'helabet', 'bet365', 'dafabet', '22bet', '1win', 'pinup', 'pin-up', 'spinbetter', 'casino', 'gambl', 'pokerstars',
  'betting',
  ];

  /// Top-level domains that are betting/casino by definition.
  static const Set<String> tlds = {'bet', 'casino', 'poker', 'bingo'};

  /// Brand names that are blocked as search words (searching for them is searching for the site).
  static const Set<String> queryBrands = {
    '1xbet', '1xlite', 'melbet', 'megapari', 'linebet', 'betwinner', 'mostbet', 'paripesa', 'parimatch', 'betandyou',
    'helabet', 'bet365', 'dafabet', '22bet', '1win', 'pinup', 'spinbetter', 'bcgame', 'betfair', 'sportybet', 'bet9ja',
  };

  /// True when [host] (lower case, no leading www.) belongs to a betting site.
  static bool isGamblingHost(String host) {
    final h = host.toLowerCase();
    if (h.isEmpty) return false;
    final parts = h.split('.');
    for (var i = 0; i < parts.length - 1; i++) {
      if (domains.contains(parts.sublist(i).join('.'))) return true;
    }
    if (tlds.contains(parts.last)) return true;
    for (var i = 0; i < parts.length - 1; i++) {
      final label = parts[i];
      if (label.length < 4) continue;
      for (final s in hostStems) {
        if (label.contains(s)) return true;
      }
    }
    return false;
  }

  static final RegExp _split = RegExp(r'[^a-z0-9]+');

  /// True when a search phrase names a known betting brand (word-exact, so ordinary words are safe).
  static bool isGamblingQuery(String q) {
    final s = q.toLowerCase();
    for (final t in s.split(_split)) {
      if (t.isNotEmpty && queryBrands.contains(t)) return true;
    }
    return false;
  }
}
