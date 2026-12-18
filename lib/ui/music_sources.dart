import 'package:material_ui/material_ui.dart';

import '../sonos/models.dart';
import '../sonos/sonos_controller.dart';
import '../spotify/spotify_api.dart';
import '../spotify/spotify_auth.dart';
import 'music_page.dart';
import 'more_sources.dart';
import 'music_widgets.dart';
import 'player_music.dart';

/// Spotify API client plus the user's library, kept in step with the login.
class SpotifySession {
  SpotifySession(this.auth, {SpotifyApi? api}) : api = api ?? SpotifyApi(auth) {
    library = SpotifyLibrary(this.api);
    auth.addListener(_onAuth);
    _onAuth();
  }
  final SpotifyAuth auth;
  final SpotifyApi api;
  late final SpotifyLibrary library;
  bool _wasLoggedIn = false;

  void _onAuth() {
    final on = auth.loggedIn;
    if (on && !_wasLoggedIn) library.load();
    if (!on && _wasLoggedIn) library.clear();
    _wasLoggedIn = on;
  }

  void dispose() {
    auth.removeListener(_onAuth);
    library.dispose();
  }
}

enum MusicSource {
  favorites,
  playlists,
  albums,
  search,
  link,
  radio,
  sonosPlaylists,
  library,
  say,
  phone,
}

extension on MusicSource {
  String get label => switch (this) {
    MusicSource.favorites => 'Sonos Favorites',
    MusicSource.playlists => 'Spotify playlists',
    MusicSource.albums => 'Spotify albums',
    MusicSource.search => 'Search Spotify',
    MusicSource.link => 'Play a Spotify link',
    MusicSource.radio => 'Internet radio',
    MusicSource.say => 'Say a message',
    MusicSource.sonosPlaylists => 'Sonos playlists',
    MusicSource.library => 'Music library',
    MusicSource.phone => 'This phone',
  };
  IconData get icon => switch (this) {
    MusicSource.favorites => Icons.star_outline,
    MusicSource.playlists => Icons.queue_music,
    MusicSource.albums => Icons.album_outlined,
    MusicSource.search => Icons.search,
    MusicSource.link => Icons.link,
    MusicSource.radio => Icons.radio,
    MusicSource.say => Icons.record_voice_over,
    MusicSource.sonosPlaylists => Icons.playlist_play,
    MusicSource.library => Icons.library_music_outlined,
    MusicSource.phone => Icons.phone_android,
  };
}

/// A list of music sources that opens each one in place, with a back row.
/// Used by Classic's music pane and S2's Browse tab.
class MusicSources extends StatefulWidget {
  const MusicSources({
    super.key,
    required this.controller,
    required this.group,
    required this.session,
    this.header,
    this.uppercase = false,
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final SpotifySession? session;

  /// Title shown above the source list, e.g. "SELECT A MUSIC SOURCE".
  final String? header;
  final bool uppercase;

  @override
  State<MusicSources> createState() => _MusicSourcesState();
}

class _MusicSourcesState extends State<MusicSources> {
  MusicSource? _open;

  String _t(String s) => widget.uppercase ? s.toUpperCase() : s;

  @override
  Widget build(BuildContext context) => SpeakerMusic(
    controller: widget.controller,
    group: widget.group,
    otherwise: Builder(builder: _sources),
  );

  Widget _sources(BuildContext context) {
    final theme = Theme.of(context);
    final open = _open;
    if (open == null) {
      return ListView(
        children: [
          if (widget.header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                _t(widget.header!),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  letterSpacing: widget.uppercase ? 1.2 : null,
                ),
              ),
            ),
          for (final s in MusicSource.values)
            if (switch (s) {
              MusicSource.favorites => widget.controller.showFavorites,
              MusicSource.link => widget.controller.showLinkPaste,
              MusicSource.phone => widget.controller.phoneAudio.supported,
              MusicSource.radio ||
              MusicSource.say ||
              MusicSource.sonosPlaylists ||
              MusicSource.library => true,
              _ => widget.session != null,
            })
              ListTile(
                leading: Icon(s.icon),
                title: Text(s.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => _open = s),
              ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: theme.colorScheme.surfaceContainerHigh,
          child: InkWell(
            onTap: () => setState(() => _open = null),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Row(
                children: [
                  const Icon(Icons.chevron_left),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      _t(open.label),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        letterSpacing: widget.uppercase ? 1.2 : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(child: _content(open)),
      ],
    );
  }

  Widget _content(MusicSource s) {
    final c = widget.controller;
    final session = widget.session;
    if (s == MusicSource.favorites) {
      return FavoritesList(
        controller: c,
        group: widget.group,
        popOnSuccess: false,
      );
    }
    switch (s) {
      case MusicSource.say:
        return SpeakView(controller: c, group: widget.group);
      case MusicSource.phone:
        return PhoneAudioView(controller: c, group: widget.group);
      case MusicSource.radio:
        return RadioSearchView(controller: c, group: widget.group);
      case MusicSource.sonosPlaylists:
        return LibraryBrowser(
          controller: c,
          group: widget.group,
          rootId: 'SQ:',
        );
      case MusicSource.library:
        return LibraryBrowser(controller: c, group: widget.group, rootId: 'A:');
      default:
    }
    if (session == null) return const SizedBox.shrink();
    if (s == MusicSource.link) {
      return Align(
        alignment: Alignment.topCenter,
        child: SpotifyLinkRow(controller: c, group: widget.group),
      );
    }
    return ListenableBuilder(
      listenable: session.auth,
      builder: (context, _) {
        if (!session.auth.loggedIn) {
          return SpotifyConnectPrompt(
            auth: session.auth,
            message: 'Connect Spotify to search and see your music.',
          );
        }
        return switch (s) {
          MusicSource.search => SpotifySearchView(
            controller: c,
            group: widget.group,
            api: session.api,
          ),
          _ => SpotifyLibraryList(
            controller: c,
            group: widget.group,
            library: session.library,
            albums: s == MusicSource.albums,
          ),
        };
      },
    );
  }
}
