/// One place for every icon size (dp). Visual size is NOT touch size: tap targets stay 44-48.
abstract final class IconSz {
  static const double field = 20; // icons inside text / URL fields
  static const double search = 20;
  static const double shortcut = 24; // home quick-action cards
  static const double nav = 22; // bottom navigation
  static const double settings = 22; // settings / account rows
  static const double browser = 20; // browser toolbar
  static const double media = 22; // media file icons
  static const double mini = 20; // mini player controls
  static const double playerPrimary = 26; // glyph inside the main play/pause button
  static const double fab = 24; // floating download button
  static const double secondary = 18; // secondary actions, chevrons
  static const double chevron = 18;

  static const double badge = 40; // coloured icon container
  static const double badgeSmall = 36;
  static const double touch = 44; // minimum visible tap area we use
  static const double stroke = 1.8; // preferred line weight (1.75-2)
}
