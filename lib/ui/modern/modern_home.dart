import 'package:material_ui/material_ui.dart';

import '../../settings/app_settings.dart';
import '../../sonos/models.dart';
import '../../sonos/sonos_controller.dart';
import '../../spotify/spotify_api.dart';
import '../../spotify/spotify_auth.dart';
import '../group_sheet.dart';
import '../home_page.dart';
import '../more_sources.dart';
import '../music_page.dart';
import '../music_sources.dart';
import '../music_widgets.dart';
import '../player_music.dart';
import '../player_common.dart';
import '../settings_page.dart';
import '../sonsify/player.dart' show showRoomPicker;
import '../sound_sheet.dart';
import '../speakers_info_page.dart';

/// The Modern interface, after the current app: one scrolling home with a
/// search pill, "Your system" room cards and music shelves, plus a floating
/// player with the room and volume always at hand.
class ModernHome extends StatefulWidget {
  const ModernHome({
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
  State<ModernHome> createState() => _ModernHomeState();
}

class _ModernHomeState extends State<ModernHome> {
  final _active = ActiveRoom();
  SpotifySession? _session;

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

  void _openSettings() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => SettingsPage(
        settings: widget.settings!,
        spotify: widget.spotify,
        controller: widget.controller,
      ),
    ),
  );

  void _openSearch() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) =>
          _SearchPage(controller: c, group: _group, session: _session),
    ),
  );

  void _openLibrary(String title, Widget body) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: body,
      ),
    ),
  );

  void _openPlayer() => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _ModernPlayer(controller: c, active: _active),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        c,
        _active,
        ?_session?.auth,
        ?_session?.library,
      ]),
      builder: (context, _) {
        final g = _active.resolve(c);
        final header = Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Material(
                  color: theme.colorScheme.surfaceContainerHighest,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: g == null ? null : _openSearch,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.search,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Search',
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Speaker info',
                icon: const Icon(Icons.info_outline),
                onPressed: c.devices.isEmpty
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => SpeakersInfoPage(controller: c),
                        ),
                      ),
              ),
              if (widget.settings != null)
                IconButton(
                  tooltip: 'Settings',
                  icon: const Icon(Icons.account_circle_outlined),
                  onPressed: _openSettings,
                ),
            ],
          ),
        );
        if (g == null) {
          return Scaffold(
            body: SafeArea(
              child: Column(
                children: [
                  header,
                  Expanded(
                    child: c.discovering
                        ? const Center(child: CircularProgressIndicator())
                        : NoSpeakersView(controller: c),
                  ),
                ],
              ),
            ),
          );
        }
        final lib = _session?.library;
        final loggedIn = _session?.auth.loggedIn == true;
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: RefreshIndicator(
              onRefresh: () => Future.wait([
                c.refresh(),
                c.loadFavorites(),
                if (loggedIn) lib!.load(),
              ]),
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  header,
                  _Section(
                    'Your system',
                    trailing: c.canGroupAll
                        ? TextButton(
                            onPressed: c.busy ? null : c.toggleGroupAll,
                            child: Text(
                              c.allGrouped ? 'Ungroup all' : 'Group all',
                            ),
                          )
                        : null,
                  ),
                  SizedBox(
                    height: 150,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        for (final room in [
                          g,
                          ...c.groups.where(
                            (x) => x.coordinatorUuid != g.coordinatorUuid,
                          ),
                        ])
                          _SystemCard(
                            controller: c,
                            group: room,
                            selected: room.coordinatorUuid == g.coordinatorUuid,
                            onTap: () => _active.value = room.coordinatorUuid,
                          ),
                      ],
                    ),
                  ),
                  if (c.phoneAudio.supported)
                    ListTile(
                      leading: const Icon(Icons.phone_android),
                      title: const Text('Play this phone'),
                      subtitle: const Text('The sound of any app'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _openLibrary(
                        'This phone',
                        PhoneAudioView(controller: c, group: _group),
                      ),
                    ),
                  if (c.favorites.isNotEmpty) ...[
                    _Section(
                      'Sonos Favorites',
                      onMore: () => _openLibrary(
                        'Sonos Favorites',
                        FavoritesList(
                          controller: c,
                          group: _group,
                          popOnSuccess: false,
                        ),
                      ),
                    ),
                    _Row(
                      controller: c,
                      items: [
                        for (final f in c.favorites)
                          _Item(
                            f.title,
                            f.description,
                            f.artUrl,
                            favoriteIcon(f),
                            ({shuffle = false}) =>
                                c.playFavorite(_group(), f, shuffle: shuffle),
                          ),
                      ],
                    ),
                  ],
                  if (loggedIn && lib!.playlists?.isNotEmpty == true) ...[
                    _Section(
                      'Spotify playlists',
                      onMore: () => _openLibrary(
                        'Spotify playlists',
                        SpotifyLibraryList(
                          controller: c,
                          group: _group,
                          library: lib,
                          albums: false,
                        ),
                      ),
                    ),
                    _Row(
                      controller: c,
                      items: [
                        for (final p in lib.playlists!.take(15))
                          _Item(
                            p.name,
                            p.subtitle,
                            p.imageUrl,
                            Icons.queue_music,
                            ({shuffle = false}) => c.playSpotify(
                              _group(),
                              p.ref,
                              shuffle: shuffle,
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (loggedIn && lib!.albums?.isNotEmpty == true) ...[
                    _Section(
                      'Spotify albums',
                      onMore: () => _openLibrary(
                        'Spotify albums',
                        SpotifyLibraryList(
                          controller: c,
                          group: _group,
                          library: lib,
                          albums: true,
                        ),
                      ),
                    ),
                    _Row(
                      controller: c,
                      items: [
                        for (final a in lib.albums!.take(15))
                          _Item(
                            a.name,
                            a.subtitle,
                            a.imageUrl,
                            Icons.album,
                            ({shuffle = false}) => c.playSpotify(
                              _group(),
                              a.ref,
                              shuffle: shuffle,
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (_session != null && !loggedIn)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
                      child: Card(
                        child: ListTile(
                          leading: const Icon(Icons.queue_music),
                          title: const Text('Add Spotify'),
                          subtitle: const Text(
                            'Your playlists and albums show up here',
                          ),
                          trailing: FilledButton(
                            onPressed: _session!.auth.loggingIn
                                ? null
                                : _session!.auth.login,
                            child: const Text('Connect'),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          bottomNavigationBar: _PlayerBar(
            controller: c,
            group: g,
            onOpen: _openPlayer,
            onPickRoom: () => showRoomPicker(context, c, _active),
          ),
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, {this.onMore, this.trailing});
  final String title;
  final VoidCallback? onMore;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 8, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
          ),
        ),
        ?trailing,
        if (onMore != null)
          TextButton(onPressed: onMore, child: const Text('See all')),
      ],
    ),
  );
}

class _Item {
  const _Item(this.title, this.subtitle, this.art, this.icon, this.play);
  final String title;
  final String subtitle;
  final String? art;
  final IconData icon;
  final Future<bool> Function({bool shuffle}) play;
}

/// Rounded cover cards with a play button on the artwork.
class _Row extends StatelessWidget {
  const _Row({required this.controller, required this.items});
  final SonosController controller;
  final List<_Item> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 196,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final it in items)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: SizedBox(
                width: 140,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Stack(
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => playAndReport(
                            context,
                            controller,
                            it.title,
                            it.play,
                          ),
                          child: CoverArt(
                            url: it.art,
                            icon: it.icon,
                            size: 140,
                            radius: 18,
                          ),
                        ),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: IconButton.filled(
                            tooltip: 'Shuffle ${it.title}',
                            iconSize: 20,
                            style: IconButton.styleFrom(
                              backgroundColor: theme.colorScheme.surface
                                  .withAlpha(230),
                              foregroundColor: theme.colorScheme.onSurface,
                            ),
                            icon: const Icon(Icons.shuffle),
                            onPressed: () => playAndReport(
                              context,
                              controller,
                              it.title,
                              () => it.play(shuffle: true),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      it.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      it.subtitle,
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
        ],
      ),
    );
  }
}

/// A room in "Your system": what plays there, with play/pause.
class _SystemCard extends StatelessWidget {
  const _SystemCard({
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
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Material(
        color: theme.cardTheme.color ?? theme.colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(
            color: selected ? theme.colorScheme.onSurface : Colors.transparent,
            width: 2,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 190,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          group.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (playing)
                        Icon(
                          Icons.graphic_eq,
                          size: 18,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                    ],
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      CoverArt(
                        url: t?.artUrl,
                        icon: trackIcon(t, playing: playing),
                        size: 52,
                        radius: 12,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t == null || t.title.isEmpty
                                  ? 'Nothing playing'
                                  : t.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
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
                    ],
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: playing
                          ? 'Pause ${group.label}'
                          : 'Play ${group.label}',
                      icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                      onPressed: () => controller.togglePlay(group),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating dark player: track, play/pause, the room pill and volume.
class _PlayerBar extends StatelessWidget {
  const _PlayerBar({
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
    final base = Theme.of(context);
    final bg = base.colorScheme.inverseSurface;
    final fg = base.colorScheme.onInverseSurface;
    final s = controller.stateOf(group);
    final playing = isPlaying(s);
    final t = s.track;
    // Light-on-dark inside the bar, whatever the page brightness.
    final theme = base.copyWith(
      iconTheme: IconThemeData(color: fg),
      sliderTheme: base.sliderTheme.copyWith(
        activeTrackColor: fg,
        thumbColor: fg,
        inactiveTrackColor: fg.withAlpha(60),
      ),
      textTheme: base.textTheme.apply(bodyColor: fg, displayColor: fg),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: fg),
      ),
    );
    return Theme(
      data: theme,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(26),
            clipBehavior: Clip.antiAlias,
            elevation: 6,
            child: InkWell(
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 6, 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        CoverArt(
                          url: t?.artUrl,
                          icon: trackIcon(t, playing: playing),
                          size: 46,
                          radius: 12,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                trackTitle(t),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (t?.artist.isNotEmpty == true)
                                Text(
                                  t!.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: fg.withAlpha(180),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: playing ? 'Pause' : 'Play',
                          iconSize: 32,
                          icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                          onPressed: () => controller.togglePlay(group),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        ActionChip(
                          avatar: Icon(
                            group.members.length > 1
                                ? Icons.speaker_group
                                : Icons.speaker,
                            size: 18,
                            color: bg,
                          ),
                          label: Text(group.label),
                          labelStyle: TextStyle(
                            color: bg,
                            fontWeight: FontWeight.w600,
                          ),
                          backgroundColor: fg,
                          side: BorderSide.none,
                          shape: const StadiumBorder(),
                          onPressed: onPickRoom,
                        ),
                        Expanded(
                          child: GroupVolumeSlider(
                            controller: controller,
                            group: group,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Expanded player in a sheet: art, controls, volume and the queue.
class _ModernPlayer extends StatelessWidget {
  const _ModernPlayer({required this.controller, required this.active});
  final SonosController controller;
  final ActiveRoom active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([controller, active]),
      builder: (context, _) {
        final g = active.resolve(controller);
        if (g == null) return const SizedBox.shrink();
        final s = controller.stateOf(g);
        final t = s.track;
        final playing = isPlaying(s);
        final canSkip = t?.canSkip != false;
        return FractionallySizedBox(
          heightFactor: 0.92,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            children: [
              Center(
                child: ActionChip(
                  avatar: const Icon(Icons.speaker_group_outlined, size: 18),
                  label: Text(g.label),
                  shape: const StadiumBorder(),
                  onPressed: () => showRoomPicker(context, controller, active),
                ),
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, box) => Center(
                  child: CoverArt(
                    url: t?.artUrl,
                    icon: trackIcon(t, playing: playing),
                    size: box.maxWidth.clamp(0, 380),
                    radius: 24,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                trackTitle(t),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                [
                  if (t?.artist.isNotEmpty == true) t!.artist,
                  if (t?.album.isNotEmpty == true) t!.album,
                ].join(' · '),
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  ShuffleButton(controller: controller, group: g),
                  IconButton.outlined(
                    tooltip: 'Previous',
                    iconSize: 30,
                    icon: const Icon(Icons.skip_previous),
                    onPressed: canSkip ? () => controller.previous(g) : null,
                  ),
                  IconButton.filled(
                    tooltip: playing ? 'Pause' : 'Play',
                    iconSize: 44,
                    style: IconButton.styleFrom(
                      minimumSize: const Size(96, 72),
                    ),
                    icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                    onPressed: () => controller.togglePlay(g),
                  ),
                  IconButton.outlined(
                    tooltip: 'Next',
                    iconSize: 30,
                    icon: const Icon(Icons.skip_next),
                    onPressed: canSkip ? () => controller.next(g) : null,
                  ),
                  RepeatButton(controller: controller, group: g),
                ],
              ),
              const SizedBox(height: 8),
              GroupVolumeSlider(controller: controller, group: g),
              Wrap(
                spacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: controller.busy
                        ? null
                        : () => showGroupSheet(context, controller, g),
                    icon: const Icon(Icons.speaker_group_outlined),
                    label: const Text('Group'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => showSoundSheet(context, controller, g),
                    icon: const Icon(Icons.tune),
                    label: const Text('Sound'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Queue',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              QueueList(controller: controller, group: g, shrinkWrap: true),
            ],
          ),
        );
      },
    );
  }
}

class _SearchPage extends StatelessWidget {
  const _SearchPage({
    required this.controller,
    required this.group,
    required this.session,
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final SpotifySession? session;

  @override
  Widget build(BuildContext context) {
    final s = session;
    return Scaffold(
      appBar: AppBar(title: const Text('Search')),
      body: SpeakerMusic(
        controller: controller,
        group: group,
        otherwise: s == null
            ? const Center(child: Text('Spotify is not available'))
            : ListenableBuilder(
                listenable: s.auth,
                builder: (context, _) => Column(
                  children: [
                    SpotifyLinkRow(controller: controller, group: group),
                    Expanded(
                      child: s.auth.loggedIn
                          ? SpotifySearchView(
                              controller: controller,
                              group: group,
                              api: s.api,
                              autofocus: true,
                            )
                          : SpotifyConnectPrompt(
                              auth: s.auth,
                              message: 'Connect Spotify to search for music.',
                            ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
