import 'package:flutter/material.dart';

/// Design tokens shared with the web admin panel: the brand blue scale,
/// neutral greys, tag palette, radii and shadows.
abstract final class Brand {
  static const c50 = Color(0xFFEEF2F9);
  static const c100 = Color(0xFFDCE4F1);
  static const c200 = Color(0xFFB8C8E3);
  static const c300 = Color(0xFF91A9D3);
  static const c400 = Color(0xFF6F8DC2);
  static const c500 = Color(0xFF4D6FAB);

  /// The main brand colour: filled buttons, active states, accents.
  static const c600 = Color(0xFF2D518F);
  static const c700 = Color(0xFF264579);
  static const c800 = Color(0xFF1E3862);
  static const c900 = Color(0xFF162A4A);
}

abstract final class Gray {
  static const g0 = Color(0xFFF8F9FA);
  static const g1 = Color(0xFFF1F3F5);
  static const g2 = Color(0xFFE9ECEF);
  static const g3 = Color(0xFFDEE2E6);
  static const g5 = Color(0xFFADB5BD);
  static const g6 = Color(0xFF868E96);
  static const g7 = Color(0xFF495057);
  static const g8 = Color(0xFF343A40);
  static const g9 = Color(0xFF212529);
}

abstract final class Tone {
  static const red = Color(0xFFFA5252);
  static const teal = Color(0xFF12B886);
  static const green = Color(0xFF40C057);
  static const dimmed = Gray.g6;
  static const page = Gray.g0;
  static const surface = Colors.white;

  /// Near-black for prices.
  static const ink = Color(0xFF141517);
}

abstract final class Radii {
  static const sm = 4.0;
  static const md = 8.0;
  static const lg = 16.0;
  static const xl = 999.0;
}

abstract final class Shadows {
  static const card = [
    BoxShadow(color: Color(0x0F101828), offset: Offset(0, 1), blurRadius: 3),
  ];
  static const cardRaised = [
    BoxShadow(
      color: Color(0x24101828),
      offset: Offset(0, 12),
      blurRadius: 24,
      spreadRadius: -6,
    ),
  ];
  static const tableFrame = [
    BoxShadow(color: Color(0x0A101828), offset: Offset(0, 1), blurRadius: 2),
    BoxShadow(
      color: Color(0x14101828),
      offset: Offset(0, 4),
      blurRadius: 14,
      spreadRadius: -6,
    ),
  ];
}

/// The 8 tag colours, each drawn as a light tint behind darker text.
const tagPalette = [
  Brand.c600,
  Tone.teal,
  Color(0xFFBE4BDB), // grape
  Color(0xFFFD7E14), // orange
  Color(0xFF15AABF), // cyan
  Color(0xFFE64980), // pink
  Color(0xFF82C91E), // lime
  Color(0xFF7950F2), // violet
];

/// The tokens on the theme, for widgets that read them from context.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    this.brand = const [
      Brand.c50,
      Brand.c100,
      Brand.c200,
      Brand.c300,
      Brand.c400,
      Brand.c500,
      Brand.c600,
      Brand.c700,
      Brand.c800,
      Brand.c900,
    ],
    this.tags = tagPalette,
    this.cardShadow = Shadows.card,
    this.cardRaisedShadow = Shadows.cardRaised,
    this.tableFrameShadow = Shadows.tableFrame,
  });

  /// Brand shades 0–9 (50 … 900); shade 6 is the main colour.
  final List<Color> brand;
  final List<Color> tags;
  final List<BoxShadow> cardShadow;
  final List<BoxShadow> cardRaisedShadow;
  final List<BoxShadow> tableFrameShadow;

  static AppTokens of(BuildContext context) =>
      Theme.of(context).extension<AppTokens>() ?? const AppTokens();

  @override
  AppTokens copyWith({
    List<Color>? brand,
    List<Color>? tags,
    List<BoxShadow>? cardShadow,
    List<BoxShadow>? cardRaisedShadow,
    List<BoxShadow>? tableFrameShadow,
  }) =>
      AppTokens(
        brand: brand ?? this.brand,
        tags: tags ?? this.tags,
        cardShadow: cardShadow ?? this.cardShadow,
        cardRaisedShadow: cardRaisedShadow ?? this.cardRaisedShadow,
        tableFrameShadow: tableFrameShadow ?? this.tableFrameShadow,
      );

  @override
  AppTokens lerp(AppTokens? other, double t) => t < 0.5 || other == null
      ? this
      : other;
}
