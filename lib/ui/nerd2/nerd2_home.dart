import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;

import 'package:material_ui/material_ui.dart';

import '../../settings/app_settings.dart';
import '../../sonos/diagnostics.dart';
import '../../sonos/models.dart';
import '../../sonos/sonos_controller.dart';
import '../../sonos/speaker_info.dart';
import '../../spotify/spotify_api.dart';
import '../../spotify/spotify_auth.dart';
import '../group_sheet.dart';
import '../home_page.dart';
import '../music_sources.dart';
import '../nerd/telemetry.dart';
import '../player_common.dart';
import '../settings_page.dart';
import '../sound_sheet.dart';

const _tabular = [FontFeature.tabularFigures()];

/// Colours for good, so-so and bad readings.
const _good = Color(0xFF3DD68C);
const _warn = Color(0xFFF5B83D);
const _bad = Color(0xFFF2667A);

/// Nerd v2: the details of the Nerd theme as a modern dashboard. A strip at
/// the top shows the internet and Spotify; every room is a card with what is
/// playing, its controls, and a grid of network and device details with
/// small graphs.
class Nerd2Home extends StatefulWidget {
  const Nerd2Home({
    super.key,
    required this.controller,
    this.spotify,
    this.settings,
    this.spotifyApi,
    this.probe = const NetworkProbe(),
    this.pollEvery = const Duration(seconds: 3),
  });
  final SonosController controller;
  final SpotifyAuth? spotify;
  final AppSettings? settings;
  final SpotifyApi? spotifyApi;

  /// Where the network readings come from (replaceable for tests).
  final NetworkProbe probe;
  final Duration pollEvery;

  @override
  State<Nerd2Home> createState() => _Nerd2HomeState();
}

class _Nerd2HomeState extends State<Nerd2Home> {
  final _active = ActiveRoom();
  late final _t = Telemetry(
    controller: widget.controller,
    probe: widget.probe,
    pollEvery: widget.pollEvery,
    withSound: true,
  );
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
    _t.start();
  }

  @override
  void dispose() {
    _t.dispose();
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

  void _music(SonosGroup g) {
    _active.value = g.coordinatorUuid;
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
          header: 'Play in ${g.label}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([c, _active, _t]),
      builder: (context, _) {
        return Scaffold(
          body: SafeArea(
            child: c.groups.isEmpty
                ? Column(
                    children: [
                      _TopBar(
                        controller: c,
                        onSettings: widget.settings == null
                            ? null
                            : _openSettings,
                      ),
                      Expanded(child: NoSpeakersView(controller: c)),
                    ],
                  )
                : LayoutBuilder(
                    builder: (context, box) {
                      final pad = box.maxWidth >= 700 ? 24.0 : 12.0;
                      final columns = math.max(
                        1,
                        ((box.maxWidth - 2 * pad + 16) / (440 + 16)).floor(),
                      );
                      return CustomScrollView(
                        slivers: [
                          SliverToBoxAdapter(
                            child: _TopBar(
                              controller: c,
                              onSettings: widget.settings == null
                                  ? null
                                  : _openSettings,
                            ),
                          ),
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(pad, 4, pad, 16),
                            sliver: SliverToBoxAdapter(
                              child: _Health(telemetry: _t, controller: c),
                            ),
                          ),
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(pad, 0, pad, 24),
                            sliver: SliverToBoxAdapter(
                              child: _Columns(
                                columns: columns,
                                children: [
                                  for (final g in c.groups)
                                    _RoomCard(
                                      controller: c,
                                      group: g,
                                      reading: _t.of(g),
                                      onMusic: () => _music(g),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        );
      },
    );
  }
}

/// Lays [children] out in [columns] columns, filled row by row, each card as
/// tall as it needs to be.
class _Columns extends StatelessWidget {
  const _Columns({required this.columns, required this.children});
  final int columns;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (columns == 1) {
      return Column(
        children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) const SizedBox(height: 16),
            c,
          ],
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var col = 0; col < columns; col++) ...[
          if (col > 0) const SizedBox(width: 16),
          Expanded(
            child: Column(
              children: [
                for (var i = col; i < children.length; i += columns) ...[
                  if (i >= columns) const SizedBox(height: 16),
                  children[i],
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller, this.onSettings});
  final SonosController controller;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = controller;
    final speakers = c.groups.fold<int>(0, (n, g) => n + g.members.length);
    final playing = c.groups.where((g) => isPlaying(c.stateOf(g))).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
      child: Row(
        children: [
          if (MediaQuery.sizeOf(context).width >= 480) ...[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.insights,
                size: 20,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sonso',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  c.groups.isEmpty
                      ? 'No speakers yet'
                      : '${c.groups.length} room${c.groups.length == 1 ? '' : 's'}'
                            ' · $speakers speaker${speakers == 1 ? '' : 's'}'
                            ' · $playing playing',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (c.busy || c.discovering)
            const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          if (c.canGroupAll)
            IconButton(
              tooltip: c.allGrouped ? 'Ungroup all' : 'Group all rooms',
              icon: Icon(c.allGrouped ? Icons.call_split : Icons.merge_type),
              onPressed: c.busy ? null : c.toggleGroupAll,
            ),
          IconButton(
            tooltip: 'Search for speakers',
            icon: const Icon(Icons.refresh),
            onPressed: c.discovering ? null : c.discover,
          ),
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

/// Internet, Spotify and the speakers' own network at a glance.
class _Health extends StatelessWidget {
  const _Health({required this.telemetry, required this.controller});
  final Telemetry telemetry;
  final SonosController controller;

  @override
  Widget build(BuildContext context) {
    final t = telemetry;
    final status = t.spotifyStatus;
    final lan = [for (final g in controller.groups) t.of(g)?.latencyMs]
        .whereType<int>()
        .toList();
    final answering = lan.length;
    final avg = lan.isEmpty ? null : lan.reduce((a, b) => a + b) / lan.length;
    final tiles = [
      _HealthTile(
        label: 'Internet',
        value: t.netUp ? _ms(t.netHistory.lastOrNull) : 'Offline',
        color: !t.netUp ? _bad : _msColor(t.netHistory.lastOrNull, 60, 150),
        history: t.netHistory,
        detail: 'Response from 1.1.1.1',
      ),
      _HealthTile(
        label: 'Spotify API',
        value: t.spotifyUp ? _ms(t.spotifyHistory.lastOrNull) : 'Unreachable',
        color: !t.spotifyUp
            ? _bad
            : _msColor(t.spotifyHistory.lastOrNull, 150, 400),
        history: t.spotifyHistory,
        detail: 'Response from api.spotify.com',
      ),
      _HealthTile(
        label: 'Spotify status',
        value: status == null
            ? '--'
            : status.ok
            ? 'Operational'
            : _capital(status.indicator),
        color: status == null
            ? null
            : status.ok
            ? _good
            : status.indicator == 'minor'
            ? _warn
            : _bad,
        detail: status == null
            ? 'Not checked yet'
            : status.incidents.isEmpty
            ? status.description
            : status.incidents.join(' · '),
      ),
      _HealthTile(
        label: 'Speakers',
        value: avg == null ? '--' : _ms(avg.round()),
        color: avg == null ? null : _msColor(avg.round(), 30, 100),
        detail: '$answering of ${controller.groups.length} rooms answering',
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final perRow = box.maxWidth >= 760 ? 4 : 2;
        final gap = perRow == 4 ? 12.0 : 8.0;
        final w = (box.maxWidth - (perRow - 1) * gap) / perRow;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final tile in tiles)
              SizedBox(
                width: w,
                child: _Compact(compact: perRow == 2, child: tile),
              ),
          ],
        );
      },
    );
  }
}

/// Tells the health tiles to be smaller, on phones.
class _Compact extends InheritedWidget {
  const _Compact({required this.compact, required super.child});
  final bool compact;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Compact>()?.compact ?? false;

  @override
  bool updateShouldNotify(_Compact old) => old.compact != compact;
}

class _HealthTile extends StatelessWidget {
  const _HealthTile({
    required this.label,
    required this.value,
    required this.detail,
    this.color,
    this.history,
  });
  final String label;
  final String value;
  final String detail;
  final Color? color;
  final List<num>? history;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final compact = _Compact.of(context);
    return Container(
      height: compact ? 84 : 104,
      padding: compact
          ? const EdgeInsets.fromLTRB(12, 10, 12, 8)
          : const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Dot(color: color ?? scheme.outline),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      (compact
                              ? theme.textTheme.titleMedium
                              : theme.textTheme.titleLarge)
                          ?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: _tabular,
                          ),
                ),
              ),
              if (history != null && history!.length > 1) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: compact ? 18 : 24,
                    child: Sparkline(values: history!, color: scheme.primary),
                  ),
                ),
              ],
            ],
          ),
          const Spacer(),
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _RoomCard extends StatelessWidget {
  const _RoomCard({
    required this.controller,
    required this.group,
    required this.reading,
    required this.onMusic,
  });
  final SonosController controller;
  final SonosGroup group;
  final RoomReading? reading;
  final VoidCallback onMusic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = controller;
    final g = group;
    final s = c.stateOf(g);
    final t = s.track;
    final playing = isPlaying(s);
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: playing
              ? scheme.primary.withValues(alpha: 0.45)
              : scheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      padding: MediaQuery.sizeOf(context).width < 360
          ? const EdgeInsets.fromLTRB(12, 12, 12, 10)
          : const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Art(track: t, playing: playing),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            g.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _StateChip(state: s.playState),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      trackTitle(t),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                    Text(
                      [
                        if (t?.artist.isNotEmpty == true) t!.artist,
                        if (t?.album.isNotEmpty == true) t!.album,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _Progress(track: t),
          const SizedBox(height: 4),
          _Transport(controller: c, group: g, onMusic: onMusic),
          _Volume(controller: c, group: g),
          const SizedBox(height: 8),
          _Details(controller: c, group: g, reading: reading),
        ],
      ),
    );
  }
}

class _Art extends StatelessWidget {
  const _Art({required this.track, required this.playing});
  final TrackInfo? track;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Icon(
        trackIcon(track, playing: playing),
        color: scheme.onSurfaceVariant,
      ),
    );
    final url = track?.artUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox.square(
        dimension: 60,
        child: url == null
            ? placeholder
            : Image.network(
                url,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

class _StateChip extends StatelessWidget {
  const _StateChip({required this.state});
  final PlayState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, color) = switch (state) {
      PlayState.playing || PlayState.transitioning => ('Playing', _good),
      PlayState.paused => ('Paused', _warn),
      _ => ('Idle', theme.colorScheme.outline),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Dot(color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: _ink(context, color),
            ),
          ),
        ],
      ),
    );
  }
}

/// How far into the track, and where it comes from.
class _Progress extends StatelessWidget {
  const _Progress({required this.track});
  final TrackInfo? track;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final t = track;
    final pos = t?.position;
    final dur = t?.duration;
    final fraction = pos != null && dur != null && dur.inMilliseconds > 0
        ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
        : null;
    if (fraction == null) return const SizedBox(height: 4);
    final small = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: _tabular,
    );
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 3,
            backgroundColor: scheme.surfaceContainerHighest,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text('${_time(pos!)} / ${_time(dur!)}', style: small),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _source(t),
                style: small,
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Transport extends StatelessWidget {
  const _Transport({
    required this.controller,
    required this.group,
    required this.onMusic,
  });
  final SonosController controller;
  final SonosGroup group;
  final VoidCallback onMusic;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final g = group;
    final s = c.stateOf(g);
    final playing = isPlaying(s);
    final canSkip = s.track?.canSkip != false;
    const dense = VisualDensity.compact;
    void queue() => showQueueSheet(context, c, g);
    return LayoutBuilder(
      builder: (context, box) {
        // Narrow cards keep Music and Queue in the menu.
        final narrow = box.maxWidth < 340;
        return Row(
          children: [
            ShuffleButton(controller: c, group: g, compact: true),
            IconButton(
              tooltip: 'Previous',
              visualDensity: dense,
              icon: const Icon(Icons.skip_previous_rounded),
              onPressed: canSkip ? () => c.previous(g) : null,
            ),
            IconButton.filled(
              tooltip: playing ? 'Pause' : 'Play',
              icon: Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              ),
              onPressed: () => c.togglePlay(g),
            ),
            IconButton(
              tooltip: 'Next',
              visualDensity: dense,
              icon: const Icon(Icons.skip_next_rounded),
              onPressed: canSkip ? () => c.next(g) : null,
            ),
            RepeatButton(controller: c, group: g, compact: true),
            const Spacer(),
            if (!narrow) ...[
              IconButton(
                tooltip: 'Music',
                visualDensity: dense,
                icon: const Icon(Icons.library_music_outlined, size: 21),
                onPressed: onMusic,
              ),
              IconButton(
                tooltip: 'Queue',
                visualDensity: dense,
                icon: const Icon(Icons.queue_music, size: 21),
                onPressed: queue,
              ),
            ],
            PopupMenuButton<String>(
              tooltip: 'More',
              icon: const Icon(Icons.more_vert, size: 21),
              style: const ButtonStyle(visualDensity: dense),
              onSelected: (v) => switch (v) {
                'music' => onMusic(),
                'queue' => queue(),
                'sound' => showSoundSheet(context, c, g),
                'group' => showGroupSheet(context, c, g),
                _ => null,
              },
              itemBuilder: (_) => [
                if (narrow) ...[
                  const PopupMenuItem(
                    value: 'music',
                    child: ListTile(
                      leading: Icon(Icons.library_music_outlined),
                      title: Text('Music'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'queue',
                    child: ListTile(
                      leading: Icon(Icons.queue_music),
                      title: Text('Queue'),
                    ),
                  ),
                ],
                const PopupMenuItem(
                  value: 'sound',
                  child: ListTile(
                    leading: Icon(Icons.tune),
                    title: Text('Sound & settings'),
                  ),
                ),
                PopupMenuItem(
                  value: 'group',
                  enabled: !c.busy,
                  child: const ListTile(
                    leading: Icon(Icons.speaker_group_outlined),
                    title: Text('Group speakers'),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Volume extends StatelessWidget {
  const _Volume({required this.controller, required this.group});
  final SonosController controller;
  final SonosGroup group;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = controller;
    final g = group;
    final s = c.stateOf(g);
    final single = g.members.length == 1;
    final solo = g.coordinator;
    final value = single
        ? (s.volumes[solo.uuid] ?? s.groupVolume)
        : s.groupVolume;
    final muted = c.groupMuted(g);
    return Row(
      children: [
        IconButton(
          tooltip: muted ? 'Unmute' : 'Mute',
          visualDensity: VisualDensity.compact,
          icon: Icon(
            muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
            size: 20,
          ),
          color: muted ? _bad : null,
          onPressed: () => c.toggleMuteGroup(g),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
            ),
            child: Slider(
              value: value.clamp(0, 100).toDouble(),
              max: 100,
              onChangeStart: single ? null : (_) => c.beginGroupVolumeChange(g),
              onChanged: (v) => single
                  ? c.setSpeakerVolume(g, solo, v.round())
                  : c.setGroupVolume(g, v.round()),
            ),
          ),
        ),
        SizedBox(
          width: 28,
          child: Text(
            '$value',
            textAlign: TextAlign.end,
            style: theme.textTheme.labelLarge?.copyWith(fontFeatures: _tabular),
          ),
        ),
        if (!single)
          IconButton(
            tooltip: 'Same volume for all speakers',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.equalizer_rounded, size: 20),
            onPressed: () => c.syncVolumes(g),
          ),
      ],
    );
  }
}

/// The network and device details of a room as a grid of small tiles.
class _Details extends StatelessWidget {
  const _Details({
    required this.controller,
    required this.group,
    required this.reading,
  });
  final SonosController controller;
  final SonosGroup group;
  final RoomReading? reading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = reading;
    final info = r?.info;
    final s = controller.stateOf(group);
    final t = s.track;
    final wired = info?.connection?.toLowerCase().contains('ethernet') == true;
    final peer = info?.bestPeerSignal;
    final eq = controller.eq[group.coordinatorUuid];
    final streaming = isPlaying(s) && t?.kind == TrackKind.music;
    final online = r?.last != null;
    final single = group.members.length == 1;

    final tiles = <Widget>[
      _Metric(
        label: 'Link',
        value: r == null
            ? '--'
            : !online
            ? 'No answer'
            : wired
            ? 'Ethernet'
            : info?.connection == null
            ? 'Wi-Fi'
            : _connection(info!.connection!),
        valueColor: r != null && !online ? _bad : null,
        detail: [
          if (info?.activeInterface != null) info!.activeInterface!,
          group.coordinator.ip,
        ].join(' · '),
      ),
      _Metric(
        label: 'Response',
        value: _ms(r?.latencyMs),
        valueColor: r?.latencyMs == null
            ? null
            : _msColor(r!.latencyMs, 30, 100),
        history: r?.latencyHistory,
        color: scheme.tertiary,
      ),
      _Metric(
        label: 'Signal',
        value: wired
            ? 'Wired'
            : peer == null
            ? (info?.radioStatsUnavailable == true ? 'Not reported' : '--')
            : '${signalLabel(peer)} · $peer',
        valueColor: peer == null || wired
            ? null
            : peer >= 25
            ? _good
            : peer >= 10
            ? _warn
            : _bad,
        meter: wired || peer == null ? null : (peer / 60).clamp(0.0, 1.0),
        detail: [
          if (info?.wifiChannel != null) 'ch ${info!.wifiChannel}',
          if (info?.frequencyMhz != null)
            '${(info!.frequencyMhz! / 1000).toStringAsFixed(1)} GHz',
          if (info?.noiseFloorDbm != null) '${info!.noiseFloorDbm} dBm noise',
        ].join(' · '),
      ),
      _Metric(
        label: 'Download',
        value: formatKbps(r?.rate?.rxKbps),
        history: r?.rxHistory,
        color: scheme.primary,
        detail: streaming ? 'About the stream bitrate' : null,
      ),
      _Metric(
        label: 'Upload',
        value: formatKbps(r?.rate?.txKbps),
        history: r?.txHistory,
        color: scheme.secondary,
      ),
      _Metric(
        label: 'Device',
        value: info?.model ?? info?.modelNumber ?? '--',
        detail: r?.zp == null
            ? null
            : 'fw ${r!.zp!.software} · hw ${r.zp!.hardware}',
      ),
      _Metric(
        label: 'Sound',
        value: eq == null
            ? '--'
            : 'Bass ${_signed(eq.bass)} · Treble ${_signed(eq.treble)}',
        detail: eq == null ? null : 'Loudness ${eq.loudness ? 'on' : 'off'}',
      ),
      _Metric(
        label: single ? 'Speaker' : 'Speakers',
        value: single
            ? group.coordinator.name
            : '${group.members.length} in this group',
        detail: single ? null : group.members.map((m) => m.name).join(', '),
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final perRow = box.maxWidth >= 520 ? 3 : 2;
        final w = (box.maxWidth - (perRow - 1) * 8) / perRow;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final m in tiles) SizedBox(width: w, child: m)],
        );
      },
    );
  }
}

/// One detail: a label, a value, and below it a graph, a meter or a line of
/// small print.
class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    this.valueColor,
    this.detail,
    this.history,
    this.color,
    this.meter,
  });
  final String label;
  final String value;
  final Color? valueColor;
  final String? detail;
  final List<num>? history;
  final Color? color;
  final double? meter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final graph = history != null && history!.length > 1;
    return Container(
      height: 74,
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: muted,
              letterSpacing: 0.8,
              fontSize: 10,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: _ink(context, valueColor),
              fontFeatures: _tabular,
            ),
          ),
          const Spacer(),
          if (graph)
            SizedBox(
              height: 16,
              child: Sparkline(
                values: history!,
                color: color ?? scheme.primary,
              ),
            )
          else if (meter != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: meter,
                  minHeight: 4,
                  color: valueColor ?? scheme.primary,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
            )
          else if (detail != null && detail!.isNotEmpty)
            Text(
              detail!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: muted,
                fontSize: 11,
              ),
            ),
        ],
      ),
    );
  }
}

/// A small line graph of [values], filled underneath, scaled to the biggest
/// one.
class Sparkline extends StatelessWidget {
  const Sparkline({super.key, required this.values, required this.color});
  final List<num> values;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: _SparkPainter([for (final v in values) v.toDouble()], color),
  );
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color);
  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    // Scaled between the lowest and highest value, with room around them,
    // so a steady reading is a line through the middle.
    final hi = values.reduce(math.max);
    final lo = values.reduce(math.min);
    final mid = (hi + lo) / 2;
    final half = math.max((hi - lo) / 2, math.max(hi.abs() * 0.1, 1)) * 1.15;
    final step = size.width / (values.length - 1);
    final line = Path();
    for (var i = 0; i < values.length; i++) {
      final f = (values[i] - (mid - half)) / (2 * half);
      final p = Offset(i * step, 1 + (1 - f) * (size.height - 2));
      i == 0 ? line.moveTo(p.dx, p.dy) : line.lineTo(p.dx, p.dy);
    }
    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.color != color || !listEquals(old.values, values);
}

/// [c] as text colour: darker on a light background, so it stays readable.
Color? _ink(BuildContext context, Color? c) =>
    c == null || Theme.of(context).brightness == Brightness.dark
    ? c
    : Color.lerp(c, Colors.black, 0.35);

String _ms(int? v) => v == null ? '--' : '$v ms';

Color _msColor(int? v, int ok, int slow) => v == null
    ? _bad
    : v <= ok
    ? _good
    : v <= slow
    ? _warn
    : _bad;

String _capital(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

String _signed(int v) => v > 0 ? '+$v' : '$v';

String _connection(String c) => c == 'WiFi' ? 'Wi-Fi' : c;

String _time(Duration d) {
  final m = d.inMinutes;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

String _source(TrackInfo? t) => switch (t?.kind) {
  TrackKind.tv => 'TV',
  TrackKind.lineIn => 'Line-in',
  _ =>
    t == null
        ? 'Nothing playing'
        : t.queueNumber != null
        ? 'Queue · track ${t.queueNumber}'
        : 'Stream',
};
