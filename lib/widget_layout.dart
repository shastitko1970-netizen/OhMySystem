import 'dart:ui';

enum TileKind {
  music,
  clock,
  calendar,
  focus,
  codex,
  notes,
  files,
  clipboard,
  system,
  battery,
  volume,
  calculator,
  telegram,
  gmail,
  drive,
  agenda,
  dictation,
  projects,
}

enum TileSize { small, wide, large, tall }

enum TileFill { solid, glow, landscape, photo, artwork }

class TileSpec {
  const TileSpec(
    this.kind, {
    this.size = TileSize.small,
    this.fill = TileFill.glow,
    this.base = 0x202127,
    this.accent = 0xadcaff,
    this.showSubtitle = true,
    this.photo = '',
  });
  final TileKind kind;
  final TileSize size;
  final TileFill fill;
  final int base, accent;
  final String photo;
  final bool showSubtitle;
  int get w => size == TileSize.small || size == TileSize.tall ? 1 : 2;
  int get h => size == TileSize.large || size == TileSize.tall ? 2 : 1;
  Color get background => Color(base | 0xff000000);
  Color get tint => Color(accent | 0xff000000);
  TileSpec copyWith({
    TileSize? size,
    TileFill? fill,
    int? base,
    int? accent,
    String? photo,
    bool? showSubtitle,
  }) => TileSpec(
    kind,
    size: size ?? this.size,
    fill: fill ?? this.fill,
    base: base ?? this.base,
    accent: accent ?? this.accent,
    photo: photo ?? this.photo,
    showSubtitle: showSubtitle ?? this.showSubtitle,
  );
  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'size': size.name,
    'fill': fill.name,
    'base': base,
    'accent': accent,
    if (photo.isNotEmpty) 'photo': photo,
    if (!showSubtitle && kind == TileKind.music) 'showSubtitle': false,
  };
  static TileSpec? parse(Object? data) {
    if (data is! Map) return null;
    final kind = TileKind.values
        .where((k) => k.name == data['kind'])
        .firstOrNull;
    if (kind == null) return null;
    final original = tileDefaults[kind]!;
    int color(Object? v, int fallback) =>
        v is int && v >= 0 && v <= 0xffffff ? v : fallback;
    final photo = data['photo'];
    return original.copyWith(
      size: TileSize.values.where((s) => s.name == data['size']).firstOrNull,
      fill: TileFill.values
          .where(
            (s) =>
                s.name == data['fill'] &&
                (s != TileFill.artwork || kind == TileKind.music),
          )
          .firstOrNull,
      showSubtitle: kind != TileKind.music || data['showSubtitle'] != false,
      base: color(data['base'], original.base),
      accent: color(data['accent'], original.accent),
      photo:
          photo is String &&
              photo.length <= 1024 &&
              RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(photo)
          ? photo
          : '',
    );
  }
}

const starterTiles = [
  TileSpec(
    TileKind.music,
    size: TileSize.wide,
    base: 0x251d32,
    accent: 0xf2b5d8,
  ),
  TileSpec(
    TileKind.clock,
    fill: TileFill.landscape,
    base: 0x192743,
    accent: 0xffbd8a,
  ),
  TileSpec(
    TileKind.calendar,
    fill: TileFill.solid,
    base: 0x202126,
    accent: 0xff8f89,
  ),
  TileSpec(TileKind.focus, base: 0x1a2928, accent: 0x83e9cd),
  TileSpec(
    TileKind.codex,
    size: TileSize.wide,
    base: 0x222038,
    accent: 0xc7adff,
  ),
  TileSpec(TileKind.notes, base: 0x30281b, accent: 0xffd384),
];
final tileDefaults = {
  for (final t in starterTiles) t.kind: t,
  TileKind.telegram: TileSpec(
    TileKind.telegram,
    base: 0x122139,
    accent: 0x7ecfff,
  ),
  TileKind.gmail: TileSpec(TileKind.gmail, base: 0x301e26, accent: 0xffa49d),
  TileKind.drive: TileSpec(TileKind.drive, base: 0x132b27, accent: 0x93e7c1),
  TileKind.agenda: TileSpec(TileKind.agenda, base: 0x22243a, accent: 0xbabaff),
  TileKind.dictation: TileSpec(
    TileKind.dictation,
    base: 0x321f26,
    accent: 0xffaaad,
  ),
  TileKind.projects: TileSpec(
    TileKind.projects,
    base: 0x172b27,
    accent: 0xa2e9ce,
  ),
  TileKind.system: TileSpec(TileKind.system, base: 0x19283c, accent: 0x83d6ff),
  TileKind.volume: TileSpec(TileKind.volume, base: 0x24233c, accent: 0xb9b4ff),
  TileKind.battery: TileSpec(
    TileKind.battery,
    base: 0x162d27,
    accent: 0x83e8ad,
  ),
  TileKind.calculator: TileSpec(
    TileKind.calculator,
    base: 0x302523,
    accent: 0xffbe84,
  ),
  TileKind.files: TileSpec(TileKind.files, base: 0x162947, accent: 0x88bfff),
  TileKind.clipboard: TileSpec(
    TileKind.clipboard,
    base: 0x1b2c33,
    accent: 0x88e2ee,
  ),
};
List<TileSpec> get defaultTiles => [...starterTiles];
List<TileSpec> readTiles(Object? data) {
  if (data is! List || data.length > 32) return defaultTiles;
  final unique = <TileKind, TileSpec>{};
  for (final value in data) {
    final spec = TileSpec.parse(value);
    if (spec != null) unique.putIfAbsent(spec.kind, () => spec);
  }
  return unique.isEmpty && data.isNotEmpty
      ? defaultTiles
      : unique.values.toList();
}

// Pack whole rectangles. Empty cells left by taller tiles can accept later small tiles.
List<Rect> tileCells(List<TileSpec> tiles, int columns) {
  assert(columns >= 2);
  final result = <Rect>[];
  for (final spec in tiles) {
    for (int i = 0; ; i++) {
      final column = i % columns;
      if (column + spec.w > columns) continue;
      final cell = Rect.fromLTWH(
        column.toDouble(),
        (i ~/ columns).toDouble(),
        spec.w.toDouble(),
        spec.h.toDouble(),
      );
      if (result.any(cell.overlaps)) continue;
      result.add(cell);
      break;
    }
  }
  return result;
}

List<TileSpec> moveTile(
  List<TileSpec> items,
  TileKind source,
  TileKind destination,
) {
  final result = [...items];
  final a = items.indexWhere((s) => s.kind == source),
      b = items.indexWhere((s) => s.kind == destination);
  if (a >= 0 && b >= 0 && a != b) result.insert(b, result.removeAt(a));
  return result;
}
