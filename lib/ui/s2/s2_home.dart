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
import '../player_music.dart';
import '../player_common.dart';
import '../settings_page.dart';
import '../sonsify/player.dart' show showRoomPicker;
import '../sound_sheet.dart';
import '../speakers_info_page.dart';

/// The S2 interface: a modern take on the 2020–2024 app. Home, Browse, Rooms,
/// Search and Settings tabs on black, with a now-playing bar above them.
class S2Home extends StatefulWidget {
  const S2Home({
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
  State<S2Home> createState() => _S2HomeState();
}

class _S2HomeState extends State<S2Home> {
  final _active = ActiveRoom();
  SpotifySession? _session;
  int _tab = 0;

  SonosController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    if (widget.spotify != null) {
      _session = SpotifySession(widget.spotify!, api: widget.spotifyApi);
    }
    c.loadFavorites();
  }

  @override
  void dispose() {
    _session?.dispose();
    _active.dispose();
    super.dispose();
  }

  SonosGroup _group() => _active.resolve(c)!;

  void _openPlayer() => Navigator.of(context).push(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _S2Player(controller: c, active: _active),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([c, _active]),
      builder: (context, _) {
        final g = _active.resolve(c);
        final tabs = <Widget>[
          if (g != null) ...[
            _HomeTab(
              controller: c,
              group: _group,
              session: _session,
              onSeeRooms: () => setState(() => _tab = 2),
            ),
            _TitledTab(
              title: 'Browse',
              child: MusicSources(
                controller: c,
                group: _group,
                session: _session,
              ),
            ),
            _RoomsTab(
              controller: c,
              active: _active,
              onOpenPlayer: _openPlayer,
            ),
            _TitledTab(
              title: 'Search',
              child: SpeakerMusic(
                controller: c,
                group: _group,
                otherwise: _session == null
                    ? const Center(child: Text('Spotify is not available'))
                    : ListenableBuilder(
                        listenable: _session!.auth,
                        builder: (context, _) => Column(
                          children: [
                            Expanded(
                              child: _session!.auth.loggedIn
                                  ? SpotifySearchView(
                                      controller: c,
                                      group: _group,
                                      api: _session!.api,
                                    )
                                  : SpotifyConnectPrompt(
                                      auth: _session!.auth,
                                      message: 'Connect Spotify to search for music.',
                                    ),
                            ),
                            SpotifyLinkRow(controller: c, group: _group),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
              ),
            ),
          ] else
            for (var i = 0; i < 4; i++)
              c.discovering
                  ? const Center(child: CircularProgressIndicator())
                  : SafeArea(child: NoSpeakersView(controller: c)),
          if (widget.settings != null)
            SettingsPage(
              settings: widget.settings!,
              spotify: widget.spotify,
              controller: widget.controller,
            )
          else
            const SizedBox.shrink(),
        ];
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: IndexedStack(index: _tab, children: tabs),
          ),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (g != null)
                _NowPlayingBar(
                  controller: c,
                  group: g,
                  onOpen: _openPlayer,
                  onPickRoom: () => showRoomPicker(context, c, _active),
                ),
              NavigationBarTheme(
                data: NavigationBarThemeData(
                  backgroundColor: theme.colorScheme.surface,
                  indicatorColor: Colors.transparent,
                  labelTextStyle: WidgetStateProperty.resolveWith(
                    (s) => theme.textTheme.labelSmall?.copyWith(
                      color: s.contains(WidgetState.selected)
                          ? theme.colorScheme.onSurface
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  iconTheme: WidgetStateProperty.resolveWith(
                    (s) => IconThemeData(
                      color: s.contains(WidgetState.selected)
                          ? theme.colorScheme.onSurface
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                child: NavigationBar(
                  height: 62,
                  selectedIndex: _tab,
                  onDestinationSelected: (i) => setState(() => _tab = i),
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home),
                      label: 'Home',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.grid_view_outlined),
                      selectedIcon: Icon(Icons.grid_view),
                      label: 'Browse',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.speaker_group_outlined),
                      selectedIcon: Icon(Icons.speaker_group),
                      label: 'Rooms',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.search),
                      label: 'Search',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(Icons.settings),
                      label: 'Settings',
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

class _BigTitle extends StatelessWidget {
  const _BigTitle(this.text, {this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.headlineMedium
                ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class _TitledTab extends StatelessWidget {
  const _TitledTab({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _BigTitle(title),
      Expanded(child: child),
    ],
  );
}

// ---------------- Home ----------------

class _Tile {
  const _Tile(this.title, this.subtitle, this.art, this.icon, this.play);
  final String title;
  final String subtitle;
  final String? art;
  final IconData icon;
  final Future<bool> Function({bool shuffle}) play;
}

class _HomeTab extends StatelessWidget {
  const _HomeTab({
    required this.controller,
    required this.group,
    required this.session,
    required this.onSeeRooms,
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final SpotifySession? session;
  final VoidCallback onSeeRooms;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final s = session;
    return ListenableBuilder(
      listenable: Listenable.merge([?s?.auth, ?s?.library]),
      builder: (context, _) {
        final playing = [
          for (final g in c.groups)
            if (isPlaying(c.stateOf(g))) g,
        ];
        final lib = s?.library;
        return RefreshIndicator(
          onRefresh: () => Future.wait([
            c.refresh(),
            c.loadFavorites(),
            if (s?.auth.loggedIn == true) lib!.load(),
          ]),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              const _BigTitle('Home'),
              if (playing.isNotEmpty) ...[
                _SectionTitle('Playing now', onMore: onSeeRooms),
                SizedBox(
                  height: 64,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    children: [
                      for (final g in playing)
                        _PlayingChip(controller: c, group: g),
                    ],
                  ),
                ),
              ],
              if (c.favorites.isNotEmpty) ...[
                const _SectionTitle('Sonos Favorites'),
                _Shelf(
                  controller: c,
                  tiles: [
                    for (final f in c.favorites)
                      _Tile(
                        f.title,
                        f.description,
                        f.artUrl,
                        favoriteIcon(f),
                        ({shuffle = false}) =>
                            c.playFavorite(group(), f, shuffle: shuffle),
                      ),
                  ],
                ),
              ],
              if (lib?.playlists?.isNotEmpty == true) ...[
                const _SectionTitle('Your Spotify playlists'),
                _Shelf(
                  controller: c,
                  tiles: [
                    for (final p in lib!.playlists!.take(15))
                      _Tile(
                        p.name,
                        p.subtitle,
                        p.imageUrl,
                        Icons.queue_music,
                        ({shuffle = false}) =>
                            c.playSpotify(group(), p.ref, shuffle: shuffle),
                      ),
                  ],
                ),
              ],
              if (lib?.albums?.isNotEmpty == true) ...[
                const _SectionTitle('Your Spotify albums'),
                _Shelf(
                  controller: c,
                  tiles: [
                    for (final a in lib!.albums!.take(15))
                      _Tile(
                        a.name,
                        a.subtitle,
                        a.imageUrl,
                        Icons.album,
                        ({shuffle = false}) =>
                            c.playSpotify(group(), a.ref, shuffle: shuffle),
                      ),
                  ],
                ),
              ],
              if (s != null && !s.auth.loggedIn)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
                  child: Card(
                    child: ListTile(
                      leading: const Icon(Icons.queue_music),
                      title: const Text('Add your Spotify library'),
                      subtitle: const Text('Playlists and albums show up here'),
                      trailing: FilledButton(
                        onPressed: s.auth.loggingIn ? null : s.auth.login,
                        child: const Text('Connect'),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.onMore});
  final String text;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 18, 8, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
        if (onMore != null)
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.chevron_right),
            onPressed: onMore,
          ),
      ],
    ),
  );
}

class _Shelf extends StatelessWidget {
  const _Shelf({required this.controller, required this.tiles});
  final SonosController controller;
  final List<_Tile> tiles;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 178,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        children: [
          for (final t in tiles)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () =>
                    playAndReport(context, controller, t.title, t.play),
                onLongPress: () => playAndReport(
                  context,
                  controller,
                  t.title,
                  () => t.play(shuffle: true),
                ),
                child: SizedBox(
                  width: 128,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CoverArt(url: t.art, icon: t.icon, size: 128, radius: 12),
                      const SizedBox(height: 8),
                      Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        t.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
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

class _PlayingChip extends StatelessWidget {
  const _PlayingChip({required this.controller, required this.group});
  final SonosController controller;
  final SonosGroup group;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = controller.stateOf(group).track;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Container(
        width: 230,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            CoverArt(
              url: t?.artUrl,
              icon: trackIcon(t, playing: true),
              size: 48,
              radius: 8,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    trackTitle(t),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Rooms ----------------

class _RoomsTab extends StatelessWidget {
  const _RoomsTab({
    required this.controller,
    required this.active,
    required this.onOpenPlayer,
  });
  final SonosController controller;
  final ActiveRoom active;
  final VoidCallback onOpenPlayer;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final current = active.resolve(c);
    final anyPlaying = c.groups.any((g) => isPlaying(c.stateOf(g)));
    return RefreshIndicator(
      onRefresh: c.refresh,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          _BigTitle(
            'Rooms',
            trailing: TextButton(
              onPressed: anyPlaying
                  ? () {
                      for (final g in c.groups) {
                        if (isPlaying(c.stateOf(g))) c.togglePlay(g);
                      }
                    }
                  : null,
              child: const Text('Pause All'),
            ),
          ),
          for (final g in c.groups)
            _RoomCard(
              controller: c,
              group: g,
              selected: g.coordinatorUuid == current?.coordinatorUuid,
              onTap: () {
                active.value = g.coordinatorUuid;
                onOpenPlayer();
              },
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Wrap(
              spacing: 8,
              children: [
                if (c.canGroupAll)
                  OutlinedButton.icon(
                    onPressed: c.busy ? null : c.toggleGroupAll,
                    icon: Icon(
                      c.allGrouped ? Icons.call_split : Icons.merge_type,
                    ),
                    label: Text(c.allGrouped ? 'Ungroup all' : 'Group all'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SpeakersInfoPage(controller: c),
                    ),
                  ),
                  icon: const Icon(Icons.info_outline),
                  label: const Text('Speaker info'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoomCard extends StatelessWidget {
  const _RoomCard({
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? theme.colorScheme.onSurface : Colors.transparent,
            width: 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                CoverArt(
                  url: t?.artUrl,
                  icon: trackIcon(t, playing: playing),
                  size: 60,
                  radius: 10,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.label,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        trackTitle(t),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (t?.artist.isNotEmpty == true)
                        Text(
                          t!.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Group',
                  icon: const Icon(Icons.link),
                  onPressed: controller.busy
                      ? null
                      : () => showGroupSheet(context, controller, group),
                ),
                IconButton(
                  tooltip: playing ? 'Pause' : 'Play',
                  icon: Icon(
                    playing ? Icons.pause_circle : Icons.play_circle,
                    size: 36,
                  ),
                  onPressed: () => controller.togglePlay(group),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------- Now playing ----------------

class _NowPlayingBar extends StatelessWidget {
  const _NowPlayingBar({
    required this.controller,
    required this.group,
    required this.onOpen,
    required this.onPickRoom,
  });
  final SonosController controller;
  final SonosGroup group;
  final VoidCallback onOpen;
  final VoidCallback onPickRoom;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = controller.stateOf(group);
    final playing = isPlaying(s);
    final t = s.track;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                CoverArt(
                  url: t?.artUrl,
                  icon: trackIcon(t, playing: playing),
                  size: 46,
                  radius: 8,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        trackTitle(t),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        [
                          group.label,
                          if (t?.artist.isNotEmpty == true) t!.artist,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Choose a room',
                  icon: const Icon(Icons.speaker_group_outlined),
                  onPressed: onPickRoom,
                ),
                IconButton(
                  tooltip: playing ? 'Pause' : 'Play',
                  iconSize: 30,
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                  onPressed: () => controller.togglePlay(group),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _S2Player extends StatelessWidget {
  const _S2Player({required this.controller, required this.active});
  final SonosController controller;
  final ActiveRoom active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([controller, active]),
      builder: (context, _) {
        final g = active.resolve(controller);
        if (g == null) return const Scaffold();
        final s = controller.stateOf(g);
        final t = s.track;
        final playing = isPlaying(s);
        final canSkip = t?.canSkip != false;
        return Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Close',
                        iconSize: 32,
                        icon: const Icon(Icons.keyboard_arrow_down),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Expanded(
                        child: TextButton(
                          onPressed: () =>
                              showRoomPicker(context, controller, active),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  g.label,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const Icon(Icons.expand_more),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Sound & settings',
                        icon: const Icon(Icons.tune),
                        onPressed: () => showSoundSheet(context, controller, g),
                      ),
                    ],
                  ),
                  Expanded(
                    child: Center(
                      child: LayoutBuilder(
                        builder: (context, box) => CoverArt(
                          url: t?.artUrl,
                          icon: trackIcon(t, playing: playing),
                          size: [
                            box.maxWidth,
                            box.maxHeight - 16,
                            440.0,
                          ].reduce((a, b) => a < b ? a : b),
                          radius: 14,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    trackTitle(t),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    t?.artist ?? '',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      ShuffleButton(
                        controller: controller,
                        group: g,
                        iconSize: 28,
                        rounded: true,
                      ),
                      IconButton(
                        tooltip: 'Previous',
                        iconSize: 38,
                        icon: const Icon(Icons.skip_previous_rounded),
                        onPressed: canSkip
                            ? () => controller.previous(g)
                            : null,
                      ),
                      IconButton(
                        tooltip: playing ? 'Pause' : 'Play',
                        iconSize: 76,
                        color: theme.colorScheme.onSurface,
                        icon: Icon(
                          playing
                              ? Icons.pause_circle_filled
                              : Icons.play_circle_filled,
                        ),
                        onPressed: () => controller.togglePlay(g),
                      ),
                      IconButton(
                        tooltip: 'Next',
                        iconSize: 38,
                        icon: const Icon(Icons.skip_next_rounded),
                        onPressed: canSkip ? () => controller.next(g) : null,
                      ),
                      RepeatButton(
                        controller: controller,
                        group: g,
                        iconSize: 28,
                        rounded: true,
                      ),
                    ],
                  ),
                  GroupVolumeSlider(controller: controller, group: g),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                        onPressed: () => showModalBottomSheet(
                          context: context,
                          showDragHandle: true,
                          isScrollControlled: true,
                          useSafeArea: true,
                          builder: (_) => SizedBox(
                            height: MediaQuery.sizeOf(context).height * 0.75,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    0,
                                    20,
                                    8,
                                  ),
                                  child: Text(
                                    'Queue',
                                    style: theme.textTheme.titleLarge?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: QueueList(
                                    controller: controller,
                                    group: g,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.queue_music),
                        label: const Text('Queue'),
                      ),
                      TextButton.icon(
                        onPressed: controller.busy
                            ? null
                            : () => showGroupSheet(context, controller, g),
                        icon: const Icon(Icons.speaker_group_outlined),
                        label: const Text('Group'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
