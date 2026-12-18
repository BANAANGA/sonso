import 'package:material_ui/material_ui.dart';

import '../sonos/models.dart';
import '../sonos/sonos_controller.dart';
import '../spotify/spotify_api.dart';
import '../spotify/spotify_auth.dart';
import 'more_sources.dart';
import 'music_widgets.dart';
import 'player_music.dart';

/// Pick something to play on [group]: Sonos Favorites or Spotify (search,
/// playlists and albums).
class MusicPage extends StatelessWidget {
  const MusicPage({
    super.key,
    required this.controller,
    required this.group,
    this.spotify,
    this.spotifyApi,
  });
  final SonosController controller;
  final SonosGroup group;
  final SpotifyAuth? spotify;

  /// Overrides the Spotify Web API client (for tests and screenshots).
  final SpotifyApi? spotifyApi;

  @override
  Widget build(BuildContext context) {
    final spotifyView = spotify == null
        ? const Center(child: Text('Spotify is not available'))
        : _SpotifyTab(
            controller: controller,
            group: group,
            auth: spotify!,
            api: spotifyApi,
          );
    final title = Text('Play on ${group.label}');
    if (!controller.isSonos(group)) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: SpeakerMusic(
          controller: controller,
          group: () => group,
          otherwise: const SizedBox.shrink(),
        ),
      );
    }
    final fav = controller.showFavorites;
    final phone = controller.phoneAudio.supported;
    return DefaultTabController(
      length: 5 + (fav ? 1 : 0) + (phone ? 1 : 0),
      child: Scaffold(
        appBar: AppBar(
          title: title,
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              if (fav)
                const Tab(
                  icon: Icon(Icons.star_outline),
                  text: 'Sonos Favorites',
                ),
              const Tab(icon: Icon(Icons.queue_music), text: 'Spotify'),
              const Tab(icon: Icon(Icons.radio), text: 'Radio'),
              const Tab(icon: Icon(Icons.playlist_play), text: 'Playlists'),
              const Tab(
                icon: Icon(Icons.library_music_outlined),
                text: 'Library',
              ),
              const Tab(icon: Icon(Icons.record_voice_over), text: 'Say'),
              if (phone)
                const Tab(icon: Icon(Icons.phone_android), text: 'This phone'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            if (fav) FavoritesList(controller: controller, group: () => group),
            spotifyView,
            RadioSearchView(controller: controller, group: () => group),
            LibraryBrowser(
              controller: controller,
              group: () => group,
              rootId: 'SQ:',
            ),
            LibraryBrowser(
              controller: controller,
              group: () => group,
              rootId: 'A:',
            ),
            SpeakView(controller: controller, group: () => group),
            if (phone)
              PhoneAudioView(controller: controller, group: () => group),
          ],
        ),
      ),
    );
  }
}

/// Sonos Favorites, loaded when shown.
class FavoritesList extends StatefulWidget {
  const FavoritesList({
    super.key,
    required this.controller,
    required this.group,
    this.popOnSuccess = true,
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final bool popOnSuccess;

  @override
  State<FavoritesList> createState() => _FavoritesListState();
}

class _FavoritesListState extends State<FavoritesList>
    with AutomaticKeepAliveClientMixin {
  bool _loading = true;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await widget.controller.loadFavorites();
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = widget.controller;
    if (_loading && c.favorites.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (c.favorites.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No Sonos Favorites yet.\n'
            'Add playlists or radio stations to your favorites in the Sonos app.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        children: [
          for (final f in c.favorites)
            FavoriteTile(
              controller: c,
              group: widget.group,
              favorite: f,
              popOnSuccess: widget.popOnSuccess,
            ),
        ],
      ),
    );
  }
}

enum _SpotifyView { search, playlists, albums }

class _SpotifyTab extends StatefulWidget {
  const _SpotifyTab({
    required this.controller,
    required this.group,
    required this.auth,
    this.api,
  });
  final SonosController controller;
  final SonosGroup group;
  final SpotifyAuth auth;
  final SpotifyApi? api;

  @override
  State<_SpotifyTab> createState() => _SpotifyTabState();
}

class _SpotifyTabState extends State<_SpotifyTab>
    with AutomaticKeepAliveClientMixin {
  late final SpotifyApi _api = widget.api ?? SpotifyApi(widget.auth);
  late final SpotifyLibrary _library = SpotifyLibrary(_api);
  _SpotifyView _view = _SpotifyView.search;

  @override
  bool get wantKeepAlive => true;

  SonosGroup _group() => widget.group;

  @override
  void initState() {
    super.initState();
    if (widget.auth.loggedIn) _library.load();
  }

  @override
  void dispose() {
    _library.dispose();
    super.dispose();
  }

  Future<void> _logout() async {
    await widget.auth.logout();
    _library.clear();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.auth, _library]),
      builder: (context, _) => Column(
        children: [
          SpotifyLinkRow(
            controller: widget.controller,
            group: _group,
            popOnSuccess: true,
          ),
          Expanded(
            child: widget.auth.loggedIn
                ? _loggedIn(context)
                : SpotifyConnectPrompt(
                    auth: widget.auth,
                    message: 'Connect Spotify to search and see your playlists and albums.',
                    onConnected: _library.load,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _loggedIn(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<_SpotifyView>(
                  segments: const [
                    ButtonSegment(
                      value: _SpotifyView.search,
                      icon: Icon(Icons.search),
                      label: Text('Search'),
                    ),
                    ButtonSegment(
                      value: _SpotifyView.playlists,
                      label: Text('Playlists'),
                    ),
                    ButtonSegment(
                      value: _SpotifyView.albums,
                      label: Text('Albums'),
                    ),
                  ],
                  selected: {_view},
                  onSelectionChanged: (s) => setState(() => _view = s.first),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Spotify account',
                icon: const Icon(Icons.account_circle_outlined),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    enabled: false,
                    child: Text(_library.name ?? 'Spotify'),
                  ),
                  const PopupMenuItem(value: 'reload', child: Text('Reload')),
                  const PopupMenuItem(
                    value: 'logout',
                    child: Text('Disconnect Spotify'),
                  ),
                ],
                onSelected: (v) => v == 'logout' ? _logout() : _library.load(),
              ),
            ],
          ),
        ),
        Expanded(
          child: _view == _SpotifyView.search
              ? SpotifySearchView(
                  controller: widget.controller,
                  group: _group,
                  api: _api,
                  popOnSuccess: true,
                )
              : SpotifyLibraryList(
                  controller: widget.controller,
                  group: _group,
                  library: _library,
                  albums: _view == _SpotifyView.albums,
                  popOnSuccess: true,
                ),
        ),
      ],
    );
  }
}

/// The user's playlists or albums with a filter field.
class SpotifyLibraryList extends StatefulWidget {
  const SpotifyLibraryList({
    super.key,
    required this.controller,
    required this.group,
    required this.library,
    required this.albums,
    this.popOnSuccess = false,
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final SpotifyLibrary library;
  final bool albums;
  final bool popOnSuccess;

  @override
  State<SpotifyLibraryList> createState() => _SpotifyLibraryListState();
}

class _SpotifyLibraryListState extends State<SpotifyLibraryList> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lib = widget.library;
    return ListenableBuilder(
      listenable: lib,
      builder: (context, _) {
        final all = (widget.albums ? lib.albums : lib.playlists) ?? const [];
        final q = _filter.toLowerCase();
        final items = q.isEmpty
            ? all
            : all
                  .where(
                    (i) =>
                        i.name.toLowerCase().contains(q) ||
                        i.subtitle.toLowerCase().contains(q),
                  )
                  .toList();
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.filter_list),
                  hintText: 'Filter',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _filter = v),
              ),
            ),
            if (lib.error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  lib.error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            Expanded(
              child: lib.loading && all.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: lib.load,
                      child: ListView(
                        children: [
                          if (items.isEmpty && !lib.loading)
                            const Padding(
                              padding: EdgeInsets.all(24),
                              child: Center(child: Text('Nothing here')),
                            ),
                          for (final item in items)
                            SpotifyItemTile(
                              controller: widget.controller,
                              group: widget.group,
                              item: item,
                              popOnSuccess: widget.popOnSuccess,
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}
