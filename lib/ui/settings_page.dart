import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../settings/app_settings.dart';
import '../sonos/sonos_controller.dart';
import '../spotify/spotify_auth.dart';
import 'app_version.dart';
import 'compat_report_page.dart';
import 'themes.dart';
import '../update/app_updater.dart';
import '../update/update_flow.dart';

const _desktopRedirect = 'http://127.0.0.1:43821/callback';
const _mobileRedirect = 'sonso://callback';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.settings,
    this.spotify,
    this.controller,
  });
  final AppSettings settings;

  /// For the compatibility report; without it that entry is hidden.
  final SonosController? controller;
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
            _ColourPicker(
              title: 'Accent colour',
              value: settings.accentColor,
              onChanged: settings.setAccentColor,
              palette: const [
                0xFF1ED760,
                0xFF2E7D6B,
                0xFF3B82F6,
                0xFF8C7BFF,
                0xFFEC4899,
                0xFFEF4444,
                0xFFF97316,
                0xFFF2A33A,
                0xFFEAB308,
                0xFFE6E6E6,
              ],
            ),
            _ColourPicker(
              title: 'Background colour',
              value: settings.backgroundColor,
              onChanged: settings.setBackgroundColor,
              palette: const [
                0xFF000000,
                0xFF121212,
                0xFF2B2B2B,
                0xFF1B2230,
                0xFF14231C,
                0xFF2A1A2E,
                0xFFF3EFE8,
                0xFFFFFFFF,
              ],
            ),
            if (Platform.isAndroid) ...[
              const Divider(height: 32),
              const _Header('Phone'),
              SwitchListTile(
                secondary: const Icon(Icons.volume_up_outlined),
                title: const Text('Volume buttons control the speakers'),
                subtitle: const Text(
                  'While Sonso is open, the side buttons change the volume of '
                  'the selected room instead of the phone. With the notification '
                  'on, also from the lock screen.',
                ),
                value: settings.volumeKeys,
                onChanged: settings.setVolumeKeys,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.notifications_outlined),
                title: const Text('Controls in notification'),
                subtitle: const Text(
                  'Play, pause and skip from the notification and the lock '
                  'screen, also with Sonso closed. Sonos speakers only.',
                ),
                value: settings.mediaControls,
                onChanged: settings.setMediaControls,
              ),
            ],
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
            SwitchListTile(
              secondary: const Icon(Icons.link),
              title: const Text('Show “paste a Spotify link”'),
              subtitle: const Text(
                'A field to play a copied Spotify playlist, album or song link.',
              ),
              value: settings.showLinkPaste,
              onChanged: settings.setShowLinkPaste,
            ),
            const Divider(height: 32),
            const _Header('Spotify'),
            if (spotify != null)
              _SpotifySettings(settings: settings, spotify: spotify!),
            const Divider(height: 32),
            const _Header('About'),
            if (controller != null)
              ListTile(
                leading: const Icon(Icons.fact_check_outlined),
                title: const Text('Compatibility report'),
                subtitle: const Text(
                  'Check how well your speakers work with Sonso',
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CompatReportPage(controller: controller!),
                  ),
                ),
              ),
            if (canSelfUpdate)
              ListTile(
                leading: const Icon(Icons.system_update_alt),
                title: const Text('Check for updates'),
                subtitle: const Text('Download and install a newer Sonso'),
                onTap: () => runUpdateCheck(
                  () => context,
                  ScaffoldMessenger.maybeOf(context),
                  manual: true,
                ),
              ),
            const ListTile(
              leading: Icon(Icons.verified_outlined),
              title: Text('Version'),
              subtitle: AppVersionText(),
            ),
            ListTile(
              leading: const Icon(Icons.public),
              title: const Text('Website'),
              subtitle: const Text('sonso.app'),
              onTap: () => launchUrl(
                Uri.parse('https://sonso.app'),
                mode: LaunchMode.externalApplication,
              ),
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

/// A row of colour dots: the theme's own, a palette, and "custom" (hex).
class _ColourPicker extends StatelessWidget {
  const _ColourPicker({
    required this.title,
    required this.value,
    required this.onChanged,
    required this.palette,
  });
  final String title;
  final int? value;
  final void Function(int?) onChanged;
  final List<int> palette;

  Future<void> _custom(BuildContext context) async {
    final field = TextEditingController(
      text: value == null
          ? ''
          : '#${(value! & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
    );
    final hex = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: field,
          autofocus: true,
          decoration: const InputDecoration(hintText: '#RRGGBB'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, field.text),
            child: const Text('Use'),
          ),
        ],
      ),
    );
    field.dispose();
    final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(hex?.trim() ?? '');
    if (m != null) onChanged(0xFF000000 | int.parse(m.group(1)!, radix: 16));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget dot({
      required Widget child,
      required String tip,
      required VoidCallback onTap,
      required bool selected,
      Color? color,
    }) => Tooltip(
      message: tip,
      child: InkResponse(
        onTap: onTap,
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 3 : 1,
            ),
          ),
          child: child,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              dot(
                tip: 'Theme default',
                selected: value == null,
                onTap: () => onChanged(null),
                child: const Icon(Icons.format_color_reset, size: 18),
              ),
              for (final c in palette)
                dot(
                  tip: '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
                  selected: value == c,
                  color: Color(c),
                  onTap: () => onChanged(c),
                  child: const SizedBox.shrink(),
                ),
              dot(
                tip: 'Custom colour',
                selected: value != null && !palette.contains(value),
                color: value != null && !palette.contains(value)
                    ? Color(value!)
                    : null,
                onTap: () => _custom(context),
                child: const Icon(Icons.edit, size: 16),
              ),
            ],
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
          : themeInfo[settings.theme]!.darkByDefault
          ? const Text('This theme is dark unless you pick Light')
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
    if (v == null || v.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Spotify app removed')));
      return;
    }
    final connect = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Client ID saved'),
        content: const Text('Connect to Spotify now?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Connect'),
          ),
        ],
      ),
    );
    if (connect == true) await widget.spotify.login();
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
              auth.hasClientId
                  ? 'Using your own Spotify app'
                  : 'Add your own Client ID below to connect',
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
            subtitle: Text('Needed to connect Spotify', style: muted),
            childrenPadding: const EdgeInsets.only(bottom: 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Spotify only lets an app’s owner and invited accounts log in, so '
                'Sonso needs your own free app (you need Spotify Premium):',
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
                  hintText: '32 characters',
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
                  if (auth.hasClientId)
                    TextButton(
                      onPressed: () => _save(null),
                      child: const Text('Remove'),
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
