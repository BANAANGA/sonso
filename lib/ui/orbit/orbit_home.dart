import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../settings/app_settings.dart';
import '../../sonos/models.dart';
import '../../sonos/sonos_controller.dart';
import '../../spotify/spotify_api.dart';
import '../../spotify/spotify_auth.dart';
import '../home_page.dart';
import '../music_sources.dart';
import '../music_widgets.dart';
import '../player_common.dart';
import '../settings_page.dart';

/// Orbit: a canvas instead of lists. Every room is an orb: its cover spins
/// while it plays and the ring around it is the volume. Music lives in a dock
/// of covers; you play something by dropping it on a room, and you group rooms
/// by dropping one orb on another.
class OrbitHome extends StatefulWidget {
  const OrbitHome({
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
  State<OrbitHome> createState() => _OrbitHomeState();
}

/// Something from the dock that can be dropped on a room.
class _Drop {
  const _Drop({
    required this.title,
    required this.imageUrl,
    required this.icon,
    required this.play,
  });
  final String title;
  final String? imageUrl;
  final IconData icon;
  final Future<bool> Function(SonosGroup) play;
}

/// A speaker dragged out of its group.
class _Member {
  const _Member(this.group, this.speaker);
  final SonosGroup group;
  final SonosSpeaker speaker;
}

class _OrbitHomeState extends State<OrbitHome>
    with SingleTickerProviderStateMixin {
  final _active = ActiveRoom();
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 40),
  )..repeat();
  SpotifySession? _session;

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
    _clock.dispose();
    _session?.dispose();
    _active.dispose();
    super.dispose();
  }

  void _openSettings() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => SettingsPage(
        settings: widget.settings!,
        spotify: widget.spotify,
        controller: widget.controller,
      ),
    ),
  );

  /// The full music browser, for what the dock doesn't hold.
  void _browse() {
    showModalBottomSheet<void>(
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
  }

  Future<void> _dropOn(SonosGroup g, _Drop d) async {
    HapticFeedback.mediumImpact();
    _active.value = g.coordinatorUuid;
    await playAndReport(context, c, d.title, () => d.play(g));
  }

  Future<void> _merge(SonosGroup from, SonosGroup into) {
    HapticFeedback.mediumImpact();
    _active.value = into.coordinatorUuid;
    return c.setGroupMembers(into, {
      ...into.members.map((m) => m.uuid),
      ...from.members.map((m) => m.uuid),
    });
  }

  Future<void> _moveSpeaker(_Member m, SonosGroup into) {
    HapticFeedback.mediumImpact();
    return c.setGroupMembers(into, {
      ...into.members.map((x) => x.uuid),
      m.speaker.uuid,
    });
  }

  Future<void> _release(_Member m) {
    HapticFeedback.mediumImpact();
    return c.leaveGroup(m.speaker);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([c, _active]),
      builder: (context, _) {
        final active = _active.resolve(c);
        return Scaffold(
          body: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -0.5),
                radius: 1.2,
                colors: [
                  Color.alphaBlend(
                    theme.colorScheme.primary.withValues(alpha: 0.05),
                    theme.scaffoldBackgroundColor,
                  ),
                  theme.scaffoldBackgroundColor,
                ],
              ),
            ),
            child: SafeArea(
              child: Column(
                children: [
                  _Top(
                    controller: c,
                    onSettings: widget.settings == null ? null : _openSettings,
                  ),
                  Expanded(
                    child: c.groups.isEmpty
                        ? NoSpeakersView(controller: c)
                        : _Canvas(
                            controller: c,
                            clock: _clock,
                            active: active,
                            onSelect: (g) => _active.value = g.coordinatorUuid,
                            onDrop: _dropOn,
                            onMerge: _merge,
                            onMoveSpeaker: _moveSpeaker,
                            onRelease: _release,
                          ),
                  ),
                  if (c.groups.isNotEmpty)
                    _Dock(
                      controller: c,
                      session: _session,
                      active: () => _active.resolve(c)!,
                      onBrowse: _browse,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Top extends StatelessWidget {
  const _Top({required this.controller, this.onSettings});
  final SonosController controller;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Hold an orb to group · drop music on a room',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          GroupAllButton(controller: controller),
          if (onSettings != null)
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: onSettings,
            ),
        ],
      ),
    );
  }
}

/// The room orbs. Dropping a speaker on empty canvas takes it out of its
/// group.
class _Canvas extends StatelessWidget {
  const _Canvas({
    required this.controller,
    required this.clock,
    required this.active,
    required this.onSelect,
    required this.onDrop,
    required this.onMerge,
    required this.onMoveSpeaker,
    required this.onRelease,
  });
  final SonosController controller;
  final Animation<double> clock;
  final SonosGroup? active;
  final void Function(SonosGroup) onSelect;
  final Future<void> Function(SonosGroup, _Drop) onDrop;
  final Future<void> Function(SonosGroup from, SonosGroup into) onMerge;
  final Future<void> Function(_Member, SonosGroup into) onMoveSpeaker;
  final Future<void> Function(_Member) onRelease;

  @override
  Widget build(BuildContext context) {
    return DragTarget<_Member>(
      onWillAcceptWithDetails: (d) => d.data.group.members.length > 1,
      onAcceptWithDetails: (d) => onRelease(d.data),
      builder: (context, hovering, _) => LayoutBuilder(
        builder: (context, box) {
          final size = math.min(
            230.0,
            (box.maxWidth - 48) / (box.maxWidth > 700 ? 3 : 2),
          );
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight - 24),
              child: Center(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  runAlignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final g in controller.groups)
                      _Orb(
                        key: ValueKey(g.coordinatorUuid),
                        controller: controller,
                        group: g,
                        size: size,
                        clock: clock,
                        selected: g.coordinatorUuid == active?.coordinatorUuid,
                        onSelect: () => onSelect(g),
                        onDrop: (d) => onDrop(g, d),
                        onMerge: (from) => onMerge(from, g),
                        onMoveSpeaker: (m) => onMoveSpeaker(m, g),
                        onRelease: onRelease,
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

/// Every orb uses the same soft white; the covers bring the colour.
const _orbColor = Color(0xFFE6E6E6);

/// One room: spinning cover, volume ring, speakers orbiting around it.
class _Orb extends StatelessWidget {
  const _Orb({
    super.key,
    required this.controller,
    required this.group,
    required this.size,
    required this.clock,
    required this.selected,
    required this.onSelect,
    required this.onDrop,
    required this.onMerge,
    required this.onMoveSpeaker,
    required this.onRelease,
  });
  final SonosController controller;
  final SonosGroup group;
  final double size;
  final Animation<double> clock;
  final bool selected;
  final VoidCallback onSelect;
  final void Function(_Drop) onDrop;
  final void Function(SonosGroup) onMerge;
  final void Function(_Member) onMoveSpeaker;
  final void Function(_Member) onRelease;

  int get _volume {
    final s = controller.stateOf(group);
    return group.members.length == 1
        ? (s.volumes[group.coordinator.uuid] ?? s.groupVolume)
        : s.groupVolume;
  }

  void _setVolume(int v) {
    if (group.members.length == 1) {
      controller.setSpeakerVolume(group, group.coordinator, v);
    } else {
      controller.setGroupVolume(group, v);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = controller.stateOf(group);
    final playing = isPlaying(state);
    final color = _orbColor;
    final orb = size * 0.78;
    final label = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          group.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          state.track?.title.isNotEmpty == true
              ? state.track!.title
              : 'Nothing playing',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    Widget body = SizedBox(
      width: size,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                _VolumeRing(
                  size: orb,
                  color: color,
                  volume: _volume,
                  playing: playing,
                  selected: selected,
                  clock: clock,
                  onVolume: _setVolume,
                  onStart: group.members.length > 1
                      ? () => controller.beginGroupVolumeChange(group)
                      : null,
                ),
                _Cover(
                  size: orb * 0.72,
                  url: state.track?.artUrl,
                  icon: trackIcon(state.track, playing: playing),
                  color: color,
                  playing: playing,
                  clock: clock,
                  onTap: () {
                    onSelect();
                    controller.togglePlay(group);
                  },
                ),
                if (group.members.length > 1)
                  for (var i = 0; i < group.members.length; i++)
                    _Satellite(
                      controller: controller,
                      group: group,
                      speaker: group.members[i],
                      index: i,
                      radius: orb / 2 + 10,
                      clock: clock,
                      color: color,
                      onRemove: () =>
                          onRelease(_Member(group, group.members[i])),
                    ),
              ],
            ),
          ),
          label,
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              ShuffleButton(
                controller: controller,
                group: group,
                compact: true,
              ),
              IconButton(
                tooltip: 'Previous',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.skip_previous),
                onPressed: state.track?.canSkip == false
                    ? null
                    : () => controller.previous(group),
              ),
              IconButton(
                tooltip: 'Next',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.skip_next),
                onPressed: state.track?.canSkip == false
                    ? null
                    : () => controller.next(group),
              ),
              RepeatButton(controller: controller, group: group, compact: true),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              IconButton(
                tooltip: controller.groupMuted(group) ? 'Unmute' : 'Mute',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  controller.groupMuted(group)
                      ? Icons.volume_off
                      : Icons.volume_up,
                ),
                onPressed: () => controller.toggleMuteGroup(group),
              ),
              if (group.members.length > 1)
                IconButton(
                  tooltip: 'Same volume for all speakers',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.equalizer),
                  onPressed: () => controller.syncVolumes(group),
                ),
              IconButton(
                tooltip: 'Queue',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.queue_music),
                onPressed: () {
                  onSelect();
                  showQueueSheet(context, controller, group);
                },
              ),
            ],
          ),
          if (group.members.length > 1)
            TextButton.icon(
              onPressed: () =>
                  controller.setGroupMembers(group, {group.coordinatorUuid}),
              icon: const Icon(Icons.link_off, size: 16),
              label: const Text('Ungroup'),
            ),
        ],
      ),
    );

    body = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: onSelect,
      child: body,
    );

    return DragTarget<Object>(
      onWillAcceptWithDetails: (d) {
        final v = d.data;
        if (v is SonosGroup) return v.coordinatorUuid != group.coordinatorUuid;
        if (v is _Member) {
          return v.group.coordinatorUuid != group.coordinatorUuid;
        }
        return v is _Drop;
      },
      onAcceptWithDetails: (d) {
        final v = d.data;
        if (v is _Drop) onDrop(v);
        if (v is SonosGroup) onMerge(v);
        if (v is _Member) onMoveSpeaker(v);
      },
      builder: (context, hovering, _) => AnimatedScale(
        scale: hovering.isNotEmpty ? 1.08 : 1,
        duration: const Duration(milliseconds: 150),
        child: LongPressDraggable<SonosGroup>(
          data: group,
          hapticFeedbackOnStart: true,
          feedback: Material(
            color: Colors.transparent,
            child: Opacity(
              opacity: 0.9,
              child: _Cover(
                size: orb * 0.72,
                url: state.track?.artUrl,
                icon: trackIcon(state.track, playing: playing),
                color: color,
                playing: false,
                clock: clock,
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.3, child: body),
          child: body,
        ),
      ),
    );
  }
}

/// A round cover; tap to play or pause. Spins while playing.
class _Cover extends StatelessWidget {
  const _Cover({
    required this.size,
    required this.url,
    required this.icon,
    required this.color,
    required this.playing,
    required this.clock,
    this.onTap,
  });
  final double size;
  final String? url;
  final IconData icon;
  final Color color;
  final bool playing;
  final Animation<double> clock;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final disc = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withValues(alpha: 0.9), color.withValues(alpha: 0.35)],
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: playing ? 0.45 : 0.15),
            blurRadius: 24,
            spreadRadius: 2,
          ),
        ],
      ),
      child: ClipOval(
        child: url == null
            ? Icon(icon, size: size * 0.4, color: Colors.white)
            : Image.network(
                url!,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) =>
                    Icon(icon, size: size * 0.4, color: Colors.white),
              ),
      ),
    );
    final spinning = AnimatedBuilder(
      animation: clock,
      builder: (context, child) => Transform.rotate(
        // One turn every 10 seconds while playing.
        angle: playing ? clock.value * 4 * 2 * math.pi : 0,
        child: child,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          disc,
          // The record's spindle hole.
          Container(
            width: size * 0.12,
            height: size * 0.12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Theme.of(context).scaffoldBackgroundColor,
            ),
          ),
        ],
      ),
    );
    return GestureDetector(
      onTap: onTap,
      child: Semantics(
        button: true,
        label: playing ? 'Pause' : 'Play',
        child: spinning,
      ),
    );
  }
}

/// The ring around an orb: a 270° volume dial you drag along, which also
/// pulses while the room plays.
class _VolumeRing extends StatelessWidget {
  const _VolumeRing({
    required this.size,
    required this.color,
    required this.volume,
    required this.playing,
    required this.selected,
    required this.clock,
    required this.onVolume,
    this.onStart,
  });
  final double size;
  final Color color;
  final int volume;
  final bool playing;
  final bool selected;
  final Animation<double> clock;
  final void Function(int) onVolume;
  final VoidCallback? onStart;

  // The dial opens at the bottom: from 135° clockwise over 270°.
  static const _start = 0.75 * math.pi;
  static const _sweep = 1.5 * math.pi;

  void _drag(Offset local) {
    final d = local - Offset(size / 2, size / 2);
    var a = math.atan2(d.dy, d.dx) - _start;
    if (a < 0) a += 2 * math.pi;
    // The gap at the bottom snaps to the nearest end.
    final t = a <= _sweep
        ? a / _sweep
        : (a - _sweep < (2 * math.pi - _sweep) / 2 ? 1.0 : 0.0);
    onVolume((t * 100).round());
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      slider: true,
      label: 'Volume',
      value: '$volume',
      child: GestureDetector(
        onPanStart: (d) {
          onStart?.call();
          _drag(d.localPosition);
        },
        onPanUpdate: (d) => _drag(d.localPosition),
        onTapDown: (d) {
          // Tapping the ring itself sets the volume; taps inside do nothing.
          final r = (d.localPosition - Offset(size / 2, size / 2)).distance;
          if (r > size * 0.38) {
            onStart?.call();
            _drag(d.localPosition);
          }
        },
        child: AnimatedBuilder(
          animation: clock,
          builder: (context, _) => CustomPaint(
            size: Size.square(size),
            painter: _RingPainter(
              color: color,
              fraction: volume.clamp(0, 100) / 100,
              pulse: playing
                  ? (math.sin(clock.value * 40 * math.pi) + 1) / 2
                  : 0,
              selected: selected,
              track: Theme.of(context).colorScheme.onSurface
                  .withValues(alpha: 0.12),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.color,
    required this.fraction,
    required this.pulse,
    required this.selected,
    required this.track,
  });
  final Color color;
  final double fraction;
  final double pulse;
  final bool selected;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.width / 2 - 8;
    final rect = Rect.fromCircle(center: center, radius: r);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = selected ? 9 : 7;
    if (pulse > 0) {
      canvas.drawCircle(
        center,
        r * (0.78 + 0.05 * pulse),
        Paint()
          ..color = color.withValues(alpha: 0.08 + 0.1 * pulse)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
      );
    }
    canvas.drawArc(
      rect,
      _VolumeRing._start,
      _VolumeRing._sweep,
      false,
      stroke..color = track,
    );
    if (fraction > 0) {
      canvas.drawArc(
        rect,
        _VolumeRing._start,
        _VolumeRing._sweep * fraction,
        false,
        stroke..color = color,
      );
    }
    // The knob.
    final a = _VolumeRing._start + _VolumeRing._sweep * fraction;
    final knob = center + Offset(math.cos(a), math.sin(a)) * r;
    canvas.drawCircle(knob, selected ? 9 : 7, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_RingPainter o) =>
      o.fraction != fraction ||
      o.pulse != pulse ||
      o.selected != selected ||
      o.color != color;
}

/// A speaker of a group, slowly circling the orb. Hold and drag it out to
/// split it from the group, or onto another orb to move it there.
class _Satellite extends StatelessWidget {
  const _Satellite({
    required this.controller,
    required this.group,
    required this.speaker,
    required this.index,
    required this.radius,
    required this.clock,
    required this.color,
    required this.onRemove,
  });
  final VoidCallback onRemove;
  final SonosController controller;
  final SonosGroup group;
  final SonosSpeaker speaker;
  final int index;
  final double radius;
  final Animation<double> clock;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final n = group.members.length;
    final dot = Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        border: Border.all(color: color, width: 2),
      ),
      child: Text(
        speaker.name.characters.first.toUpperCase(),
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
      ),
    );
    return AnimatedBuilder(
      animation: clock,
      builder: (context, child) {
        // Pointing out to the top left, turning once every 40 seconds.
        final a = -math.pi / 2 + 2 * math.pi * (index / n + clock.value);
        return Transform.translate(
          offset: Offset(math.cos(a), math.sin(a)) * radius,
          child: child,
        );
      },
      child: LongPressDraggable<_Member>(
        data: _Member(group, speaker),
        hapticFeedbackOnStart: true,
        feedback: Material(color: Colors.transparent, child: dot),
        childWhenDragging: Opacity(opacity: 0.3, child: dot),
        child: PopupMenuButton<void>(
          padding: EdgeInsets.zero,
          tooltip: speaker.name,
          itemBuilder: (_) => [
            PopupMenuItem<void>(
              onTap: onRemove,
              child: Text('Take ${speaker.name} out of the group'),
            ),
          ],
          child: dot,
        ),
      ),
    );
  }
}

/// A row of covers to drag onto rooms. Tapping one plays it on the selected
/// room.
class _Dock extends StatelessWidget {
  const _Dock({
    required this.controller,
    required this.session,
    required this.active,
    required this.onBrowse,
  });
  final SonosController controller;
  final SpotifySession? session;
  final SonosGroup Function() active;
  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lib = session?.library;
    return ListenableBuilder(
      listenable: Listenable.merge([controller, ?lib, ?session?.auth]),
      builder: (context, _) {
        final drops = <_Drop>[
          for (final p in lib?.playlists ?? const <SpotifyItem>[]) _spotify(p),
          for (final a in lib?.albums ?? const <SpotifyItem>[]) _spotify(a),
          for (final f in controller.favorites)
            _Drop(
              title: f.title,
              imageUrl: f.artUrl,
              icon: favoriteIcon(f),
              play: (g) => controller.playFavorite(g, f),
            ),
        ];
        return Container(
          height: 116,
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainer,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            children: [
              _DockButton(onTap: onBrowse),
              for (final d in drops)
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: _DockCover(
                    drop: d,
                    onTap: () => playAndReport(
                      context,
                      controller,
                      d.title,
                      () => d.play(active()),
                    ),
                  ),
                ),
              if (drops.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Center(
                    child: Text(
                      'Your playlists and albums show up here',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  _Drop _spotify(SpotifyItem i) => _Drop(
    title: i.name,
    imageUrl: i.imageUrl,
    icon: spotifyIcon(i.ref.type),
    play: (g) => controller.playSpotify(g, i.ref),
  );
}

class _DockButton extends StatelessWidget {
  const _DockButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'Browse and search music',
      child: InkWell(
        borderRadius: BorderRadius.circular(40),
        onTap: onTap,
        child: Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: scheme.outline),
          ),
          child: const Icon(Icons.search),
        ),
      ),
    );
  }
}

class _DockCover extends StatelessWidget {
  const _DockCover({required this.drop, required this.onTap});
  final _Drop drop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cover = CoverArt(
      url: drop.imageUrl,
      icon: drop.icon,
      size: 64,
      radius: 32,
    );
    return Center(
      child: Tooltip(
        message: drop.title,
        child: LongPressDraggable<_Drop>(
          data: drop,
          hapticFeedbackOnStart: true,
          feedback: Material(
            color: Colors.transparent,
            child: Container(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(blurRadius: 20, color: Colors.black54)],
              ),
              child: CoverArt(
                url: drop.imageUrl,
                icon: drop.icon,
                size: 88,
                radius: 44,
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.3, child: cover),
          child: GestureDetector(onTap: onTap, child: cover),
        ),
      ),
    );
  }
}
