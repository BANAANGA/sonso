import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../settings/app_settings.dart';
import '../../sonos/models.dart';
import '../../sonos/sonos_controller.dart';
import '../../spotify/spotify_api.dart';
import '../../spotify/spotify_auth.dart';
import '../home_page.dart';
import '../music_sources.dart';
import '../player_common.dart';
import '../settings_page.dart';

// The classic Winamp 2 look: a small dark-steel main window with a green LED
// clock and title, a spectrum, sliders and little transport buttons; an
// equalizer with ten bars; and a playlist with green text on black.

const _led = TextStyle(
  fontFamily: 'monospace',
  fontFamilyFallback: ['Consolas', 'DejaVu Sans Mono', 'Courier New'],
  fontSize: 10,
  height: 1.1,
  fontWeight: FontWeight.bold,
);

const _body = Color(0xFF2A2C3E);
const _edgeLight = Color(0xFF6F7390);
const _edgeDark = Color(0xFF0C0D14);
const _green = Color(0xFF00E000);
const _designWidth = 275.0;

String _mmss(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// The Winamp interface. The spectrum is decoration: it moves while music
/// plays. Everything else is real: time, seek, shuffle, repeat, volume, the
/// ten bars (the low four set the bass, the high four the treble) and the
/// playlist.
class WinampHome extends StatefulWidget {
  const WinampHome({
    super.key,
    required this.controller,
    this.spotify,
    this.settings,
    this.spotifyApi,
  });
  final SonosController controller;
  final SpotifyAuth? spotify;
  final AppSettings? settings;
  final SpotifyApi? spotifyApi;

  @override
  State<WinampHome> createState() => _WinampHomeState();
}

class _WinampHomeState extends State<WinampHome>
    with SingleTickerProviderStateMixin {
  final _active = ActiveRoom();
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );
  SpotifySession? _session;
  Timer? _clock;
  bool _showEq = true;
  bool _showList = true;
  String? _eqLoadedFor;

  // The clock between polls: remember when the position was last read.
  TrackInfo? _lastTrack;
  DateTime _positionAt = DateTime.now();

  SonosController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    final auth = widget.spotify;
    if (auth != null) _session = SpotifySession(auth, api: widget.spotifyApi);
    c.addListener(_sync);
    _sync();
    _clock = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() {});
    });
  }

  void _sync() {
    final g = _active.resolve(c);
    final playing = g != null && isPlaying(c.stateOf(g));
    if (playing && !_anim.isAnimating) {
      _anim.repeat();
    } else if (!playing && _anim.isAnimating) {
      _anim.stop();
    }
    final track = g == null ? null : c.stateOf(g).track;
    if (!identical(track, _lastTrack)) {
      _lastTrack = track;
      _positionAt = DateTime.now();
    }
  }

  @override
  void dispose() {
    c.removeListener(_sync);
    _clock?.cancel();
    _anim.dispose();
    _session?.dispose();
    _active.dispose();
    super.dispose();
  }

  Duration? _position(SonosGroup g) {
    final t = c.stateOf(g).track;
    final p = t?.position;
    if (p == null) return null;
    final moved = isPlaying(c.stateOf(g))
        ? DateTime.now().difference(_positionAt)
        : Duration.zero;
    final now = p + moved;
    final d = t!.duration;
    return d != null && now > d ? d : now;
  }

  void _music(SonosGroup g) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.85,
      child: MusicSources(
        controller: c,
        group: () => _active.resolve(c) ?? g,
        session: _session,
        header: 'Open',
      ),
    ),
  );

  void _settings() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => SettingsPage(
        settings: widget.settings!,
        spotify: widget.spotify,
        controller: c,
      ),
    ),
  );

  /// Scales a window designed at 275 px wide up to the screen.
  Widget _scaled(Widget w, double height) => FittedBox(
    fit: BoxFit.fitWidth,
    child: SizedBox(width: _designWidth, height: height, child: w),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([c, _active]),
      builder: (context, _) {
        final g = _active.resolve(c);
        if (g != null && _eqLoadedFor != g.coordinatorUuid && c.isSonos(g)) {
          _eqLoadedFor = g.coordinatorUuid;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) c.loadEq(g.members);
          });
        }
        return Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: g == null
                ? NoSpeakersView(controller: c)
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        children: [
                          _scaled(
                            _Main(
                              controller: c,
                              group: g,
                              anim: _anim,
                              position: _position(g),
                              eqOn: _showEq,
                              listOn: _showList,
                              onEq: () => setState(() => _showEq = !_showEq),
                              onList: () =>
                                  setState(() => _showList = !_showList),
                              onMusic: () => _music(g),
                              onSettings: widget.settings == null
                                  ? null
                                  : _settings,
                            ),
                            138,
                          ),
                          if (_showEq)
                            _scaled(_Equalizer(controller: c, group: g), 116),
                          if (c.groups.length > 1)
                            _scaled(
                              _Rooms(
                                controller: c,
                                active: g,
                                onSelect: (r) =>
                                    _active.value = r.coordinatorUuid,
                              ),
                              28.0 + 14 * c.groups.length,
                            ),
                          if (_showList)
                            _scaled(
                              _Playlist(
                                controller: c,
                                group: g,
                                onAdd: () => _music(g),
                                position: _position(g),
                              ),
                              232,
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

// ---------------- Window chrome ----------------

BoxDecoration _frame() => const BoxDecoration(
  color: _body,
  border: Border(
    top: BorderSide(color: _edgeLight, width: 1),
    left: BorderSide(color: _edgeLight, width: 1),
    bottom: BorderSide(color: _edgeDark, width: 1),
    right: BorderSide(color: _edgeDark, width: 1),
  ),
);

/// The blue striped title bar.
class _TitleBar extends StatelessWidget {
  const _TitleBar(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    Widget stripes() => Expanded(
      child: Container(
        height: 6,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: const BoxDecoration(
          border: Border.symmetric(
            horizontal: BorderSide(color: Color(0xFF8C93C8), width: 1),
          ),
        ),
      ),
    );
    return Container(
      height: 14,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3C4A86), Color(0xFF1C2350)],
        ),
      ),
      child: Row(
        children: [
          stripes(),
          Text(
            title,
            style: const TextStyle(
              color: Color(0xFFD8DCF8),
              fontSize: 8.5,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
            ),
          ),
          stripes(),
        ],
      ),
    );
  }
}

Widget _lcd({required Widget child, EdgeInsets? padding}) => Container(
  padding: padding ?? const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
  decoration: const BoxDecoration(
    color: Colors.black,
    border: Border(
      top: BorderSide(color: _edgeDark, width: 1),
      left: BorderSide(color: _edgeDark, width: 1),
      bottom: BorderSide(color: _edgeLight, width: 1),
      right: BorderSide(color: _edgeLight, width: 1),
    ),
  ),
  child: child,
);

/// A small metal button.
class _Key extends StatelessWidget {
  const _Key({
    this.icon,
    this.label,
    required this.onTap,
    this.w = 23,
    this.h = 18,
    this.lit = false,
    this.tooltip,
  });
  final IconData? icon;
  final String? label;
  final VoidCallback? onTap;
  final double w;
  final double h;
  final bool lit;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final fg = lit ? _green : const Color(0xFFD4D6E8);
    final key = GestureDetector(
      onTap: onTap,
      child: Container(
        width: w,
        height: h,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF5A5E7C), Color(0xFF30334A)],
          ),
          border: Border(
            top: BorderSide(color: Color(0xFF9296B4)),
            left: BorderSide(color: Color(0xFF9296B4)),
            bottom: BorderSide(color: _edgeDark),
            right: BorderSide(color: _edgeDark),
          ),
        ),
        child: icon != null
            ? Icon(icon, size: h - 6, color: fg)
            : Text(
                label!,
                style: TextStyle(
                  color: fg,
                  fontSize: 7.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
      ),
    );
    return tooltip == null ? key : Tooltip(message: tooltip!, child: key);
  }
}

/// A slider drawn like Winamp's: a groove and a small grey or orange block.
class _WSlider extends StatelessWidget {
  const _WSlider({
    required this.value,
    required this.onChanged,
    this.onEnd,
    this.vertical = false,
    this.rainbow = false,
    this.thumbColor = const Color(0xFFC8CAD8),
    this.thumbSize,
    this.enabled = true,
  });

  /// 0 to 1. For vertical sliders 1 is the top.
  final double value;
  final ValueChanged<double> onChanged;
  final VoidCallback? onEnd;
  final bool vertical;
  final bool rainbow;
  final Color thumbColor;
  final Size? thumbSize;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final len = vertical ? box.maxHeight : box.maxWidth;
        void at(Offset p) {
          final t = vertical ? 1 - p.dy / len : p.dx / len;
          onChanged(t.clamp(0.0, 1.0));
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (d) => at(d.localPosition) : null,
          onPanUpdate: enabled ? (d) => at(d.localPosition) : null,
          onPanEnd: enabled ? (_) => onEnd?.call() : null,
          onTapUp: enabled ? (_) => onEnd?.call() : null,
          child: CustomPaint(
            size: Size(box.maxWidth, box.maxHeight),
            painter: _SliderPainter(
              value.clamp(0, 1),
              vertical,
              rainbow,
              thumbColor,
              thumbSize ?? (vertical ? const Size(11, 6) : const Size(10, 9)),
              enabled,
            ),
          ),
        );
      },
    );
  }
}

class _SliderPainter extends CustomPainter {
  _SliderPainter(
    this.v,
    this.vertical,
    this.rainbow,
    this.thumb,
    this.thumbSize,
    this.enabled,
  );
  final double v;
  final bool vertical;
  final bool rainbow;
  final Color thumb;
  final Size thumbSize;
  final bool enabled;

  @override
  void paint(Canvas canvas, Size size) {
    final groove = vertical
        ? Rect.fromCenter(
            center: size.center(Offset.zero),
            width: 4,
            height: size.height,
          )
        : Rect.fromCenter(
            center: size.center(Offset.zero),
            width: size.width,
            height: 4,
          );
    final paint = Paint();
    if (rainbow) {
      paint.shader = LinearGradient(
        begin: vertical ? Alignment.topCenter : Alignment.centerLeft,
        end: vertical ? Alignment.bottomCenter : Alignment.centerRight,
        colors: vertical
            ? const [Color(0xFFE03030), Color(0xFFE0D030), Color(0xFF00C000)]
            : const [Color(0xFF00C000), Color(0xFFE0D030), Color(0xFFE03030)],
      ).createShader(groove);
    } else {
      paint.color = Colors.black;
    }
    canvas.drawRect(groove, paint);
    final c = vertical
        ? Offset(
            size.width / 2,
            thumbSize.height / 2 + (1 - v) * (size.height - thumbSize.height),
          )
        : Offset(
            thumbSize.width / 2 + v * (size.width - thumbSize.width),
            size.height / 2,
          );
    final r = Rect.fromCenter(
      center: c,
      width: thumbSize.width,
      height: thumbSize.height,
    );
    canvas.drawRect(
      r,
      Paint()..color = enabled ? thumb : const Color(0xFF666878),
    );
    canvas.drawRect(
      r,
      Paint()
        ..color = _edgeDark
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_SliderPainter old) =>
      old.v != v || old.thumb != thumb || old.enabled != enabled;
}

// ---------------- Main window ----------------

class _Main extends StatelessWidget {
  const _Main({
    required this.controller,
    required this.group,
    required this.anim,
    required this.position,
    required this.eqOn,
    required this.listOn,
    required this.onEq,
    required this.onList,
    required this.onMusic,
    this.onSettings,
  });
  final SonosController controller;
  final SonosGroup group;
  final Animation<double> anim;
  final Duration? position;
  final bool eqOn;
  final bool listOn;
  final VoidCallback onEq;
  final VoidCallback onList;
  final VoidCallback onMusic;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final s = controller.stateOf(group);
    final playing = isPlaying(s);
    final t = s.track;
    final duration = t?.duration;
    final num = t?.queueNumber;
    final line = [
      if (num != null) '$num.',
      if (t != null && t.artist.isNotEmpty) '${t.artist} -',
      trackTitle(t),
      if (duration != null) '(${_mmss(duration)})',
    ].join(' ');
    final single = group.members.length == 1;
    final vol = single
        ? (s.volumes[group.coordinator.uuid] ?? s.groupVolume)
        : s.groupVolume;
    final ready = t?.kind == TrackKind.music && duration != null;
    final frac = ready && duration.inSeconds > 0 && position != null
        ? position!.inSeconds / duration.inSeconds
        : 0.0;
    final state = playing
        ? 'PLAYING'
        : s.playState == PlayState.paused
        ? 'PAUSED'
        : 'STOPPED';

    return Container(
      decoration: _frame(),
      child: Column(
        children: [
          const _TitleBar('WINAMP'),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 5, 6, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    _lcd(
                      child: SizedBox(
                        width: 70,
                        height: 24,
                        child: Center(
                          child: Text(
                            position == null ? '-:--' : _mmss(position!),
                            style: _led.copyWith(
                              color: _green,
                              fontSize: 22,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    _lcd(
                      padding: const EdgeInsets.all(1),
                      child: SizedBox(
                        width: 74,
                        height: 14,
                        child: _Spectrum(anim: anim, playing: playing),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _lcd(
                        child: SizedBox(
                          height: 12,
                          child: _Marquee(
                            text: '$line  ***  ',
                            animate: playing,
                            anim: anim,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          _lcd(
                            child: SizedBox(
                              width: 52,
                              child: Text(
                                state,
                                style: _led.copyWith(
                                  color: _green,
                                  fontSize: 8,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            child: _lcd(
                              child: Text(
                                group.label.toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _led.copyWith(
                                  color: _green,
                                  fontSize: 8,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      SizedBox(
                        height: 11,
                        child: Row(
                          children: [
                            Expanded(
                              child: _WSlider(
                                value: vol / 100,
                                rainbow: true,
                                onChanged: (v) {
                                  final n = (v * 100).round();
                                  single
                                      ? controller.setSpeakerVolume(
                                          group,
                                          group.coordinator,
                                          n,
                                        )
                                      : controller.setGroupVolume(group, n);
                                },
                                onEnd: null,
                              ),
                            ),
                            const SizedBox(width: 4),
                            _Key(
                              label: 'EQ',
                              w: 23,
                              h: 12,
                              lit: eqOn,
                              onTap: onEq,
                              tooltip: 'Equalizer',
                            ),
                            const SizedBox(width: 2),
                            _Key(
                              label: 'PL',
                              w: 23,
                              h: 12,
                              lit: listOn,
                              onTap: onList,
                              tooltip: 'Playlist',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
            child: SizedBox(
              height: 10,
              child:
                  _WSlider(
                    value: frac.clamp(0.0, 1.0),
                    thumbColor: const Color(0xFFE0A030),
                    thumbSize: const Size(28, 9),
                    enabled: ready,
                    onChanged: (v) {},
                    onEnd: null,
                  ).withSeek(
                    enabled: ready,
                    duration: duration,
                    onSeek: (d) => controller.seek(group, d),
                    value: frac,
                  ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 5, 6, 0),
            child: Row(
              children: [
                _Key(
                  icon: Icons.skip_previous,
                  tooltip: 'Previous',
                  onTap: () => controller.previous(group),
                ),
                _Key(
                  icon: Icons.play_arrow,
                  tooltip: 'Play',
                  onTap: playing ? null : () => controller.togglePlay(group),
                ),
                _Key(
                  icon: Icons.pause,
                  tooltip: 'Pause',
                  onTap: playing ? () => controller.togglePlay(group) : null,
                ),
                _Key(
                  icon: Icons.stop,
                  tooltip: 'Stop',
                  onTap: playing ? () => controller.togglePlay(group) : null,
                ),
                _Key(
                  icon: Icons.skip_next,
                  tooltip: 'Next',
                  onTap: () => controller.next(group),
                ),
                const SizedBox(width: 4),
                _Key(
                  icon: Icons.eject,
                  tooltip: 'Open music',
                  w: 22,
                  onTap: onMusic,
                ),
                const SizedBox(width: 6),
                _Key(
                  label: 'SHUFFLE',
                  w: 47,
                  h: 15,
                  lit: s.shuffle,
                  onTap: controller.isSonos(group)
                      ? () => controller.setPlayMode(group, shuffle: !s.shuffle)
                      : null,
                ),
                const SizedBox(width: 2),
                _Key(
                  icon: Icons.repeat,
                  tooltip: 'Repeat',
                  w: 28,
                  h: 15,
                  lit: s.repeat,
                  onTap: controller.isSonos(group)
                      ? () => controller.setPlayMode(group, repeat: !s.repeat)
                      : null,
                ),
                const Spacer(),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 3, 6, 0),
            child: Row(
              children: [
                _Key(
                  icon: controller.groupMuted(group)
                      ? Icons.volume_off
                      : Icons.volume_up,
                  tooltip: controller.groupMuted(group) ? 'Unmute' : 'Mute',
                  w: 20,
                  h: 15,
                  lit: controller.groupMuted(group),
                  onTap: () => controller.toggleMuteGroup(group),
                ),
                if (group.members.length > 1) ...[
                  const SizedBox(width: 2),
                  _Key(
                    icon: Icons.equalizer,
                    tooltip: 'Same volume for all speakers',
                    w: 20,
                    h: 15,
                    onTap: () => controller.syncVolumes(group),
                  ),
                ],
                if (controller.canGroupAll) ...[
                  const SizedBox(width: 2),
                  _Key(
                    icon: controller.allGrouped
                        ? Icons.call_split
                        : Icons.merge_type,
                    tooltip: controller.allGrouped
                        ? 'Ungroup all'
                        : 'Group all rooms',
                    w: 20,
                    h: 15,
                    onTap: controller.busy ? null : controller.toggleGroupAll,
                  ),
                ],
                const Spacer(),
                if (onSettings != null)
                  _Key(
                    icon: Icons.settings,
                    tooltip: 'Settings',
                    w: 20,
                    h: 15,
                    onTap: onSettings,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

extension on _WSlider {
  /// The seek bar only reports a position when the finger lifts.
  Widget withSeek({
    required bool enabled,
    required Duration? duration,
    required ValueChanged<Duration> onSeek,
    required double value,
  }) => _SeekBar(
    enabled: enabled,
    duration: duration,
    onSeek: onSeek,
    value: value,
  );
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({
    required this.enabled,
    required this.duration,
    required this.onSeek,
    required this.value,
  });
  final bool enabled;
  final Duration? duration;
  final ValueChanged<Duration> onSeek;
  final double value;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) => _WSlider(
    value: _drag ?? widget.value,
    thumbColor: const Color(0xFFE0A030),
    thumbSize: const Size(28, 9),
    enabled: widget.enabled,
    onChanged: (v) => setState(() => _drag = v),
    onEnd: () {
      final v = _drag;
      final d = widget.duration;
      setState(() => _drag = null);
      if (v != null && d != null) {
        widget.onSeek(Duration(seconds: (v * d.inSeconds).round()));
      }
    },
  );
}

/// Bars that dance while music plays.
class _Spectrum extends StatelessWidget {
  const _Spectrum({required this.anim, required this.playing});
  final Animation<double> anim;
  final bool playing;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: anim,
    builder: (context, _) =>
        CustomPaint(painter: _SpectrumPainter(anim.value, playing)),
  );
}

class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter(this.t, this.playing);
  final double t;
  final bool playing;

  @override
  void paint(Canvas canvas, Size size) {
    const bars = 19;
    final w = size.width / bars;
    for (var i = 0; i < bars; i++) {
      final h = playing
          ? (0.1 +
                    0.9 *
                        (0.5 + 0.5 * sin(t * 2 * pi * (3 + i % 4) + i * 1.7))) *
                size.height
          : 1.0;
      final seg = max(1, (h / 2).floor());
      for (var s = 0; s < seg; s++) {
        final f = s * 2 / size.height;
        final c = f > 0.8
            ? const Color(0xFFE03030)
            : f > 0.5
            ? const Color(0xFFE0D030)
            : _green;
        canvas.drawRect(
          Rect.fromLTWH(i * w, size.height - (s + 1) * 2, w - 1, 1.5),
          Paint()..color = c,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SpectrumPainter old) =>
      old.t != t || old.playing != playing;
}

/// The LED title that scrolls while playing, and sits still otherwise.
class _Marquee extends StatelessWidget {
  const _Marquee({
    required this.text,
    required this.animate,
    required this.anim,
  });
  final String text;
  final bool animate;
  final Animation<double> anim;

  @override
  Widget build(BuildContext context) {
    final style = _led.copyWith(color: _green, fontSize: 9.5);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          maxLines: 1,
          textDirection: TextDirection.ltr,
        )..layout();
        final w = painter.width;
        if (!animate || w <= box.maxWidth) {
          return Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: style,
          );
        }
        return ClipRect(
          child: AnimatedBuilder(
            animation: anim,
            builder: (context, _) {
              final dx = -((anim.value * 6) % 1) * w;
              return Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  for (final off in [0.0, w])
                    Positioned(
                      left: dx + off,
                      top: 0,
                      child: Text(text, softWrap: false, style: style),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

// ---------------- Equalizer ----------------

class _Equalizer extends StatelessWidget {
  const _Equalizer({required this.controller, required this.group});
  final SonosController controller;
  final SonosGroup group;

  static const _labels = [
    '70',
    '180',
    '320',
    '600',
    '1K',
    '3K',
    '6K',
    '12K',
    '14K',
    '16K',
  ];

  @override
  Widget build(BuildContext context) {
    final eq =
        controller.eq[group.coordinatorUuid] ??
        group.members
            .map((m) => controller.eq[m.uuid])
            .whereType<SpeakerEq>()
            .firstOrNull;
    final enabled = eq != null && controller.isSonos(group);

    Widget band(int i) {
      // 0-3 follow the bass, 6-9 the treble; the two in the middle rest.
      final isBass = i < 4;
      final isTreble = i > 5;
      final live = enabled && (isBass || isTreble);
      final v = eq == null
          ? 0
          : isBass
          ? eq.bass
          : isTreble
          ? eq.treble
          : 0;
      return Expanded(
        child: Column(
          children: [
            Expanded(
              child: _WSlider(
                vertical: true,
                rainbow: true,
                enabled: live,
                value: (v + 10) / 20,
                onChanged: (x) {
                  final n = (x * 20 - 10).round();
                  isBass
                      ? controller.setGroupBass(group, n)
                      : controller.setGroupTreble(group, n);
                },
              ),
            ),
            const SizedBox(height: 3),
            Text(
              _labels[i],
              style: const TextStyle(color: Color(0xFFB8BCD8), fontSize: 6.5),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: _frame(),
      child: Column(
        children: [
          const _TitleBar('WINAMP EQUALIZER'),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 5, 6, 4),
            child: SizedBox(
              height: 88,
              child: Row(
                children: [
                  Column(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: [
                      _Key(
                        label: 'LOUD',
                        w: 32,
                        h: 14,
                        lit: eq?.loudness == true,
                        tooltip: 'Loudness',
                        onTap: enabled
                            ? () => controller.setGroupLoudness(
                                group,
                                !eq.loudness,
                              )
                            : null,
                      ),
                      const SizedBox(height: 4),
                      _Key(
                        label: 'RESET',
                        w: 32,
                        h: 14,
                        tooltip: 'Flat sound',
                        onTap: enabled
                            ? () => controller.resetEq(group.members)
                            : null,
                      ),
                      const Spacer(),
                      const Text(
                        '+10 dB\n\n  0 dB\n\n-10 dB',
                        style: TextStyle(
                          color: Color(0xFFB8BCD8),
                          fontSize: 6.5,
                          height: 1.0,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Row(
                      children: [for (var i = 0; i < 10; i++) band(i)],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- Rooms and playlist ----------------

class _Rooms extends StatelessWidget {
  const _Rooms({
    required this.controller,
    required this.active,
    required this.onSelect,
  });
  final SonosController controller;
  final SonosGroup active;
  final void Function(SonosGroup) onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: _frame(),
      child: Column(
        children: [
          const _TitleBar('WINAMP ROOMS'),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: _lcd(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final g in controller.groups)
                      GestureDetector(
                        onTap: () => onSelect(g),
                        child: Container(
                          height: 14,
                          color: g.coordinatorUuid == active.coordinatorUuid
                              ? const Color(0xFF0000C0)
                              : null,
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  g.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _led.copyWith(
                                    color: _green,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                              if (isPlaying(controller.stateOf(g)))
                                Text('▶', style: _led.copyWith(color: _green)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Playlist extends StatefulWidget {
  const _Playlist({
    required this.controller,
    required this.group,
    required this.onAdd,
    required this.position,
  });
  final SonosController controller;
  final SonosGroup group;
  final VoidCallback onAdd;
  final Duration? position;

  @override
  State<_Playlist> createState() => _PlaylistState();
}

class _PlaylistState extends State<_Playlist> {
  List<TrackInfo>? _tracks;
  String? _key;

  @override
  Widget build(BuildContext context) {
    final g = widget.group;
    final current = widget.controller.stateOf(g).track;
    final key =
        '${g.coordinatorUuid}/${current?.queueNumber}/${current?.title}';
    if (key != _key) {
      _key = key;
      widget.controller.loadQueue(g).then((q) {
        if (mounted && _key == key) setState(() => _tracks = q);
      });
    }
    final tracks = _tracks;
    final now = current?.queueNumber;
    return Container(
      decoration: _frame(),
      child: Column(
        children: [
          const _TitleBar('WINAMP PLAYLIST'),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(5, 4, 5, 2),
              child: _lcd(
                child: tracks == null
                    ? Text(
                        'LOADING...',
                        style: _led.copyWith(color: _green, fontSize: 10),
                      )
                    : tracks.isEmpty
                    ? Text(
                        'PLAYLIST EMPTY',
                        style: _led.copyWith(color: _green, fontSize: 10),
                      )
                    : ListView.builder(
                        padding: EdgeInsets.zero,
                        itemCount: tracks.length,
                        itemBuilder: (context, i) {
                          final t = tracks[i];
                          return GestureDetector(
                            onTap: () => widget.controller.playQueueItem(g, i),
                            child: Container(
                              height: 13,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                '${i + 1}. ${t.artist.isEmpty ? '' : '${t.artist} - '}${t.title}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _led.copyWith(
                                  color: now == i + 1 ? Colors.white : _green,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(5, 0, 5, 4),
            child: Row(
              children: [
                _Key(label: 'ADD', w: 30, h: 14, onTap: widget.onAdd),
                const SizedBox(width: 6),
                Text(
                  tracks == null ? '' : '${now ?? 0}/${tracks.length} TRACKS',
                  style: _led.copyWith(color: _green, fontSize: 9),
                ),
                const Spacer(),
                _lcd(
                  child: Text(
                    widget.position == null ? '0:00' : _mmss(widget.position!),
                    style: _led.copyWith(color: _green, fontSize: 9),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
