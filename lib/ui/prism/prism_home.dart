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
                    if (c.busy || c.discovering)
                      const LinearProgressIndicator(minHeight: 2),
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

/// A rectangle with its corners cut off.
class _Chamfer extends CustomClipper<Path> {
  const _Chamfer(this.cut);
  final double cut;

  @override
  Path getClip(Size s) => Path()
    ..moveTo(cut, 0)
    ..lineTo(s.width - cut, 0)
    ..lineTo(s.width, cut)
    ..lineTo(s.width, s.height - cut)
    ..lineTo(s.width - cut, s.height)
    ..lineTo(cut, s.height)
    ..lineTo(0, s.height - cut)
    ..lineTo(0, cut)
    ..close();

  @override
  bool shouldReclip(_Chamfer old) => old.cut != cut;
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller, this.onSettings, this.onInfo});
  final SonosController controller;
  final VoidCallback? onSettings;
  final VoidCallback? onInfo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 4, 0),
      child: Row(
        children: [
          const Icon(Icons.change_history, color: Colors.white, size: 22),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'PRISM',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                letterSpacing: 6,
                fontSize: 18,
              ),
            ),
          ),
          GroupAllButton(controller: controller, color: Colors.white),
          IconButton(
            tooltip: 'Speaker info',
            color: Colors.white,
            icon: const Icon(Icons.info_outline),
            onPressed: onInfo,
          ),
          IconButton(
            tooltip: 'Search for speakers',
            color: Colors.white,
            icon: const Icon(Icons.refresh),
            onPressed: controller.discovering ? null : controller.discover,
          ),
          if (onSettings != null)
            IconButton(
              tooltip: 'Settings',
              color: Colors.white,
              icon: const Icon(Icons.settings_outlined),
              onPressed: onSettings,
            ),
        ],
      ),
    );
  }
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
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 900;
        final stage = _Stage(
          controller: controller,
          group: group,
          onMusic: onMusic,
          maxCover: wide ? 380 : 300,
        );
        if (wide) {
          return Row(
            children: [
              Expanded(child: stage),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 8, 16, 16),
                child: Container(
                  alignment: Alignment.topCenter,
                  width: 340,
                  child: _RoomList(
                    controller: controller,
                    selected: group,
                    paletteOf: paletteOf,
                    onSelect: onSelect,
                  ),
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            Expanded(child: stage),
            _RoomStrip(
              controller: controller,
              selected: group,
              paletteOf: paletteOf,
              onSelect: onSelect,
            ),
          ],
        );
      },
    );
  }
}

/// The cover in its triangle, the track, and the controls.
class _Stage extends StatelessWidget {
  const _Stage({
    required this.controller,
    required this.group,
    required this.onMusic,
    required this.maxCover,
  });
  final SonosController controller;
  final SonosGroup group;
  final VoidCallback onMusic;
  final double maxCover;

  @override
  Widget build(BuildContext context) {
    final s = controller.stateOf(group);
    final t = s.track;
    final playing = isPlaying(s);
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.min(maxCover, box.maxWidth - 64);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: ConstrainedBox(
            // Centred top to bottom when there is room.
            constraints: BoxConstraints(minHeight: box.maxHeight - 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  children: [
                    _FramedCover(
                      url: t?.artUrl,
                      icon: trackIcon(t, playing: playing),
                      side: side,
                    ),
                    const SizedBox(height: 22),
                    _Controls(
                      controller: controller,
                      group: group,
                      onMusic: onMusic,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The cover cut into a triangle, with a white frame and a dark shadow.
class _FramedCover extends StatelessWidget {
  const _FramedCover({
    required this.url,
    required this.icon,
    required this.side,
  });
  final String? url;
  final IconData icon;
  final double side;

  @override
  Widget build(BuildContext context) {
    final h = side * 0.87;
    return SizedBox(
      width: side,
      height: h,
      child: Stack(
        children: [
          // The shadow: a dark triangle, a little lower and blurred.
          Positioned.fill(
            top: 10,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: ClipPath(
                clipper: const TriangleClipper(),
                child: const ColoredBox(color: Color(0x88000000)),
              ),
            ),
          ),
          Positioned.fill(
            child: ClipPath(
              clipper: const TriangleClipper(),
              child: url == null
                  ? ColoredBox(
                      color: Colors.white24,
                      child: Align(
                        alignment: const Alignment(0, 0.45),
                        child: Icon(
                          icon,
                          color: Colors.white,
                          size: side * 0.2,
                        ),
                      ),
                    )
                  : Image.network(
                      url!,
                      fit: BoxFit.cover,
                      alignment: const Alignment(0, 0.3),
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => ColoredBox(
                        color: Colors.white24,
                        child: Icon(icon, color: Colors.white),
                      ),
                    ),
            ),
          ),
          const Positioned.fill(
            child: CustomPaint(
              painter: _TriangleOutline(color: Colors.white, width: 4),
            ),
          ),
        ],
      ),
    );
  }
}

/// Play controls, volume and the sheets, on dark glass with cut corners.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.controller,
    required this.group,
    required this.onMusic,
  });
  final SonosController controller;
  final SonosGroup group;
  final VoidCallback onMusic;

  @override
  Widget build(BuildContext context) {
    final s = controller.stateOf(group);
    final playing = isPlaying(s);
    final canSkip = s.track?.canSkip != false;
    final theme = Theme.of(context);
    return ClipPath(
      clipper: const _Chamfer(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: ColoredBox(
          color: const Color(0x8C000000),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 6),
            child: Column(
              children: [
                Text(
                  group.label.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white70,
                    letterSpacing: 3,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    trackTitle(s.track),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      height: 1.15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                if (s.track?.artist.isNotEmpty == true)
                  Text(
                    s.track!.artist,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 15),
                  ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    ShuffleButton(controller: controller, group: group),
                    IconButton(
                      tooltip: 'Previous',
                      iconSize: 32,
                      color: Colors.white,
                      icon: const Icon(Icons.skip_previous),
                      onPressed: canSkip
                          ? () => controller.previous(group)
                          : null,
                    ),
                    _PlayButton(
                      playing: playing,
                      onPressed: () => controller.togglePlay(group),
                    ),
                    IconButton(
                      tooltip: 'Next',
                      iconSize: 32,
                      color: Colors.white,
                      icon: const Icon(Icons.skip_next),
                      onPressed: canSkip ? () => controller.next(group) : null,
                    ),
                    RepeatButton(controller: controller, group: group),
                  ],
                ),
                GroupVolumeSlider(controller: controller, group: group),
                Theme(
                  data: theme.copyWith(
                    textButtonTheme: TextButtonThemeData(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _Action(
                        icon: Icons.library_music_outlined,
                        label: 'Music',
                        onTap: onMusic,
                      ),
                      _Action(
                        icon: Icons.queue_music,
                        label: 'Queue',
                        onTap: () => showQueueSheet(context, controller, group),
                      ),
                      _Action(
                        icon: Icons.tune,
                        label: 'Sound',
                        onTap: () => showSoundSheet(context, controller, group),
                      ),
                      _Action(
                        icon: Icons.speaker_group_outlined,
                        label: 'Group',
                        onTap: controller.busy
                            ? null
                            : () => showGroupSheet(context, controller, group),
                      ),
                    ],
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

/// An icon with a small label under it.
class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = onTap == null ? Colors.white38 : Colors.white;
    // Shares the row with the others; long labels (large text) shrink.
    return Expanded(
      child: InkWell(
        onTap: onTap,
        customBorder: const BeveledRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(10)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(color: color, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The play button: white, with its corners cut like a gem.
class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.playing, required this.onPressed});
  final bool playing;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton.filled(
      tooltip: playing ? 'Pause' : 'Play',
      iconSize: 36,
      style: IconButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        minimumSize: const Size.square(64),
        shape: const BeveledRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
      ),
      icon: Icon(playing ? Icons.pause : Icons.play_arrow),
      onPressed: onPressed,
    );
  }
}

/// A room as a triangle: its cover inside, or its own colours.
class _RoomTriangle extends StatelessWidget {
  const _RoomTriangle({
    required this.controller,
    required this.group,
    required this.palette,
    required this.selected,
    required this.size,
    this.down = false,
  });
  final SonosController controller;
  final SonosGroup group;
  final List<Color> palette;
  final bool selected;
  final double size;
  final bool down;

  @override
  Widget build(BuildContext context) {
    final s = controller.stateOf(group);
    final url = s.track?.artUrl;
    final h = size * 0.87;
    final clip = TriangleClipper(down: down);
    return SizedBox(
      width: size,
      height: h,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipPath(
              clipper: clip,
              child: url == null
                  ? Mosaic(
                      palette: palette,
                      seed: group.coordinatorUuid.hashCode,
                    )
                  : Image.network(
                      url,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => Mosaic(palette: palette),
                    ),
            ),
          ),
          if (isPlaying(s))
            Align(
              alignment: Alignment(0, down ? -0.35 : 0.5),
              child: const Icon(
                Icons.graphic_eq,
                color: Colors.white,
                size: 18,
                shadows: [Shadow(blurRadius: 6)],
              ),
            ),
          Positioned.fill(
            child: CustomPaint(
              painter: _TriangleOutline(
                color: selected ? Colors.white : Colors.white38,
                width: selected ? 3 : 1.5,
                down: down,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Phones: the rooms as a row of triangles along the bottom.
class _RoomStrip extends StatelessWidget {
  const _RoomStrip({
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
    final groups = controller.groups;
    return SizedBox(
      height: 112,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        itemCount: groups.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final g = groups[i];
          final on = g.coordinatorUuid == selected.coordinatorUuid;
          return Tooltip(
            message: g.label,
            child: InkWell(
              onTap: () => onSelect(g),
              child: SizedBox(
                width: 84,
                child: Column(
                  children: [
                    _RoomTriangle(
                      controller: controller,
                      group: g,
                      palette: paletteOf(g),
                      selected: on,
                      size: 72,
                      // Alternate, like a band of tiles.
                      down: i.isOdd,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      g.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: on ? Colors.white : Colors.white70,
                        fontSize: 12,
                        fontWeight: on ? FontWeight.w800 : FontWeight.w500,
                        shadows: const [
                          Shadow(blurRadius: 4),
                          Shadow(blurRadius: 8),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Wide screens: the rooms as a list beside the stage.
class _RoomList extends StatelessWidget {
  const _RoomList({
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
    final groups = controller.groups;
    return ClipPath(
      clipper: const _Chamfer(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: ColoredBox(
          color: const Color(0x73000000),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              for (final (i, g) in groups.indexed)
                InkWell(
                  onTap: () => onSelect(g),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        _RoomTriangle(
                          controller: controller,
                          group: g,
                          palette: paletteOf(g),
                          selected:
                              g.coordinatorUuid == selected.coordinatorUuid,
                          size: 64,
                          down: i.isOdd,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                g.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                trackTitle(controller.stateOf(g).track),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white70),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
