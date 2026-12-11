import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../sonos/models.dart';
import '../sonos/music.dart';
import '../sonos/sonos_controller.dart';
import '../spotify/spotify_api.dart';
import '../spotify/spotify_auth.dart';
import '../spotify/spotify_links.dart';

/// Starts playback and reports how it went in a snackbar. With [popOnSuccess]
/// the current page closes once the music plays.
Future<void> playAndReport(
  BuildContext context,
  SonosController controller,
  String title,
  Future<bool> Function() play, {
  bool popOnSuccess = false,
}) async {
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
    if (popOnSuccess && navigator.canPop()) navigator.pop();
  } else {
    messenger.showSnackBar(
      SnackBar(content: Text(controller.error ?? 'Could not play $title')),
    );
  }
}

/// Album art with an icon placeholder.
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    this.url,
    required this.icon,
    this.size = 48,
    this.radius = 6,
  });
  final String? url;
  final IconData icon;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      color: scheme.surfaceContainerHighest,
      child: Icon(icon, color: scheme.onSurfaceVariant, size: size * 0.45),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: url == null
            ? placeholder
            : Image.network(
                url!,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

IconData spotifyIcon(String type) => switch (type) {
  'album' => Icons.album,
  'track' => Icons.music_note,
  'artist' => Icons.person,
  _ => Icons.queue_music,
};

IconData favoriteIcon(SonosFavorite f) =>
    f.isContainer ? Icons.queue_music : Icons.radio;

/// The user's Spotify playlists and albums, loaded once and shared by every
/// screen that shows them.
class SpotifyLibrary extends ChangeNotifier {
  SpotifyLibrary(this.api);
  final SpotifyApi api;

  List<SpotifyItem>? playlists;
  List<SpotifyItem>? albums;
  String? name;
  String? error;
  bool loading = false;

  bool get loaded => playlists != null;

  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final r = await Future.wait([
        api.playlists(),
        api.albums(),
        api.displayName(),
        api.recentPlaylistIds(),
      ]);
      playlists = recentFirst(r[0] as List<SpotifyItem>, r[3] as List<String>);
      albums = r[1] as List<SpotifyItem>;
      name = r[2] as String?;
    } catch (e) {
      error = 'Could not load your library: $e';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  void clear() {
    playlists = null;
    albums = null;
    name = null;
    error = null;
    notifyListeners();
  }
}

/// A playlist, album or song row that plays on [group] when tapped.
class SpotifyItemTile extends StatelessWidget {
  const SpotifyItemTile({
    super.key,
    required this.controller,
    required this.group,
    required this.item,
    this.popOnSuccess = false,
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final SpotifyItem item;
  final bool popOnSuccess;

  @override
  Widget build(BuildContext context) {
    final isTrack = item.ref.type == 'track';
    return ListTile(
      leading: CoverArt(url: item.imageUrl, icon: spotifyIcon(item.ref.type)),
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
              onPressed: () => playAndReport(
                context,
                controller,
                item.name,
                () => controller.playSpotify(group(), item.ref, shuffle: true),
                popOnSuccess: popOnSuccess,
              ),
            ),
      onTap: () => playAndReport(
        context,
        controller,
        item.name,
        () => controller.playSpotify(group(), item.ref),
        popOnSuccess: popOnSuccess,
      ),
    );
  }
}

/// A Sonos Favorite row that plays on [group] when tapped.
class FavoriteTile extends StatelessWidget {
  const FavoriteTile({
    super.key,
    required this.controller,
    required this.group,
    required this.favorite,
    this.popOnSuccess = false,
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final SonosFavorite favorite;
  final bool popOnSuccess;

  @override
  Widget build(BuildContext context) {
    final f = favorite;
    return ListTile(
      leading: CoverArt(url: f.artUrl, icon: favoriteIcon(f)),
      title: Text(f.title),
      subtitle: Text(f.description),
      trailing: f.isContainer
          ? IconButton(
              tooltip: 'Shuffle',
              icon: const Icon(Icons.shuffle),
              onPressed: () => playAndReport(
                context,
                controller,
                f.title,
                () => controller.playFavorite(group(), f, shuffle: true),
                popOnSuccess: popOnSuccess,
              ),
            )
          : null,
      onTap: () => playAndReport(
        context,
        controller,
        f.title,
        () => controller.playFavorite(group(), f),
        popOnSuccess: popOnSuccess,
      ),
    );
  }
}

/// "Connect Spotify" call to action, shown when not logged in.
class SpotifyConnectPrompt extends StatelessWidget {
  const SpotifyConnectPrompt({
    super.key,
    required this.auth,
    required this.message,
    this.onConnected,
  });
  final SpotifyAuth auth;
  final String message;
  final VoidCallback? onConnected;

  Future<void> _login() async {
    if (await auth.login()) onConnected?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) => Center(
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
                  message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'Your speakers play the music with the Spotify account that '
                  'is linked in the Sonos app.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 20),
                if (!auth.hasClientId)
                  Text(
                    'Spotify login needs your own free Client ID. Add it in '
                    'Settings → Spotify.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  )
                else
                  FilledButton.icon(
                    onPressed: auth.loggingIn ? null : _login,
                    icon: auth.loggingIn
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.login),
                    label: Text(
                      auth.loggingIn
                          ? 'Waiting for Spotify…'
                          : 'Connect Spotify',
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
      ),
    );
  }
}

/// Search field plus results. Songs, albums and playlists play on [group];
/// an artist opens a page with their music.
class SpotifySearchView extends StatefulWidget {
  const SpotifySearchView({
    super.key,
    required this.controller,
    required this.group,
    required this.api,
    this.popOnSuccess = false,
    this.autofocus = false,
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final SpotifyApi api;
  final bool popOnSuccess;
  final bool autofocus;

  @override
  State<SpotifySearchView> createState() => _SpotifySearchViewState();
}

class _SpotifySearchViewState extends State<SpotifySearchView> {
  final _text = TextEditingController();
  Timer? _debounce;
  int _seq = 0;
  List<SpotifyItem>? _results;
  bool _searching = false;
  String? _error;

  /// The artist whose page is open, and their music once loaded.
  SpotifyItem? _artist;
  List<SpotifyItem>? _artistMusic;
  bool _allArtists = false;

  /// Artists shown before "More artists", so the songs stay in sight.
  static const _fewArtists = 3;

  Future<void> _openArtist(SpotifyItem artist) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _artist = artist;
      _artistMusic = null;
      _error = null;
    });
    try {
      final music = await widget.api.artistMusic(artist);
      if (mounted && _artist == artist) setState(() => _artistMusic = music);
    } catch (e) {
      if (mounted && _artist == artist) {
        setState(() {
          _artistMusic = const [];
          _error = 'Could not open ${artist.name}: $e';
        });
      }
    }
  }

  void _closeArtist() => setState(() {
    _artist = _artistMusic = null;
    _error = null;
  });

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    setState(() {}); // show or hide the clear button
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(q));
  }

  Future<void> _search(String q) async {
    _debounce?.cancel();
    final query = q.trim();
    final seq = ++_seq;
    _artist = _artistMusic = null;
    _allArtists = false;
    if (query.isEmpty) {
      setState(() {
        _results = null;
        _searching = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final r = await widget.api.search(query);
      if (!mounted || seq != _seq) return;
      setState(() => _results = r);
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() => _error = 'Search failed: $e');
    } finally {
      if (mounted && seq == _seq) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final artist = _artist;
    final found = artist == null ? _results : _artistMusic;
    final artists = [...?found?.where((i) => i.ref.type == 'artist')];
    final hidden = _allArtists ? 0 : artists.length - _fewArtists;
    final results = hidden <= 0
        ? found
        : [...artists.take(_fewArtists), ...found!.skip(artists.length)];
    String section(String type) => switch (type) {
      'artist' => 'Artists',
      'track' => 'Songs',
      'album' => artist == null ? 'Albums' : 'Albums and singles',
      _ => 'Playlists',
    };
    final view = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            controller: _text,
            autofocus: widget.autofocus,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Search songs, artists, albums and playlists',
              isDense: true,
              border: const OutlineInputBorder(),
              suffixIcon: _text.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _text.clear();
                        _search('');
                      },
                    ),
            ),
            onChanged: _onChanged,
            onSubmitted: _search,
          ),
        ),
        if (_searching) const LinearProgressIndicator(minHeight: 2),
        if (artist != null)
          ListTile(
            dense: true,
            leading: const Icon(Icons.arrow_back),
            title: Text(artist.name, style: theme.textTheme.titleMedium),
            onTap: _closeArtist,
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
          child: results == null && artist != null
              ? const Center(child: CircularProgressIndicator())
              : results == null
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
              ? Center(child: Text(_error == null ? 'No results' : ''))
              : ListView(
                  // Coming back from an artist keeps the place in the list.
                  key: PageStorageKey('spotify:$_seq:${artist?.ref.id}'),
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
                      if (item.ref.type == 'artist')
                        ListTile(
                          leading: CoverArt(
                            url: item.imageUrl,
                            icon: spotifyIcon('artist'),
                            radius: 24,
                          ),
                          title: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _openArtist(item),
                        )
                      else
                        SpotifyItemTile(
                          controller: widget.controller,
                          group: widget.group,
                          item: item,
                          popOnSuccess: widget.popOnSuccess,
                        ),
                      if (hidden > 0 && i == _fewArtists - 1)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            onPressed: () => setState(() => _allArtists = true),
                            child: Text('$hidden more artists'),
                          ),
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
    return PopScope(
      canPop: artist == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeArtist();
      },
      child: view,
    );
  }
}

/// Paste a Spotify link (playlist, album or song) and play it; works without
/// connecting Spotify.
class SpotifyLinkRow extends StatefulWidget {
  const SpotifyLinkRow({
    super.key,
    required this.controller,
    required this.group,
    this.popOnSuccess = false,
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final bool popOnSuccess;

  @override
  State<SpotifyLinkRow> createState() => _SpotifyLinkRowState();
}

class _SpotifyLinkRowState extends State<SpotifyLinkRow> {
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
    await playAndReport(
      context,
      widget.controller,
      'Spotify ${spotifyTypeLabel(ref.type)}',
      () => widget.controller.playSpotify(widget.group(), ref),
      popOnSuccess: widget.popOnSuccess,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.controller.showLinkPaste) return const SizedBox.shrink();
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
