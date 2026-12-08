import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../sonos/models.dart';
import '../sonos/sonos_controller.dart';
import '../spotify/spotify_api.dart';
import '../spotify/spotify_auth.dart';
import '../spotify/spotify_links.dart';

/// Pick something to play on [group]: Sonos Favorites or the user's Spotify
/// playlists and albums.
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
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text('Play on ${group.label}'),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.star_outline), text: 'Sonos Favorites'),
              Tab(icon: Icon(Icons.queue_music), text: 'Spotify'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _FavoritesTab(controller: controller, group: group),
            spotify == null
                ? const Center(child: Text('Spotify is not available'))
                : _SpotifyTab(
                    controller: controller,
                    group: group,
                    auth: spotify!,
                    api: spotifyApi,
                  ),
          ],
        ),
      ),
    );
  }
}

/// Starts playback, then closes the page or shows what went wrong.
Future<void> _play(
  BuildContext context,
  SonosController controller,
  String title,
  Future<bool> Function() play,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  messenger.showSnackBar(
    SnackBar(
      content: Text('Starting $title…'),
      duration: const Duration(seconds: 2),
    ),
  );
  final ok = await play();
  messenger.hideCurrentSnackBar();
  if (ok) {
    messenger.showSnackBar(SnackBar(content: Text('Playing $title')));
    if (navigator.canPop()) navigator.pop();
  } else {
    messenger.showSnackBar(
      SnackBar(content: Text(controller.error ?? 'Could not play $title')),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({this.url, required this.icon});
  final String? url;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      color: scheme.surfaceContainerHighest,
      child: Icon(icon, color: scheme.onSurfaceVariant),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox.square(
        dimension: 48,
        child: url == null
            ? placeholder
            : Image.network(
                url!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

// ---------------- Sonos Favorites ----------------

class _FavoritesTab extends StatefulWidget {
  const _FavoritesTab({required this.controller, required this.group});
  final SonosController controller;
  final SonosGroup group;

  @override
  State<_FavoritesTab> createState() => _FavoritesTabState();
}

class _FavoritesTabState extends State<_FavoritesTab>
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
            ListTile(
              leading: _Cover(
                url: f.artUrl,
                icon: f.isContainer ? Icons.queue_music : Icons.radio,
              ),
              title: Text(f.title),
              subtitle: Text(f.description),
              trailing: f.isContainer
                  ? IconButton(
                      tooltip: 'Shuffle',
                      icon: const Icon(Icons.shuffle),
                      onPressed: () => _play(
                        context,
                        c,
                        f.title,
                        () => c.playFavorite(widget.group, f, shuffle: true),
                      ),
                    )
                  : null,
              onTap: () => _play(
                context,
                c,
                f.title,
                () => c.playFavorite(widget.group, f),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------- Spotify ----------------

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
  List<SpotifyItem>? _playlists;
  List<SpotifyItem>? _albums;
  String? _name;
  String? _error;
  bool _loading = false;
  _SpotifyView _view = _SpotifyView.search;
  String _filter = '';

  // Search
  final _searchText = TextEditingController();
  Timer? _debounce;
  int _searchSeq = 0;
  List<SpotifyItem>? _results;
  bool _searching = false;
  String? _searchError;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchText.dispose();
    super.dispose();
  }

  void _onQueryChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(q));
  }

  Future<void> _search(String q) async {
    _debounce?.cancel();
    final query = q.trim();
    final seq = ++_searchSeq;
    if (query.isEmpty) {
      setState(() {
        _results = null;
        _searching = false;
        _searchError = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final r = await _api.search(query);
      if (!mounted || seq != _searchSeq) return;
      setState(() => _results = r);
    } catch (e) {
      if (!mounted || seq != _searchSeq) return;
      setState(() => _searchError = 'Search failed: $e');
    } finally {
      if (mounted && seq == _searchSeq) setState(() => _searching = false);
    }
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    if (widget.auth.loggedIn) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await Future.wait([
        _api.playlists(),
        _api.albums(),
        _api.displayName(),
      ]);
      if (!mounted) return;
      setState(() {
        _playlists = r[0] as List<SpotifyItem>;
        _albums = r[1] as List<SpotifyItem>;
        _name = r[2] as String?;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load your library: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _login() async {
    if (await widget.auth.login()) await _load();
  }

  Future<void> _logout() async {
    await widget.auth.logout();
    setState(() {
      _playlists = null;
      _albums = null;
      _name = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: widget.auth,
      builder: (context, _) => Column(
        children: [
          _LinkRow(controller: widget.controller, group: widget.group),
          Expanded(
            child: widget.auth.loggedIn ? _library(context) : _connect(context),
          ),
        ],
      ),
    );
  }

  Widget _connect(BuildContext context) {
    final theme = Theme.of(context);
    final auth = widget.auth;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.queue_music, size: 56),
              const SizedBox(height: 12),
              Text(
                'Connect Spotify to see your playlists and albums.',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Your speakers play the music with the Spotify account that is '
                'linked in the Sonos app.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: auth.loggingIn ? null : _login,
                icon: auth.loggingIn
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login),
                label: Text(
                  auth.loggingIn ? 'Waiting for Spotify…' : 'Connect Spotify',
                ),
              ),
              if (auth.loggingIn)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Log in in your browser, then come back here.'),
                ),
              if (auth.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    auth.error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _library(BuildContext context) {
    final theme = Theme.of(context);
    final all =
        (_view == _SpotifyView.playlists ? _playlists : _albums) ?? const [];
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
                    child: Text(_name ?? 'Spotify'),
                  ),
                  const PopupMenuItem(value: 'reload', child: Text('Reload')),
                  const PopupMenuItem(
                    value: 'logout',
                    child: Text('Disconnect Spotify'),
                  ),
                ],
                onSelected: (v) => v == 'logout' ? _logout() : _load(),
              ),
            ],
          ),
        ),
        if (_view == _SpotifyView.search)
          ..._searchView(context)
        else ...[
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
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          Expanded(
            child: _loading && all.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      children: [
                        if (items.isEmpty && !_loading)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: Text('Nothing here')),
                          ),
                        for (final item in items) _tile(context, item),
                      ],
                    ),
                  ),
          ),
        ],
      ],
    );
  }

  List<Widget> _searchView(BuildContext context) {
    final theme = Theme.of(context);
    final results = _results;
    String section(String type) => switch (type) {
      'track' => 'Songs',
      'album' => 'Albums',
      _ => 'Playlists',
    };
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: TextField(
          controller: _searchText,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'Search songs, albums and playlists',
            isDense: true,
            border: const OutlineInputBorder(),
            suffixIcon: _searchText.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _searchText.clear();
                      _search('');
                    },
                  ),
          ),
          onChanged: _onQueryChanged,
          onSubmitted: _search,
        ),
      ),
      if (_searching) const LinearProgressIndicator(minHeight: 2),
      if (_searchError != null)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            _searchError!,
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ),
      Expanded(
        child: results == null
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Search Spotify for anything to play',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : results.isEmpty
            ? const Center(child: Text('No results'))
            : ListView(
                children: [
                  for (final (i, item) in results.indexed) ...[
                    if (i == 0 || results[i - 1].ref.type != item.ref.type)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Text(
                          section(item.ref.type),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    _tile(context, item),
                  ],
                ],
              ),
      ),
    ];
  }

  Widget _tile(BuildContext context, SpotifyItem item) {
    final isTrack = item.ref.type == 'track';
    return ListTile(
      leading: _Cover(
        url: item.imageUrl,
        icon: switch (item.ref.type) {
          'album' => Icons.album,
          'track' => Icons.music_note,
          _ => Icons.queue_music,
        },
      ),
      title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        item.subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: isTrack
          ? null
          : IconButton(
              tooltip: 'Shuffle',
              icon: const Icon(Icons.shuffle),
              onPressed: () => _play(
                context,
                widget.controller,
                item.name,
                () => widget.controller.playSpotify(
                  widget.group,
                  item.ref,
                  shuffle: true,
                ),
              ),
            ),
      onTap: () => _play(
        context,
        widget.controller,
        item.name,
        () => widget.controller.playSpotify(widget.group, item.ref),
      ),
    );
  }
}

/// Paste a Spotify link (playlist, album or song) and play it; works without
/// connecting Spotify.
class _LinkRow extends StatefulWidget {
  const _LinkRow({required this.controller, required this.group});
  final SonosController controller;
  final SonosGroup group;

  @override
  State<_LinkRow> createState() => _LinkRowState();
}

class _LinkRowState extends State<_LinkRow> {
  final _text = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) _text.text = data!.text!.trim();
  }

  Future<void> _playLink() async {
    setState(() => _busy = true);
    final ref = await resolveSpotifyLink(_text.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ref == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Paste a Spotify playlist, album or song link'),
        ),
      );
      return;
    }
    await _play(
      context,
      widget.controller,
      'Spotify ${spotifyTypeLabel(ref.type)}',
      () => widget.controller.playSpotify(widget.group, ref),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _text,
              decoration: InputDecoration(
                hintText: 'Paste a Spotify link',
                isDense: true,
                prefixIcon: const Icon(Icons.link),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: 'Paste',
                  icon: const Icon(Icons.content_paste),
                  onPressed: _paste,
                ),
              ),
              onSubmitted: (_) => _playLink(),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: 'Play link',
            onPressed: _busy ? null : _playLink,
            icon: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.play_arrow),
          ),
        ],
      ),
    );
  }
}
