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

const _led = TextStyle(
  fontFamily: 'monospace',
  fontFamilyFallback: ['Consolas', 'DejaVu Sans Mono', 'Courier New'],
  fontSize: 13,
  height: 1.2,
  fontWeight: FontWeight.bold,
);

/// The Winamp interface: small metal windows with a green LED display, a
/// spectrum, round transport buttons, a room list and a playlist editor.
/// The spectrum is decoration: it moves while music plays.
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

  SonosController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    final auth = widget.spotify;
    if (auth != null) _session = SpotifySession(auth, api: widget.spotifyApi);
    c.addListener(_sync);
    _sync();
  }

  void _sync() {
    final g = _active.resolve(c);
    final playing = g != null && isPlaying(c.stateOf(g));
    if (playing && !_anim.isAnimating) {
      _anim.repeat();
    } else if (!playing && _anim.isAnimating) {
      _anim.stop();
    }
  }

  @override
  void dispose() {
    c.removeListener(_sync);
    _anim.dispose();
    _session?.dispose();
    _active.dispose();
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([c, _active]),
      builder: (context, _) {
        final g = _active.resolve(c);
        return Scaffold(
          body: SafeArea(
            child: g == null
                ? NoSpeakersView(controller: c)
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: ListView(
                        padding: const EdgeInsets.all(8),
                        children: [
                          _Window(
                            title: 'SONSO',
                            child: _Player(
                              controller: c,
                              group: g,
                              anim: _anim,
                              onMusic: () => _music(g),
                              onSettings: widget.settings == null
                                  ? null
                                  : _settings,
                            ),
                          ),
                          const SizedBox(height: 6),
                          _Window(
                            title: 'ROOMS',
                            child: _Rooms(
                              controller: c,
                              active: g,
                              onSelect: (r) =>
                                  _active.value = r.coordinatorUuid,
                            ),
                          ),
                          const SizedBox(height: 6),
                          _Window(
                            title: 'PLAYLIST EDITOR',
                            child: SizedBox(
                              height: 240,
                              child: _Playlist(controller: c, group: g),
                            ),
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

const _metal = Color(0xFF3A3C4C);
const _metalLight = Color(0xFF5E6076);
const _metalDark = Color(0xFF15161E);

/// A window with a bevelled frame and a striped title bar.
class _Window extends StatelessWidget {
  const _Window({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _metal,
        border: const Border(
          top: BorderSide(color: _metalLight, width: 2),
          left: BorderSide(color: _metalLight, width: 2),
          bottom: BorderSide(color: _metalDark, width: 2),
          right: BorderSide(color: _metalDark, width: 2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 16,
            margin: const EdgeInsets.all(2),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF7A5C1E), Color(0xFF3A2C10)],
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              '===  $title  ===',
              style: const TextStyle(
                color: Color(0xFFE8D9A8),
                fontSize: 10,
                letterSpacing: 2,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Padding(padding: const EdgeInsets.all(6), child: child),
        ],
      ),
    );
  }
}

/// The black LED panel look.
Widget _display({required Widget child, double? height}) => Container(
  height: height,
  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
  decoration: const BoxDecoration(
    color: Colors.black,
    border: Border(
      top: BorderSide(color: _metalDark, width: 2),
      left: BorderSide(color: _metalDark, width: 2),
      bottom: BorderSide(color: _metalLight, width: 2),
      right: BorderSide(color: _metalLight, width: 2),
    ),
  ),
  child: child,
);

class _Player extends StatelessWidget {
  const _Player({
    required this.controller,
    required this.group,
    required this.anim,
    required this.onMusic,
    this.onSettings,
  });
  final SonosController controller;
  final SonosGroup group;
  final Animation<double> anim;
  final VoidCallback onMusic;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final green = Theme.of(context).colorScheme.primary;
    final s = controller.stateOf(group);
    final playing = isPlaying(s);
    final t = s.track;
    final line = [
      if (t != null && t.artist.isNotEmpty) t.artist,
      trackTitle(t),
    ].join(' - ');
    final num = t?.queueNumber;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _display(
              height: 56,
              child: SizedBox(
                width: 84,
                child: _Spectrum(anim: anim, playing: playing, color: green),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _display(
                height: 56,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Marquee(
                      text: '${num != null ? '$num. ' : ''}$line  ***  ',
                      color: green,
                      animate: playing,
                      anim: anim,
                    ),
                    const Spacer(),
                    Text(
                      '${playing
                          ? 'PLAY'
                          : s.playState == PlayState.paused
                          ? 'PAUSE'
                          : 'STOP'}'
                      '  ${group.label.toUpperCase()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _led.copyWith(color: green, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            _Btn(
              icon: Icons.skip_previous,
              label: 'Previous',
              onTap: () => controller.previous(group),
            ),
            _Btn(
              icon: playing ? Icons.pause : Icons.play_arrow,
              label: playing ? 'Pause' : 'Play',
              onTap: () => controller.togglePlay(group),
            ),
            _Btn(
              icon: Icons.skip_next,
              label: 'Next',
              onTap: () => controller.next(group),
            ),
            const Spacer(),
            _TextBtn(label: 'OPEN', onTap: onMusic),
            if (onSettings != null) ...[
              const SizedBox(width: 4),
              _TextBtn(label: 'SET', onTap: onSettings!),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text('VOL', style: _led.copyWith(color: green, fontSize: 11)),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 6,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 7,
                  ),
                  activeTrackColor: green,
                  inactiveTrackColor: Colors.black,
                  thumbColor: const Color(0xFFD0D0DC),
                  overlayShape: SliderComponentShape.noOverlay,
                ),
                child: _volume(),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _volume() {
    final s = controller.stateOf(group);
    final single = group.members.length == 1;
    final solo = group.coordinator;
    final value = single
        ? (s.volumes[solo.uuid] ?? s.groupVolume)
        : s.groupVolume;
    return Slider(
      value: value.clamp(0, 100).toDouble(),
      max: 100,
      onChangeStart: single
          ? null
          : (_) => controller.beginGroupVolumeChange(group),
      onChanged: (v) => single
          ? controller.setSpeakerVolume(group, solo, v.round())
          : controller.setGroupVolume(group, v.round()),
    );
  }
}

class _Btn extends StatelessWidget {
  const _Btn({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 4),
    child: Tooltip(
      message: label,
      child: InkWell(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 30,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF8A8CA0), Color(0xFF50526A)],
            ),
            border: Border(
              top: BorderSide(color: Color(0xFFB4B6C8)),
              left: BorderSide(color: Color(0xFFB4B6C8)),
              bottom: BorderSide(color: _metalDark, width: 2),
              right: BorderSide(color: _metalDark, width: 2),
            ),
          ),
          child: Icon(icon, size: 20, color: const Color(0xFF101018)),
        ),
      ),
    ),
  );
}

class _TextBtn extends StatelessWidget {
  const _TextBtn({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Color(0xFF50526A),
        border: Border(
          top: BorderSide(color: Color(0xFFB4B6C8)),
          left: BorderSide(color: Color(0xFFB4B6C8)),
          bottom: BorderSide(color: _metalDark, width: 2),
          right: BorderSide(color: _metalDark, width: 2),
        ),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: Color(0xFFE8E8F0),
        ),
      ),
    ),
  );
}

/// Bars that dance while music plays.
class _Spectrum extends StatelessWidget {
  const _Spectrum({
    required this.anim,
    required this.playing,
    required this.color,
  });
  final Animation<double> anim;
  final bool playing;
  final Color color;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: anim,
    builder: (context, _) =>
        CustomPaint(painter: _SpectrumPainter(anim.value, playing, color)),
  );
}

class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter(this.t, this.playing, this.color);
  final double t;
  final bool playing;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const bars = 14;
    final w = size.width / bars;
    for (var i = 0; i < bars; i++) {
      final h = playing
          ? (0.15 +
                    0.85 *
                        (0.5 + 0.5 * sin(t * 2 * pi * (3 + i % 4) + i * 1.7))) *
                size.height
          : 2.0;
      // Classic look: green low, yellow, then red at the top.
      final seg = (h / 4).floor();
      for (var s = 0; s < seg; s++) {
        final f = s * 4 / size.height;
        final c = f > 0.8
            ? const Color(0xFFE03030)
            : f > 0.55
            ? const Color(0xFFE0D030)
            : color;
        canvas.drawRect(
          Rect.fromLTWH(i * w + 1, size.height - (s + 1) * 4, w - 2, 3),
          Paint()..color = c,
        );
      }
      if (seg == 0) {
        canvas.drawRect(
          Rect.fromLTWH(i * w + 1, size.height - 2, w - 2, 2),
          Paint()..color = color.withValues(alpha: 0.5),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SpectrumPainter old) =>
      old.t != t || old.playing != playing || old.color != color;
}

/// The LED title that scrolls while playing, and sits still otherwise.
class _Marquee extends StatelessWidget {
  const _Marquee({
    required this.text,
    required this.color,
    required this.animate,
    required this.anim,
  });
  final String text;
  final Color color;
  final bool animate;
  final Animation<double> anim;

  @override
  Widget build(BuildContext context) {
    final style = _led.copyWith(color: color);
    return SizedBox(
      height: 18,
      child: LayoutBuilder(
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
      ),
    );
  }
}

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
    final green = Theme.of(context).colorScheme.primary;
    return _display(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final g in controller.groups)
            InkWell(
              onTap: () => onSelect(g),
              child: Container(
                color: g.coordinatorUuid == active.coordinatorUuid
                    ? const Color(0xFF0000A0)
                    : null,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        g.label.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _led.copyWith(color: green),
                      ),
                    ),
                    if (isPlaying(controller.stateOf(g)))
                      Text('▶', style: _led.copyWith(color: green)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Playlist extends StatefulWidget {
  const _Playlist({required this.controller, required this.group});
  final SonosController controller;
  final SonosGroup group;

  @override
  State<_Playlist> createState() => _PlaylistState();
}

class _PlaylistState extends State<_Playlist> {
  List<TrackInfo>? _tracks;
  String? _key;

  @override
  Widget build(BuildContext context) {
    final green = Theme.of(context).colorScheme.primary;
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
    return _display(
      child: tracks == null
          ? Text('LOADING...', style: _led.copyWith(color: green))
          : tracks.isEmpty
          ? Text('PLAYLIST EMPTY', style: _led.copyWith(color: green))
          : ListView.builder(
              itemCount: tracks.length,
              itemBuilder: (context, i) {
                final t = tracks[i];
                final now = current?.queueNumber == i + 1;
                return InkWell(
                  onTap: () => widget.controller.playQueueItem(g, i),
                  child: Text(
                    '${i + 1}. ${t.artist.isEmpty ? '' : '${t.artist} - '}${t.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _led.copyWith(
                      color: now ? Colors.white : green,
                      fontSize: 12,
                    ),
                  ),
                );
              },
            ),
    );
  }
}
