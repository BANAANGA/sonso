import 'package:material_ui/material_ui.dart';

import '../../settings/app_settings.dart';
import '../../sonos/models.dart';
import '../../sonos/music.dart';
import '../../sonos/sonos_controller.dart';
import '../../spotify/spotify_api.dart';
import '../../spotify/spotify_auth.dart';
import '../home_page.dart';
import '../music_page.dart';
import '../more_sources.dart';
import '../music_widgets.dart';
import '../player_music.dart';
import '../settings_page.dart';
import 'player.dart';

/// The music-first interface used by the Sonsify theme: Home, Search and
/// Library tabs, with a mini player for the room you control.
class SonsifyHome extends StatefulWidget {
  const SonsifyHome({
    super.key,
    required this.controller,
    this.spotify,
    this.settings,
    this.spotifyApi,
    this.now,
  });
  final SonosController controller;
  final SpotifyAuth? spotify;
  final AppSettings? settings;

  /// Overrides the Spotify Web API client (for tests and screenshots).
  final SpotifyApi? spotifyApi;

  /// Overrides the clock for the greeting (for screenshots).
  final DateTime Function()? now;

  @override
  State<SonsifyHome> createState() => _SonsifyHomeState();
}

class _SonsifyHomeState extends State<SonsifyHome> {
  final _active = ActiveRoom();
  int _tab = 0;
  SpotifyApi? _api;
  SpotifyLibrary? _library;
  bool _wasLoggedIn = false;

  SonosController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    final auth = widget.spotify;
    if (auth != null) {
      _api = widget.spotifyApi ?? SpotifyApi(auth);
      _library = SpotifyLibrary(_api!);
      auth.addListener(_onAuth);
      _onAuth();
    }
    c.loadFavorites();
  }

  /// Loads the library after logging in, clears it after logging out.
  void _onAuth() {
    final loggedIn = widget.spotify!.loggedIn;
    if (loggedIn && !_wasLoggedIn) _library!.load();
    if (!loggedIn && _wasLoggedIn) _library!.clear();
    _wasLoggedIn = loggedIn;
  }

  @override
  void dispose() {
    widget.spotify?.removeListener(_onAuth);
    _library?.dispose();
    _active.dispose();
    super.dispose();
  }

  SonosGroup _group() => _active.resolve(c)!;

  void _openPlayer() => Navigator.of(context).push(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => NowPlayingPage(controller: c, active: _active),
    ),
  );

  void _pickRoom() => showRoomPicker(context, c, _active);

  void _openSettings() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => SettingsPage(
        settings: widget.settings!,
        spotify: widget.spotify,
        controller: widget.controller,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([c, _active]),
      builder: (context, _) {
        final group = _active.resolve(c);
        if (group == null) {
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
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: IndexedStack(
              index: _tab,
              children: [
                _HomeTab(
                  controller: c,
                  active: _active,
                  group: _group,
                  auth: widget.spotify,
                  library: _library,
                  greeting: _greeting(),
                  onSettings: widget.settings == null ? null : _openSettings,
                  onPickRoom: _pickRoom,
                  onShowLibrary: () => setState(() => _tab = 2),
                ),
                SpeakerMusic(
                  controller: c,
                  group: _group,
                  otherwise: _SearchTab(
                    controller: c,
                    group: _group,
                    auth: widget.spotify,
                    api: _api,
                  ),
                ),
                SpeakerMusic(
                  controller: c,
                  group: _group,
                  otherwise: _LibraryTab(
                    controller: c,
                    group: _group,
                    auth: widget.spotify,
                    library: _library,
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MiniPlayer(
                controller: c,
                group: group,
                onOpen: _openPlayer,
                onPickRoom: _pickRoom,
              ),
              NavigationBarTheme(
                data: NavigationBarThemeData(
                  backgroundColor: theme.colorScheme.surface,
                  indicatorColor: Colors.transparent,
                  iconTheme: WidgetStateProperty.resolveWith(
                    (s) => IconThemeData(
                      size: 26,
                      color: s.contains(WidgetState.selected)
                          ? theme.colorScheme.onSurface
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                child: NavigationBar(
                  height: 64,
                  selectedIndex: _tab,
                  onDestinationSelected: (i) => setState(() => _tab = i),
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home),
                      label: 'Home',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.search),
                      selectedIcon: Icon(Icons.manage_search),
                      label: 'Search',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.library_music_outlined),
                      selectedIcon: Icon(Icons.library_music),
                      label: 'Your Library',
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

  String _greeting() {
    final h = (widget.now ?? DateTime.now)().hour;
    if (h < 5) return 'Good night';
    if (h < 12) return 'Good morning';
    if (h < 18) return 'Good afternoon';
    return 'Good evening';
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 8, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

// ---------------- Home ----------------

class _HomeTab extends StatelessWidget {
  const _HomeTab({
    required this.controller,
    required this.active,
    required this.group,
    required this.auth,
    required this.library,
    required this.greeting,
    required this.onSettings,
    required this.onPickRoom,
    required this.onShowLibrary,
  });
  final SonosController controller;
  final ActiveRoom active;
  final SonosGroup Function() group;
  final SpotifyAuth? auth;
  final SpotifyLibrary? library;
  final String greeting;
  final VoidCallback? onSettings;
  final VoidCallback onPickRoom;
  final VoidCallback onShowLibrary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = controller;
    final current = group();
    final elsewhere = [
      for (final g in c.groups)
        if (g.coordinatorUuid != current.coordinatorUuid &&
            isPlaying(c.stateOf(g)))
          g,
    ];
    final lib = library;
    return ListenableBuilder(
      listenable: Listenable.merge([?auth, ?lib]),
      builder: (context, _) => RefreshIndicator(
        onRefresh: () async {
          await Future.wait([
            c.refresh(),
            c.loadFavorites(),
            if (auth?.loggedIn == true && lib != null) lib.load(),
          ]);
        },
        child: ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 4, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      greeting,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Choose a room',
                    icon: const Icon(Icons.speaker_group_outlined),
                    onPressed: onPickRoom,
                  ),
                  GroupAllButton(controller: c),
                  if (onSettings != null)
                    IconButton(
                      tooltip: 'Settings',
                      icon: const Icon(Icons.settings_outlined),
                      onPressed: onSettings,
                    ),
                ],
              ),
            ),
            if (c.error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  c.error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            if (c.favorites.isNotEmpty) ...[
              const _Heading('Sonos Favorites'),
              _FavoriteGrid(controller: c, group: group),
            ],
            if (elsewhere.isNotEmpty) ...[
              const _Heading('Playing in other rooms'),
              SizedBox(
                height: 72,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final g in elsewhere)
                      _OtherRoomCard(
                        controller: c,
                        group: g,
                        onTap: () => active.value = g.coordinatorUuid,
                      ),
                  ],
                ),
              ),
            ],
            if (auth != null && lib != null)
              if (auth!.loggedIn) ...[
                if (lib.playlists?.isNotEmpty == true) ...[
                  _Heading(
                    'Your playlists',
                    trailing: TextButton(
                      onPressed: onShowLibrary,
                      child: const Text('Show all'),
                    ),
                  ),
                  _Carousel(
                    controller: c,
                    group: group,
                    items: lib.playlists!.take(12).toList(),
                  ),
                ],
                if (lib.albums?.isNotEmpty == true) ...[
                  const _Heading('Your albums'),
                  _Carousel(
                    controller: c,
                    group: group,
                    items: lib.albums!.take(12).toList(),
                  ),
                ],
                if (lib.loading && !lib.loaded)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ] else
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
                  child: Card(
                    child: ListTile(
                      leading: const Icon(Icons.queue_music),
                      title: const Text('See your Spotify playlists here'),
                      subtitle: const Text('Connect Spotify to search too'),
                      trailing: FilledButton(
                        onPressed: auth!.loggingIn ? null : auth!.login,
                        child: const Text('Connect'),
                      ),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// Two columns of compact Sonos Favorite tiles.
class _FavoriteGrid extends StatelessWidget {
  const _FavoriteGrid({required this.controller, required this.group});
  final SonosController controller;
  final SonosGroup Function() group;

  @override
  Widget build(BuildContext context) {
    final favs = controller.favorites.take(8).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: LayoutBuilder(
        builder: (context, box) {
          final w = (box.maxWidth - 8) / 2;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in favs)
                SizedBox(
                  width: w,
                  child: _FavoriteShortcut(
                    controller: controller,
                    group: group,
                    favorite: f,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _FavoriteShortcut extends StatelessWidget {
  const _FavoriteShortcut({
    required this.controller,
    required this.group,
    required this.favorite,
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final SonosFavorite favorite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = favorite;
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => playAndReport(
          context,
          controller,
          f.title,
          () => controller.playFavorite(group(), f),
        ),
        onLongPress: f.isContainer
            ? () => playAndReport(
                context,
                controller,
                f.title,
                () => controller.playFavorite(group(), f, shuffle: true),
              )
            : null,
        child: Row(
          children: [
            CoverArt(url: f.artUrl, icon: favoriteIcon(f), size: 56, radius: 0),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                f.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}

class _OtherRoomCard extends StatelessWidget {
  const _OtherRoomCard({
    required this.controller,
    required this.group,
    required this.onTap,
  });
  final SonosController controller;
  final SonosGroup group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = controller.stateOf(group).track;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 240,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  CoverArt(
                    url: t?.artUrl,
                    icon: trackIcon(t, playing: true),
                    size: 56,
                    radius: 4,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          trackTitle(t),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (t?.artist.isNotEmpty == true)
                          Text(
                            t!.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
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

/// A horizontal row of square cover cards.
class _Carousel extends StatelessWidget {
  const _Carousel({
    required this.controller,
    required this.group,
    required this.items,
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final List<SpotifyItem> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 196,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final item in items)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => playAndReport(
                  context,
                  controller,
                  item.name,
                  () => controller.playSpotify(group(), item.ref),
                ),
                onLongPress: () => playAndReport(
                  context,
                  controller,
                  item.name,
                  () =>
                      controller.playSpotify(group(), item.ref, shuffle: true),
                ),
                child: SizedBox(
                  width: 140,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CoverArt(
                        url: item.imageUrl,
                        icon: spotifyIcon(item.ref.type),
                        size: 140,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        item.subtitle,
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

// ---------------- Search ----------------

class _SearchTab extends StatelessWidget {
  const _SearchTab({
    required this.controller,
    required this.group,
    required this.auth,
    required this.api,
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final SpotifyAuth? auth;
  final SpotifyApi? api;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(
            'Search',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        if (auth == null)
          const Expanded(child: Center(child: Text('Spotify is not available')))
        else
          Expanded(
            child: ListenableBuilder(
              listenable: auth!,
              builder: (context, _) => auth!.loggedIn
                  ? SpotifySearchView(
                      controller: controller,
                      group: group,
                      api: api!,
                    )
                  : SpotifyConnectPrompt(
                      auth: auth!,
                      message: 'Connect Spotify to search for music.',
                    ),
            ),
          ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SpotifyLinkRow(controller: controller, group: group),
        ),
      ],
    );
  }
}

// ---------------- Library ----------------

enum _Shelf {
  playlists,
  albums,
  favorites,
  radio,
  sonosPlaylists,
  library,
  say,
  phone,
}

class _LibraryTab extends StatefulWidget {
  const _LibraryTab({
    required this.controller,
    required this.group,
    required this.auth,
    required this.library,
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final SpotifyAuth? auth;
  final SpotifyLibrary? library;

  @override
  State<_LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<_LibraryTab> {
  _Shelf _shelf = _Shelf.playlists;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = widget.auth;
    final lib = widget.library;
    return ListenableBuilder(
      listenable: Listenable.merge([?auth, ?lib]),
      builder: (context, _) {
        final loggedIn = auth?.loggedIn == true;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 4, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Your Library',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (loggedIn && lib != null)
                    PopupMenuButton<String>(
                      tooltip: 'Spotify account',
                      icon: const Icon(Icons.account_circle_outlined),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          enabled: false,
                          child: Text(lib.name ?? 'Spotify'),
                        ),
                        const PopupMenuItem(
                          value: 'reload',
                          child: Text('Reload'),
                        ),
                        const PopupMenuItem(
                          value: 'logout',
                          child: Text('Disconnect Spotify'),
                        ),
                      ],
                      onSelected: (v) =>
                          v == 'logout' ? auth!.logout() : lib.load(),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final (shelf, label) in [
                    (_Shelf.playlists, 'Playlists'),
                    (_Shelf.albums, 'Albums'),
                    if (widget.controller.showFavorites)
                      (_Shelf.favorites, 'Sonos Favorites'),
                    (_Shelf.radio, 'Radio'),
                    (_Shelf.sonosPlaylists, 'Sonos playlists'),
                    (_Shelf.library, 'Music library'),
                    (_Shelf.say, 'Say'),
                    if (widget.controller.phoneAudio.supported)
                      (_Shelf.phone, 'This phone'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _shelf == shelf,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _shelf = shelf),
                    ),
                ],
              ),
            ),
            Expanded(
              child: switch (_shelf) {
                _Shelf.say => SpeakView(
                  controller: widget.controller,
                  group: widget.group,
                ),
                _Shelf.phone => PhoneAudioView(
                  controller: widget.controller,
                  group: widget.group,
                ),
                _Shelf.radio => RadioSearchView(
                  controller: widget.controller,
                  group: widget.group,
                ),
                _Shelf.sonosPlaylists => LibraryBrowser(
                  key: const ValueKey('sq'),
                  controller: widget.controller,
                  group: widget.group,
                  rootId: 'SQ:',
                ),
                _Shelf.library => LibraryBrowser(
                  key: const ValueKey('lib'),
                  controller: widget.controller,
                  group: widget.group,
                  rootId: 'A:',
                ),
                _Shelf.favorites => FavoritesList(
                  controller: widget.controller,
                  group: widget.group,
                  popOnSuccess: false,
                ),
                _ when auth == null || lib == null => const Center(
                  child: Text('Spotify is not available'),
                ),
                _ when !loggedIn => SpotifyConnectPrompt(
                  auth: auth,
                  message: 'Connect Spotify to see your playlists and albums.',
                ),
                _ => SpotifyLibraryList(
                  controller: widget.controller,
                  group: widget.group,
                  library: lib,
                  albums: _shelf == _Shelf.albums,
                ),
              },
            ),
          ],
        );
      },
    );
  }
}
