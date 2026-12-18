import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../settings/app_settings.dart';
import '../../sonos/models.dart';
import '../../sonos/sonos_controller.dart';
import '../../spotify/spotify_api.dart';
import '../../spotify/spotify_auth.dart';
import '../group_sheet.dart';
import '../home_page.dart';
import '../music_sources.dart';
import '../player_common.dart';
import '../settings_page.dart';
import '../sound_sheet.dart';
import '../speakers_info_page.dart';

/// Prism: the screen is a mosaic of coloured triangles, painted in the
/// colours of the album that is playing, so the art changes with the music.
/// The cover hangs in a triangular frame and every room is a triangle tile.
class PrismHome extends StatefulWidget {
  const PrismHome({
    super.key,
    required this.controller,
    this.spotify,
    this.settings,
    this.spotifyApi,
  });
  final SonosController controller;
  final SpotifyAuth? spotify;
  final AppSettings? settings;

  /// Overrides the Spotify Web API client (for tests and screenshots).
  final SpotifyApi? spotifyApi;

  @override
  State<PrismHome> createState() => _PrismHomeState();
}

class _PrismHomeState extends State<PrismHome> {
  final _active = ActiveRoom();
  SpotifySession? _session;

  /// Colours taken from album covers, by cover address.
  final _palettes = <String, List<Color>>{};
  final _loading = <String>{};

  SonosController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    final auth = widget.spotify;
    if (auth != null) {
      _session = SpotifySession(auth, api: widget.spotifyApi);
    }
    c.loadFavorites();
  }

  @override
  void dispose() {
    _session?.dispose();
    _active.dispose();
    super.dispose();
  }

  /// The colours for [g]: from its album cover once they are read, and
  /// until then (or without a cover) colours made from the room's name.
  List<Color> _paletteOf(SonosGroup g) {
    final url = c.stateOf(g).track?.artUrl;
    if (url == null) return fallbackPalette(g.coordinatorUuid);
    final found = _palettes[url];
    if (found != null) return found;
    if (_loading.add(url)) unawaited(_readPalette(url));
    return fallbackPalette(g.coordinatorUuid);
  }

  Future<void> _readPalette(String url) async {
    try {
      final scheme = await ColorScheme.fromImageProvider(
        provider: NetworkImage(url),
        dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
      ).timeout(const Duration(seconds: 8));
      _palettes[url] = paletteFromScheme(scheme);
    } catch (_) {
      // Keep the room's own colours.
    }
    if (mounted) setState(() {});
  }

  void _openSettings() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => SettingsPage(
        settings: widget.settings!,
        spotify: widget.spotify,
        controller: c,
      ),
    ),
  );

  void _openInfo() => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => SpeakersInfoPage(controller: c)));

  void _music() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.85,
      child: MusicSources(
        controller: c,
        group: () => _active.resolve(c)!,
        session: _session,
        header: 'Play on the selected room',
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([c, _active]),
      builder: (context, _) {
        final active = _active.resolve(c);
        final palette = active == null
            ? fallbackPalette('prism')
            : _paletteOf(active);
        return Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 900),
                child: Mosaic(
                  key: ValueKey(Object.hashAll(palette)),
                  palette: palette,
                  seed: active?.coordinatorUuid.hashCode ?? 7,
                ),
              ),
              // A little darker at the top and bottom, behind the bars.
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0, 0.15, 0.75, 1],
                    colors: [
                      Color(0x59000000),
                      Color(0x00000000),
                      Color(0x00000000),
                      Color(0x66000000),
                    ],
                  ),
                ),
              ),
              SafeArea(
                child: Column(
                  children: [
                    _TopBar(
                      controller: c,
                      onSettings: widget.settings == null
                          ? null
                          : _openSettings,
                      onInfo: c.devices.isEmpty ? null : _openInfo,
                    ),
                    if (c.error != null && c.groups.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Text(
                          c.error!,
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ),
                    Expanded(
                      child: active == null
                          ? NoSpeakersView(controller: c)
                          : _Body(
                              controller: c,
                              group: active,
                              paletteOf: _paletteOf,
                              onSelect: (g) =>
                                  _active.value = g.coordinatorUuid,
                              onMusic: _music,
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Vivid colours for a room without a cover, the same every time for the
/// same [key].
List<Color> fallbackPalette(String key) {
  var h = 0;
  for (final u in key.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  final hue = (h % 360).toDouble();
  return [
    for (final shift in const [0.0, 35.0, 160.0, 200.0, 300.0])
      HSLColor.fromAHSL(1, (hue + shift) % 360, 0.78, 0.55).toColor(),
  ];
}

/// Five lively colours from a colour scheme made from a cover: the cover's
/// own two main colours, plus hues next to and opposite them, so a picture
/// is colourful even for a cover in one colour.
List<Color> paletteFromScheme(ColorScheme s) {
  final main = _lively(HSLColor.fromColor(s.primary));
  final second = _lively(HSLColor.fromColor(s.tertiary));
  HSLColor turn(HSLColor c, double by) => c.withHue((c.hue + by) % 360);
  return [
    main,
    turn(main, 40),
    second,
    turn(main, 180),
    turn(second, 220),
  ].map((c) => c.toColor()).toList();
}

/// The same hue, saturated and of middle lightness.
HSLColor _lively(HSLColor c) => c
    .withSaturation(math.max(c.saturation, 0.75))
    .withLightness(c.lightness.clamp(0.45, 0.6));

/// A low-poly picture: a grid of points pushed a little out of line, every
/// cell cut into two triangles, coloured along a diagonal through [palette]
/// with a little light and shade per triangle.
class Mosaic extends StatelessWidget {
  const Mosaic({super.key, required this.palette, this.seed = 1});
  final List<Color> palette;
  final int seed;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: MosaicPainter(palette, seed),
      child: const SizedBox.expand(),
    ),
  );
}

class MosaicPainter extends CustomPainter {
  MosaicPainter(this.palette, this.seed);
  final List<Color> palette;
  final int seed;

  /// The colour at [t] (0 to 1) along the palette.
  Color _at(double t) {
    final n = palette.length - 1;
    final x = (t.clamp(0.0, 1.0) * n);
    final i = x.floor().clamp(0, n - 1);
    return Color.lerp(palette[i], palette[i + 1], x - i)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || palette.length < 2) return;
    final rnd = math.Random(seed);
    const target = 74.0;
    final cols = math.max(2, (size.width / target).ceil());
    final rows = math.max(2, (size.height / target).ceil());
    final cw = size.width / cols;
    final ch = size.height / rows;
    // Points on the edges stay on the edges, so the picture fills the screen.
    final pts = List.generate(
      rows + 1,
      (r) => List.generate(cols + 1, (k) {
        final dx = (k == 0 || k == cols)
            ? 0
            : (rnd.nextDouble() - 0.5) * cw * 0.7;
        final dy = (r == 0 || r == rows)
            ? 0
            : (rnd.nextDouble() - 0.5) * ch * 0.7;
        return Offset(k * cw + dx, r * ch + dy);
      }),
    );
    final fill = Paint()..isAntiAlias = true;
    // A hairline in the same colour hides the seams between triangles.
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    void tri(Offset a, Offset b, Offset c) {
      final mid = (a + b + c) / 3;
      final t = (mid.dx / size.width) * 0.55 + (mid.dy / size.height) * 0.45;
      final base = HSLColor.fromColor(_at(t));
      final shade = (rnd.nextDouble() - 0.5) * 0.16;
      final color = base
          .withLightness((base.lightness + shade).clamp(0.0, 1.0))
          .toColor();
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(c.dx, c.dy)
        ..close();
      canvas.drawPath(path, fill..color = color);
      canvas.drawPath(path, edge..color = color);
    }

    for (var r = 0; r < rows; r++) {
      for (var k = 0; k < cols; k++) {
        final a = pts[r][k], b = pts[r][k + 1];
        final c = pts[r + 1][k], d = pts[r + 1][k + 1];
        if ((r + k).isEven) {
          tri(a, b, d);
          tri(a, d, c);
        } else {
          tri(a, b, c);
          tri(b, d, c);
        }
      }
    }
  }

  @override
  bool shouldRepaint(MosaicPainter old) =>
      old.seed != seed || !_same(old.palette, palette);

  static bool _same(List<Color> a, List<Color> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// A triangle with its point up, or down when [down].
class TriangleClipper extends CustomClipper<Path> {
  const TriangleClipper({this.down = false});
  final bool down;

  @override
  Path getClip(Size s) => down
      ? (Path()
          ..moveTo(0, 0)
          ..lineTo(s.width, 0)
          ..lineTo(s.width / 2, s.height)
          ..close())
      : (Path()
          ..moveTo(s.width / 2, 0)
          ..lineTo(s.width, s.height)
          ..lineTo(0, s.height)
          ..close());

  @override
  bool shouldReclip(TriangleClipper old) => old.down != down;
}

/// Outlines a triangle like [TriangleClipper].
class _TriangleOutline extends CustomPainter {
  const _TriangleOutline({
    required this.color,
    this.width = 3,
    this.down = false,
  });
  final Color color;
  final double width;
  final bool down;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      TriangleClipper(down: down).getClip(size),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.miter
        ..strokeWidth = width
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_TriangleOutline old) =>
      old.color != color || old.width != width || old.down != down;
}

/// Height of an equilateral triangle of width 1.
const _h = 0.866;

/// A button shaped like a triangle: dark glass with a thin white edge, or
/// white when [filled]. Lit in the accent colour, with a small triangle under
/// the icon, when [lit].
class TriButton extends StatelessWidget {
  const TriButton({
    super.key,
    required this.width,
    required this.icon,
    required this.tooltip,
    this.down = false,
    this.onTap,
    this.label,
    this.filled = false,
    this.lit = false,
    this.iconSize = 24,
  });
  final double width;
  final IconData icon;
  final String tooltip;
  final bool down;
  final VoidCallback? onTap;
  final String? label;
  final bool filled;
  final bool lit;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final enabled = onTap != null;
    final fg = filled
        ? Colors.black
        : lit
        ? accent
        : enabled
        ? Colors.white
        : Colors.white38;
    // The middle of a triangle is a third of the way from its base.
    final y = down ? -1 / 3 : 1 / 3;
    final icon = Icon(this.icon, color: fg, size: iconSize);
    final marker = SizedBox(
      width: 9,
      height: 9 * _h,
      child: ClipPath(
        clipper: const TriangleClipper(),
        child: ColoredBox(color: accent),
      ),
    );
    return SizedBox(
      width: width,
      height: width * _h,
      // The clip comes first, so taps outside the triangle reach the
      // neighbouring triangles.
      child: ClipPath(
        clipper: TriangleClipper(down: down),
        child: Tooltip(
          message: tooltip,
          child: Semantics(
            button: true,
            enabled: enabled,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (filled)
                  const ColoredBox(color: Colors.white)
                else
                  BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                    child: const ColoredBox(color: Color(0x8C000000)),
                  ),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onTap),
                ),
                IgnorePointer(
                  child: Stack(
                    children: [
                      if (label == null)
                        Align(alignment: Alignment(0, y), child: icon)
                      else ...[
                        Align(
                          alignment: Alignment(0, down ? -0.3 : 0.12),
                          child: icon,
                        ),
                        Align(
                          alignment: Alignment(0, down ? -0.78 : 0.68),
                          child: Text(
                            label!,
                            style: TextStyle(color: fg, fontSize: 11),
                          ),
                        ),
                      ],
                      if (lit)
                        Align(
                          alignment: Alignment(
                            0,
                            label == null ? y + 0.32 : (down ? 0.05 : 0.42),
                          ),
                          child: marker,
                        ),
                    ],
                  ),
                ),
                IgnorePointer(
                  child: CustomPaint(
                    painter: _TriangleOutline(
                      color: lit ? accent : Colors.white54,
                      width: lit ? 2.5 : 1.2,
                      down: down,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Triangles that fit together edge to edge, alternately pointing up and
/// down, starting with [firstDown]. Each builder gets whether its triangle
/// points down.
class TriRow extends StatelessWidget {
  const TriRow({
    super.key,
    required this.width,
    required this.children,
    this.firstDown = false,
  });
  final double width;
  final List<Widget Function(bool down)> children;
  final bool firstDown;

  @override
  Widget build(BuildContext context) {
    final n = children.length;
    return SizedBox(
      width: (n + 1) * width / 2,
      height: width * _h,
      child: Stack(
        children: [
          for (var i = 0; i < n; i++)
            Positioned(
              left: i * width / 2,
              top: 0,
              child: children[i](firstDown ? i.isEven : i.isOdd),
            ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller, this.onSettings, this.onInfo});
  final SonosController controller;
  final VoidCallback? onSettings;
  final VoidCallback? onInfo;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final grouped = c.allGrouped;
    final buttons = <Widget Function(bool)>[
      (d) => TriButton(
        width: 50,
        down: d,
        iconSize: 20,
        icon: grouped ? Icons.call_split : Icons.merge_type,
        tooltip: grouped ? 'Ungroup all' : 'Group all rooms',
        onTap: c.busy || !c.canGroupAll ? null : c.toggleGroupAll,
      ),
      (d) => TriButton(
        width: 50,
        down: d,
        iconSize: 20,
        icon: Icons.info_outline,
        tooltip: 'Speaker info',
        onTap: onInfo,
      ),
      (d) => TriButton(
        width: 50,
        down: d,
        iconSize: 20,
        icon: Icons.refresh,
        tooltip: 'Search for speakers',
        onTap: c.discovering ? null : c.discover,
      ),
      if (onSettings != null)
        (d) => TriButton(
          width: 50,
          down: d,
          iconSize: 20,
          icon: Icons.settings_outlined,
          tooltip: 'Settings',
          onTap: onSettings,
        ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
      child: Row(
        children: [
          _Brand(busy: c.busy || c.discovering),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'PRISM',
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                letterSpacing: 6,
                fontSize: 18,
                shadows: [Shadow(blurRadius: 8)],
              ),
            ),
          ),
          // Hanging from the top: the first one points down.
          TriRow(width: 50, firstDown: true, children: buttons),
        ],
      ),
    );
  }
}

/// The logo: a triangle that turns while Sonso is busy.
class _Brand extends StatefulWidget {
  const _Brand({required this.busy});
  final bool busy;

  @override
  State<_Brand> createState() => _BrandState();
}

class _BrandState extends State<_Brand> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void initState() {
    super.initState();
    if (widget.busy) _spin.repeat();
  }

  @override
  void didUpdateWidget(_Brand old) {
    super.didUpdateWidget(old);
    if (widget.busy && !_spin.isAnimating) _spin.repeat();
    if (!widget.busy && _spin.isAnimating) {
      _spin
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.busy ? 'Busy' : null,
    child: RotationTransition(
      turns: _spin,
      child: SizedBox(
        width: 24,
        height: 24 * _h,
        child: ClipPath(
          clipper: const TriangleClipper(),
          child: ColoredBox(color: Theme.of(context).colorScheme.primary),
        ),
      ),
    ),
  );
}

class _Body extends StatelessWidget {
  const _Body({
    required this.controller,
    required this.group,
    required this.paletteOf,
    required this.onSelect,
    required this.onMusic,
  });
  final SonosController controller;
  final SonosGroup group;
  final List<Color> Function(SonosGroup) paletteOf;
  final void Function(SonosGroup) onSelect;
  final VoidCallback onMusic;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= 860;
              final w = wide ? 112.0 : math.min(100.0, (box.maxWidth - 24) / 3);
              // The controls take two rows of triangles and the volume.
              final controlsHeight = 2 * w * _h + 14 + 56;
              final side = math.max(
                120.0,
                wide
                    ? math.min(330.0, (box.maxHeight - 40) / (2 * _h))
                    : math.min(
                        math.min(270.0, box.maxWidth - 48),
                        (box.maxHeight - controlsHeight - 40) / (2 * _h),
                      ),
              );
              final diamond = _Diamond(
                controller: controller,
                group: group,
                side: side,
              );
              final controls = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ControlGrid(
                    controller: controller,
                    group: group,
                    width: w,
                    onMusic: onMusic,
                  ),
                  const SizedBox(height: 14),
                  _VolumeWedge(
                    controller: controller,
                    group: group,
                    width: 3 * w,
                  ),
                ],
              );
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight - 20),
                  child: Center(
                    child: wide
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              diamond,
                              const SizedBox(width: 56),
                              controls,
                            ],
                          )
                        : Column(
                            children: [
                              diamond,
                              const SizedBox(height: 16),
                              controls,
                            ],
                          ),
                  ),
                ),
              );
            },
          ),
        ),
        _RoomBand(
          controller: controller,
          selected: group,
          paletteOf: paletteOf,
          onSelect: onSelect,
        ),
      ],
    );
  }
}

/// The cover in a triangle pointing up, standing on a triangle pointing down
/// that holds the room and the track: together a diamond.
class _Diamond extends StatelessWidget {
  const _Diamond({
    required this.controller,
    required this.group,
    required this.side,
  });
  final SonosController controller;
  final SonosGroup group;
  final double side;

  @override
  Widget build(BuildContext context) {
    final s = controller.stateOf(group);
    final t = s.track;
    final playing = isPlaying(s);
    final h = side * _h;
    final icon = trackIcon(t, playing: playing);
    final placeholder = ColoredBox(
      color: Colors.white24,
      child: Align(
        alignment: const Alignment(0, 0.45),
        child: Icon(icon, color: Colors.white, size: side * 0.2),
      ),
    );
    final url = t?.artUrl;
    return SizedBox(
      width: side,
      height: 2 * h,
      child: Stack(
        children: [
          // The shadow under the whole diamond.
          Positioned.fill(
            top: 10,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: ClipPath(
                clipper: const _DiamondClipper(),
                child: const ColoredBox(color: Color(0x80000000)),
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            width: side,
            height: h,
            child: ClipPath(
              clipper: const TriangleClipper(),
              child: url == null
                  ? placeholder
                  : Image.network(
                      url,
                      fit: BoxFit.cover,
                      alignment: const Alignment(0, 0.3),
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => placeholder,
                    ),
            ),
          ),
          Positioned(
            left: 0,
            top: h,
            width: side,
            height: h,
            child: ClipPath(
              clipper: const TriangleClipper(down: true),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: ColoredBox(
                  color: const Color(0xA6000000),
                  child: _TrackText(group: group, track: t, side: side),
                ),
              ),
            ),
          ),
          const Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _DiamondOutline()),
            ),
          ),
        ],
      ),
    );
  }
}

/// The room, title and artist, narrower line by line as the triangle
/// narrows.
class _TrackText extends StatelessWidget {
  const _TrackText({
    required this.group,
    required this.track,
    required this.side,
  });
  final SonosGroup group;
  final TrackInfo? track;
  final double side;

  @override
  Widget build(BuildContext context) {
    final big = side >= 300;
    Widget line(String text, double width, TextStyle style, {int lines = 1}) =>
        SizedBox(
          width: width,
          child: Text(
            text,
            textAlign: TextAlign.center,
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        );
    return Padding(
      padding: EdgeInsets.only(top: side * 0.06),
      child: Column(
        children: [
          line(
            group.label.toUpperCase(),
            side * 0.8,
            const TextStyle(
              color: Colors.white70,
              letterSpacing: 2.5,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: side * 0.025),
          line(
            trackTitle(track),
            side * 0.6,
            TextStyle(
              color: Colors.white,
              fontSize: big ? 22 : 18,
              height: 1.15,
              fontWeight: FontWeight.w900,
            ),
            lines: 2,
          ),
          if (track?.artist.isNotEmpty == true)
            line(
              track!.artist,
              side * 0.42,
              TextStyle(color: Colors.white70, fontSize: big ? 15 : 13),
            ),
        ],
      ),
    );
  }
}

/// Two triangles base to base.
class _DiamondClipper extends CustomClipper<Path> {
  const _DiamondClipper();

  @override
  Path getClip(Size s) => Path()
    ..moveTo(s.width / 2, 0)
    ..lineTo(s.width, s.height / 2)
    ..lineTo(s.width / 2, s.height)
    ..lineTo(0, s.height / 2)
    ..close();

  @override
  bool shouldReclip(_DiamondClipper old) => false;
}

/// The white frame of the diamond, with the shared base line.
class _DiamondOutline extends CustomPainter {
  const _DiamondOutline();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.miter
      ..strokeWidth = 4
      ..color = Colors.white;
    canvas.drawPath(const _DiamondClipper().getClip(size), paint);
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      paint..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_DiamondOutline old) => false;
}

/// Two rows of triangles that fit together: the play controls on top, the
/// rest under them.
class _ControlGrid extends StatelessWidget {
  const _ControlGrid({
    required this.controller,
    required this.group,
    required this.width,
    required this.onMusic,
  });
  final SonosController controller;
  final SonosGroup group;
  final double width;
  final VoidCallback onMusic;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final g = group;
    final s = c.stateOf(g);
    final playing = isPlaying(s);
    final canSkip = s.track?.canSkip != false;
    final modes = canChangePlayMode(c, g);
    final muted = c.groupMuted(g);
    final w = width;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TriRow(
          width: w,
          children: [
            (d) => TriButton(
              width: w,
              down: d,
              icon: Icons.shuffle,
              tooltip: s.shuffle ? 'Shuffle is on' : 'Shuffle',
              lit: s.shuffle,
              onTap: modes ? () => c.setPlayMode(g, shuffle: !s.shuffle) : null,
            ),
            (d) => TriButton(
              width: w,
              down: d,
              icon: Icons.skip_previous,
              iconSize: 30,
              tooltip: 'Previous',
              onTap: canSkip ? () => c.previous(g) : null,
            ),
            (d) => TriButton(
              width: w,
              down: d,
              filled: true,
              icon: playing ? Icons.pause : Icons.play_arrow,
              iconSize: 40,
              tooltip: playing ? 'Pause' : 'Play',
              onTap: () => c.togglePlay(g),
            ),
            (d) => TriButton(
              width: w,
              down: d,
              icon: Icons.skip_next,
              iconSize: 30,
              tooltip: 'Next',
              onTap: canSkip ? () => c.next(g) : null,
            ),
            (d) => TriButton(
              width: w,
              down: d,
              icon: Icons.repeat,
              tooltip: s.repeat ? 'Repeat is on' : 'Repeat',
              lit: s.repeat,
              onTap: modes ? () => c.setPlayMode(g, repeat: !s.repeat) : null,
            ),
          ],
        ),
        // Under each triangle pointing up sits one pointing down.
        TriRow(
          width: w,
          firstDown: true,
          children: [
            (d) => TriButton(
              width: w,
              down: d,
              icon: Icons.library_music_outlined,
              label: 'Music',
              tooltip: 'Music',
              onTap: onMusic,
            ),
            (d) => TriButton(
              width: w,
              down: d,
              icon: Icons.queue_music,
              label: 'Queue',
              tooltip: 'Queue',
              onTap: () => showQueueSheet(context, c, g),
            ),
            (d) => TriButton(
              width: w,
              down: d,
              icon: muted ? Icons.volume_off : Icons.volume_up,
              label: muted ? 'Muted' : 'Mute',
              tooltip: muted ? 'Unmute' : 'Mute',
              lit: muted,
              onTap: () => c.toggleMuteGroup(g),
            ),
            (d) => TriButton(
              width: w,
              down: d,
              icon: Icons.tune,
              label: 'Sound',
              tooltip: 'Sound & settings',
              onTap: () => showSoundSheet(context, c, g),
            ),
            (d) => TriButton(
              width: w,
              down: d,
              icon: Icons.speaker_group_outlined,
              label: 'Group',
              tooltip: 'Group speakers',
              onTap: c.busy ? null : () => showGroupSheet(context, c, g),
            ),
          ],
        ),
      ],
    );
  }
}

/// The volume as a wedge that fills from left to right, like the volume
/// symbol. Drag or tap along it. Groups get a triangle next to it that gives
/// every speaker the same volume.
class _VolumeWedge extends StatelessWidget {
  const _VolumeWedge({
    required this.controller,
    required this.group,
    required this.width,
  });
  final SonosController controller;
  final SonosGroup group;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final g = group;
    final s = c.stateOf(g);
    final single = g.members.length == 1;
    final solo = g.coordinator;
    final value =
        (single ? (s.volumes[solo.uuid] ?? s.groupVolume) : s.groupVolume)
            .clamp(0, 100);
    final accent = Theme.of(context).colorScheme.primary;
    const eqWidth = 52.0;
    final wedgeWidth = single ? width : width - eqWidth - 8;
    void set(int v) {
      v = v.clamp(0, 100);
      single ? c.setSpeakerVolume(g, solo, v) : c.setGroupVolume(g, v);
    }

    int at(double dx) => (dx / wedgeWidth * 100).round();
    final wedge = Semantics(
      slider: true,
      label: 'Volume',
      value: '$value',
      increasedValue: '${(value + 5).clamp(0, 100)}',
      decreasedValue: '${(value - 5).clamp(0, 100)}',
      onIncrease: () => set(value + 5),
      onDecrease: () => set(value - 5),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (d) {
          if (!single) c.beginGroupVolumeChange(g);
          set(at(d.localPosition.dx));
        },
        onHorizontalDragUpdate: (d) => set(at(d.localPosition.dx)),
        onTapUp: (d) {
          if (!single) c.beginGroupVolumeChange(g);
          set(at(d.localPosition.dx));
        },
        child: SizedBox(
          width: wedgeWidth,
          height: 46,
          child: CustomPaint(
            painter: _WedgePainter(value / 100, accent),
            child: Align(
              alignment: const Alignment(-0.95, 0.75),
              child: Text(
                '$value',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  shadows: [Shadow(blurRadius: 4)],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (single) return wedge;
    return SizedBox(
      width: width,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          wedge,
          TriButton(
            width: eqWidth,
            iconSize: 18,
            icon: Icons.equalizer,
            tooltip: 'Same volume for all speakers',
            onTap: () => c.syncVolumes(g),
          ),
        ],
      ),
    );
  }
}

class _WedgePainter extends CustomPainter {
  _WedgePainter(this.level, this.accent);
  final double level;
  final Color accent;

  @override
  void paint(Canvas canvas, Size s) {
    final wedge = Path()
      ..moveTo(0, s.height)
      ..lineTo(s.width, 0)
      ..lineTo(s.width, s.height)
      ..close();
    canvas.drawPath(wedge, Paint()..color = const Color(0x8C000000));
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, s.width * level, s.height));
    canvas.drawPath(wedge, Paint()..color = accent);
    canvas.restore();
    // A white triangle on the edge of the filled part: the handle.
    final x = s.width * level;
    canvas.drawPath(
      Path()
        ..moveTo(x, s.height - 2)
        ..lineTo(x + 8, s.height + 10)
        ..lineTo(x - 8, s.height + 10)
        ..close(),
      Paint()..color = Colors.white,
    );
    canvas.drawPath(
      wedge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.miter
        ..strokeWidth = 1.5
        ..color = Colors.white70,
    );
  }

  @override
  bool shouldRepaint(_WedgePainter old) =>
      old.level != level || old.accent != accent;
}

/// The rooms as a band of triangles along the bottom, fitting together edge
/// to edge, each with its cover (or its own colours) and its name inside.
class _RoomBand extends StatelessWidget {
  const _RoomBand({
    required this.controller,
    required this.selected,
    required this.paletteOf,
    required this.onSelect,
  });
  final SonosController controller;
  final SonosGroup selected;
  final List<Color> Function(SonosGroup) paletteOf;
  final void Function(SonosGroup) onSelect;

  @override
  Widget build(BuildContext context) {
    const w = 108.0;
    final groups = controller.groups;
    final row = TriRow(
      width: w,
      children: [
        for (final g in groups)
          (down) => _RoomTile(
            controller: controller,
            group: g,
            palette: paletteOf(g),
            selected: g.coordinatorUuid == selected.coordinatorUuid,
            width: w,
            down: down,
            onTap: () => onSelect(g),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.maxWidth - 16),
          child: Center(child: row),
        ),
      ),
    );
  }
}

class _RoomTile extends StatelessWidget {
  const _RoomTile({
    required this.controller,
    required this.group,
    required this.palette,
    required this.selected,
    required this.width,
    required this.down,
    required this.onTap,
  });
  final SonosController controller;
  final SonosGroup group;
  final List<Color> palette;
  final bool selected;
  final double width;
  final bool down;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = controller.stateOf(group);
    final url = s.track?.artUrl;
    final art = Mosaic(palette: palette, seed: group.coordinatorUuid.hashCode);
    return SizedBox(
      width: width,
      height: width * _h,
      child: ClipPath(
        clipper: TriangleClipper(down: down),
        child: Tooltip(
          message: group.label,
          child: Semantics(
            button: true,
            selected: selected,
            child: Stack(
              fit: StackFit.expand,
              children: [
                url == null
                    ? art
                    : Image.network(
                        url,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => art,
                      ),
                // Darker where the name is: near the wide side.
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: down
                          ? Alignment.bottomCenter
                          : Alignment.topCenter,
                      end: down ? Alignment.topCenter : Alignment.bottomCenter,
                      colors: const [Color(0x00000000), Color(0x99000000)],
                    ),
                  ),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onTap),
                ),
                IgnorePointer(
                  child: Stack(
                    children: [
                      if (isPlaying(s))
                        Align(
                          alignment: Alignment(0, down ? -0.15 : 0.15),
                          child: const Icon(
                            Icons.graphic_eq,
                            color: Colors.white,
                            size: 16,
                            shadows: [Shadow(blurRadius: 6)],
                          ),
                        ),
                      Align(
                        alignment: Alignment(0, down ? -0.82 : 0.8),
                        child: SizedBox(
                          width: width * 0.7,
                          child: Text(
                            group.label,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: selected
                                  ? FontWeight.w900
                                  : FontWeight.w500,
                              shadows: const [Shadow(blurRadius: 4)],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                IgnorePointer(
                  child: CustomPaint(
                    painter: _TriangleOutline(
                      color: selected ? Colors.white : Colors.white38,
                      width: selected ? 4 : 1.2,
                      down: down,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
