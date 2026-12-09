import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../settings/app_settings.dart';
import '../spotify/spotify_auth.dart';
import 'app_version.dart';
import 'themes.dart';

const _desktopRedirect = 'http://127.0.0.1:43821/callback';
const _mobileRedirect = 'sonso://callback';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.settings, this.spotify});
  final AppSettings settings;
  final SpotifyAuth? spotify;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: Listenable.merge([settings, ?spotify]),
        builder: (context, _) => ListView(
          children: [
            const _Header('Appearance'),
            _ThemePicker(settings: settings),
            _ModePicker(settings: settings),
            const Divider(height: 32),
            const _Header('Music'),
            SwitchListTile(
              secondary: const Icon(Icons.star_outline),
              title: const Text('Show Sonos Favorites'),
              subtitle: const Text(
                'Lists the favorites saved in the Sonos app next to Spotify.',
              ),
              value: settings.showFavorites,
              onChanged: settings.setShowFavorites,
            ),
            const Divider(height: 32),
            const _Header('Spotify'),
            if (spotify != null)
              _SpotifySettings(settings: settings, spotify: spotify!),
            const Divider(height: 32),
            const _Header('About'),
            const ListTile(
              leading: Icon(Icons.verified_outlined),
              title: Text('Version'),
              subtitle: AppVersionText(),
            ),
            ListTile(
              leading: const Icon(Icons.code),
              title: const Text('Sonso on GitHub'),
              subtitle: const Text('github.com/BANAANGA/sonso'),
              onTap: () => launchUrl(
                Uri.parse('https://github.com/BANAANGA/sonso'),
                mode: LaunchMode.externalApplication,
              ),
            ),
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Unofficial'),
              subtitle: Text('Sonso is not affiliated with Sonos or Spotify.'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );
}

class _ThemePicker extends StatelessWidget {
  const _ThemePicker({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    return RadioGroup<AppThemeId>(
      groupValue: settings.theme,
      onChanged: (v) {
        if (v != null) settings.setTheme(v);
      },
      child: Column(
        children: [
          for (final id in AppThemeId.values)
            RadioListTile<AppThemeId>(
              value: id,
              title: Text(themeInfo[id]!.name),
              subtitle: Text(
                themeInfo[id]!.description +
                    (themeInfo[id]!.darkOnly ? ' (dark only)' : ''),
              ),
              secondary: _Swatch(colors: themeInfo[id]!.swatch),
            ),
        ],
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.colors});
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    final [bg, card, accent] = colors;
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      padding: const EdgeInsets.all(7),
      child: Container(
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(5),
        ),
        alignment: Alignment.center,
        child: Container(
          width: 18,
          height: 8,
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ),
    );
  }
}

class _ModePicker extends StatelessWidget {
  const _ModePicker({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final darkOnly = themeInfo[settings.theme]!.darkOnly;
    return ListTile(
      title: const Text('Light or dark'),
      subtitle: darkOnly
          ? const Text('This theme is always dark')
          : const Text('System follows your device setting'),
      trailing: SegmentedButton<ThemeMode>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: ThemeMode.system, label: Text('System')),
          ButtonSegment(value: ThemeMode.light, label: Text('Light')),
          ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
        ],
        selected: {darkOnly ? ThemeMode.dark : settings.themeMode},
        onSelectionChanged: darkOnly
            ? null
            : (s) => settings.setThemeMode(s.first),
      ),
    );
  }
}

class _SpotifySettings extends StatefulWidget {
  const _SpotifySettings({required this.settings, required this.spotify});
  final AppSettings settings;
  final SpotifyAuth spotify;

  @override
  State<_SpotifySettings> createState() => _SpotifySettingsState();
}

class _SpotifySettingsState extends State<_SpotifySettings> {
  late final _clientId = TextEditingController(
    text: widget.settings.spotifyClientId ?? '',
  );

  @override
  void dispose() {
    _clientId.dispose();
    super.dispose();
  }

  Future<void> _save(String? value) async {
    final v = value?.trim();
    if (v != null && v.isNotEmpty && !RegExp(r'^[0-9a-f]{32}$').hasMatch(v)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('A Client ID is 32 characters: 0–9 and a–f'),
        ),
      );
      return;
    }
    await widget.settings.setSpotifyClientId(v);
    await widget.spotify.setClientId(v);
    if (v == null || v.isEmpty) _clientId.clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          v == null || v.isEmpty
              ? 'Using the built-in Spotify app'
              : 'Saved. Connect Spotify again from the Music screen.',
        ),
      ),
    );
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Copied $text')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = widget.spotify;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              auth.loggedIn ? Icons.check_circle : Icons.link_off,
              color: auth.loggedIn ? theme.colorScheme.primary : null,
            ),
            title: Text(auth.loggedIn ? 'Connected' : 'Not connected'),
            subtitle: Text(
              auth.usesOwnClientId
                  ? 'Using your own Spotify app'
                  : 'Using the built-in Spotify app',
            ),
            trailing: auth.loggedIn
                ? TextButton(
                    onPressed: auth.logout,
                    child: const Text('Disconnect'),
                  )
                : null,
          ),
          Text(
            'Playing shared or pasted Spotify links works without connecting. '
            'Connecting shows your playlists and albums.',
            style: muted,
          ),
          const SizedBox(height: 12),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Use your own Spotify Client ID'),
            subtitle: Text(
              'Needed if the built-in app doesn’t let you log in',
              style: muted,
            ),
            childrenPadding: const EdgeInsets.only(bottom: 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Spotify only lets accounts approved by an app’s owner log in. '
                'Create your own free app (you need Spotify Premium):',
                style: muted,
              ),
              const SizedBox(height: 8),
              const Text('1. Open the Spotify developer dashboard and log in.'),
              const Text('2. Create app: name “Sonso”, any description.'),
              const Text('3. Add both redirect URIs:'),
              for (final uri in [_mobileRedirect, _desktopRedirect])
                Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Row(
                    children: [
                      Flexible(
                        child: SelectableText(
                          uri,
                          style: const TextStyle(fontFamily: 'monospace'),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy',
                        icon: const Icon(Icons.copy, size: 16),
                        onPressed: () => _copy(uri),
                      ),
                    ],
                  ),
                ),
              const Text('4. Tick “Web API”, save, and copy the Client ID.'),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse('https://developer.spotify.com/dashboard'),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Open Spotify dashboard'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _clientId,
                decoration: const InputDecoration(
                  labelText: 'Client ID',
                  hintText: 'Leave empty to use the built-in app',
                  border: OutlineInputBorder(),
                ),
                autocorrect: false,
                onSubmitted: _save,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  FilledButton(
                    onPressed: () => _save(_clientId.text),
                    child: const Text('Save'),
                  ),
                  const SizedBox(width: 8),
                  if (auth.usesOwnClientId)
                    TextButton(
                      onPressed: () => _save(null),
                      child: const Text('Use built-in app'),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
