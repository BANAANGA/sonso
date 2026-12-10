import 'package:material_ui/material_ui.dart';

import '../../settings/app_settings.dart';
import '../../sonos/models.dart';
import '../../sonos/sonos_controller.dart';
import '../../spotify/spotify_api.dart';
import '../../spotify/spotify_auth.dart';
import '../group_sheet.dart';
import '../home_page.dart';
import '../music_sources.dart';
import '../music_widgets.dart';
import '../player_common.dart';
import '../settings_page.dart';
import '../sound_sheet.dart';
import '../speakers_info_page.dart';

/// The Classic interface, after the older controller: Rooms, Now Playing with
/// the queue, and music sources. Three panes side by side on wide screens;
/// on phones Rooms and Music slide in from the sides.
class ClassicHome extends StatefulWidget {
  const ClassicHome({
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
  State<ClassicHome> createState() => _ClassicHomeState();
}

class _ClassicHomeState extends State<ClassicHome> {
  final _active = ActiveRoom();
  final _scaffold = GlobalKey<ScaffoldState>();
  SpotifySession? _session;
  bool _showQueue = false;

  SonosController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    if (widget.spotify != null) {
      _session = SpotifySession(widget.spotify!, api: widget.spotifyApi);
    }
  }

  @override
  void dispose() {
    _session?.dispose();
    _active.dispose();
    super.dispose();
  }

  SonosGroup _group() => _active.resolve(c)!;

  void _openSettings() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => SettingsPage(
        settings: widget.settings!,
        spotify: widget.spotify,
        controller: widget.controller,
      ),
    ),
  );

  void _openInfo() => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => SpeakersInfoPage(controller: c)));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([c, _active]),
      builder: (context, _) {
        final g = _active.resolve(c);
        if (g == null) {
          return Scaffold(
            appBar: AppBar(
              title: const Text('Sonso'),
              actions: [
                if (widget.settings != null)
                  IconButton(
                    tooltip: 'Settings',
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: _openSettings,
                  ),
              ],
            ),
            body: c.discovering
                ? const Center(child: CircularProgressIndicator())
                : SafeArea(child: NoSpeakersView(controller: c)),
          );
        }
        return LayoutBuilder(
          builder: (context, box) =>
              box.maxWidth >= 900 ? _wide(context, g) : _narrow(context, g),
        );
      },
    );
  }

  Widget _rooms({required bool inDrawer}) => _RoomsPane(
    controller: c,
    active: _active,
    onPicked: inDrawer ? () => _scaffold.currentState?.closeDrawer() : null,
    onInfo: _openInfo,
  );

  Widget _music() => MusicSources(
    controller: c,
    group: _group,
    session: _session,
    header: 'Select a music source',
    uppercase: true,
  );

  Widget _wide(BuildContext context, SonosGroup g) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _TransportBar(
              controller: c,
              group: g,
              wide: true,
              onSettings: widget.settings == null ? null : _openSettings,
            ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 280, child: _rooms(inDrawer: false)),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _PaneHeader('Now playing'),
                        _NowPlayingInfo(controller: c, group: g, artSize: 150),
                        const _PaneHeader('Queue'),
                        Expanded(
                          child: QueueList(controller: c, group: g),
                        ),
                      ],
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  SizedBox(width: 340, child: _music()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _narrow(BuildContext context, SonosGroup g) {
    final theme = Theme.of(context);
    return Scaffold(
      key: _scaffold,
      drawer: Drawer(child: SafeArea(child: _rooms(inDrawer: true))),
      endDrawer: Drawer(width: 340, child: SafeArea(child: _music())),
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Rooms',
          icon: const Icon(Icons.speaker_group_outlined),
          onPressed: () => _scaffold.currentState?.openDrawer(),
        ),
        centerTitle: true,
        title: Column(
          children: [
            Text(
              'NOW PLAYING',
              style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 1.5),
            ),
            Text(
              g.label,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        actions: [
          if (widget.settings != null)
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: _openSettings,
            ),
          IconButton(
            tooltip: 'Music',
            icon: const Icon(Icons.library_music_outlined),
            onPressed: () => _scaffold.currentState?.openEndDrawer(),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('Now Playing')),
                ButtonSegment(value: true, label: Text('Queue')),
              ],
              selected: {_showQueue},
              onSelectionChanged: (s) => setState(() => _showQueue = s.first),
            ),
          ),
          Expanded(
            child: _showQueue
                ? QueueList(controller: c, group: g)
                : SingleChildScrollView(
                    child: _NowPlayingInfo(
                      controller: c,
                      group: g,
                      artSize: null,
                    ),
                  ),
          ),
        ],
      ),
      bottomNavigationBar: _TransportBar(controller: c, group: g, wide: false),
    );
  }
}

/// Grey header strip with an uppercase title, as in the old controller.
class _PaneHeader extends StatelessWidget {
  const _PaneHeader(this.title, {this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      color: theme.colorScheme.surfaceContainerHigh,
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title.toUpperCase(),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _RoomsPane extends StatelessWidget {
  const _RoomsPane({
    required this.controller,
    required this.active,
    required this.onPicked,
    required this.onInfo,
  });
  final SonosController controller;
  final ActiveRoom active;
  final VoidCallback? onPicked;
  final VoidCallback onInfo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = controller;
    final current = active.resolve(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PaneHeader(
          'Rooms',
          trailing: TextButton(
            onPressed: current == null || c.busy
                ? null
                : () => showGroupSheet(context, c, current),
            child: const Text('GROUP'),
          ),
        ),
        Expanded(
          child: ListView(
            children: [
              for (final g in c.groups)
                _RoomRow(
                  controller: c,
                  group: g,
                  selected: g.coordinatorUuid == current?.coordinatorUuid,
                  onTap: () {
                    active.value = g.coordinatorUuid;
                    onPicked?.call();
                  },
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Row(
          children: [
            TextButton.icon(
              onPressed: c.discovering ? null : c.discover,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Find'),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Speaker info',
              icon: const Icon(Icons.info_outline),
              onPressed: onInfo,
            ),
            if (c.groups.any((g) => g.members.length > 1))
              IconButton(
                tooltip: 'Ungroup all',
                icon: const Icon(Icons.call_split),
                color: theme.colorScheme.onSurfaceVariant,
                onPressed: c.busy ? null : c.ungroupAll,
              ),
          ],
        ),
      ],
    );
  }
}

class _RoomRow extends StatelessWidget {
  const _RoomRow({
    required this.controller,
    required this.group,
    required this.selected,
    required this.onTap,
  });
  final SonosController controller;
  final SonosGroup group;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = controller.stateOf(group);
    final playing = isPlaying(s);
    final t = s.track;
    final accent = theme.colorScheme.primary;
    return Material(
      color: selected ? accent.withAlpha(45) : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: selected ? accent : Colors.transparent,
                width: 4,
              ),
              bottom: BorderSide(color: theme.dividerColor.withAlpha(60)),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, m) in group.members.indexed)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        m.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: i == 0 ? FontWeight.bold : null,
                        ),
                      ),
                    ),
                    if (i == 0 && playing)
                      Icon(Icons.volume_up, size: 18, color: accent),
                  ],
                ),
              const SizedBox(height: 2),
              Row(
                children: [
                  CoverArt(
                    url: t?.artUrl,
                    icon: trackIcon(t),
                    size: 28,
                    radius: 2,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      t == null || t.title.isEmpty
                          ? 'No music'
                          : [
                              t.title,
                              if (t.artist.isNotEmpty) t.artist,
                            ].join(' – '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Art with labelled Track / Artist / Album lines.
class _NowPlayingInfo extends StatelessWidget {
  const _NowPlayingInfo({
    required this.controller,
    required this.group,
    required this.artSize,
  });
  final SonosController controller;
  final SonosGroup group;

  /// Fixed art size beside the text; null puts large art above it.
  final double? artSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = controller.stateOf(group);
    final t = s.track;
    final label = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget line(String name, String? value, {bool big = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: label),
          Text(
            value == null || value.isEmpty ? '—' : value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: big
                ? theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  )
                : theme.textTheme.bodyLarge,
          ),
        ],
      ),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        line(
          switch (t?.kind) {
            TrackKind.tv || TrackKind.lineIn => 'Source',
            _ => 'Track',
          },
          t?.title ?? 'No music',
          big: true,
        ),
        line('Artist', t?.artist),
        line('Album', t?.album),
        if (t?.queueNumber != null)
          Text('Track ${t!.queueNumber} in queue', style: label),
      ],
    );
    final art = artSize;
    if (art != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CoverArt(
              url: t?.artUrl,
              icon: trackIcon(t, playing: isPlaying(s)),
              size: art,
              radius: 2,
            ),
            const SizedBox(width: 16),
            Expanded(child: info),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, box) => Center(
              child: CoverArt(
                url: t?.artUrl,
                icon: trackIcon(t, playing: isPlaying(s)),
                size: box.maxWidth.clamp(0, 360),
                radius: 2,
              ),
            ),
          ),
          const SizedBox(height: 16),
          info,
        ],
      ),
    );
  }
}

/// Dark bar with transport buttons and volume.
class _TransportBar extends StatelessWidget {
  const _TransportBar({
    required this.controller,
    required this.group,
    required this.wide,
    this.onSettings,
  });
  final SonosController controller;
  final SonosGroup group;
  final bool wide;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = controller.stateOf(group);
    final playing = isPlaying(s);
    final canSkip = s.track?.canSkip != false;
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Previous',
          iconSize: 30,
          icon: const Icon(Icons.skip_previous),
          onPressed: canSkip ? () => controller.previous(group) : null,
        ),
        IconButton.filled(
          tooltip: playing ? 'Pause' : 'Play',
          iconSize: 34,
          icon: Icon(playing ? Icons.pause : Icons.play_arrow),
          onPressed: () => controller.togglePlay(group),
        ),
        IconButton(
          tooltip: 'Next',
          iconSize: 30,
          icon: const Icon(Icons.skip_next),
          onPressed: canSkip ? () => controller.next(group) : null,
        ),
      ],
    );
    final volume = Row(
      children: [
        Expanded(
          child: GroupVolumeSlider(controller: controller, group: group),
        ),
        IconButton(
          tooltip: 'Sound & settings',
          icon: const Icon(Icons.tune),
          onPressed: () => showSoundSheet(context, controller, group),
        ),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            theme.colorScheme.surfaceContainerHighest,
            theme.colorScheme.surfaceContainerHigh,
          ],
        ),
        border: Border(
          top: wide ? BorderSide.none : BorderSide(color: theme.dividerColor),
          bottom: wide
              ? BorderSide(color: theme.dividerColor)
              : BorderSide.none,
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: wide
              ? Row(
                  children: [
                    buttons,
                    const SizedBox(width: 16),
                    SizedBox(width: 320, child: volume),
                    const Spacer(),
                    Text(
                      group.label,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (onSettings != null)
                      IconButton(
                        tooltip: 'Settings',
                        icon: const Icon(Icons.settings_outlined),
                        onPressed: onSettings,
                      ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [buttons, volume],
                ),
        ),
      ),
    );
  }
}
