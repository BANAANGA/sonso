import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/themes.dart';

/// User preferences, saved on the device.
class AppSettings extends ChangeNotifier {
  AppThemeId theme = AppThemeId.standard;
  ThemeMode themeMode = ThemeMode.system;

  /// The user's own Spotify Client ID; null means the built-in one.
  String? spotifyClientId;

  /// Show Sonos Favorites next to Spotify. Off by default.
  bool showFavorites = false;

  /// Show the "paste a Spotify link" field. Off by default.
  bool showLinkPaste = false;

  /// Colour overrides (ARGB), or null for the theme's own.
  int? accentColor;
  int? backgroundColor;

  /// Android: the phone's volume buttons change the speakers' volume.
  bool volumeKeys = true;

  /// Android: playback controls in the notification and on the lock screen.
  bool mediaControls = true;

  static const _mediaControlsKey = 'media_controls';
  static const _volumeKeysKey = 'volume_keys';
  static const _linkKey = 'show_link_paste';
  static const _accentKey = 'accent_color';
  static const _backgroundKey = 'background_color';
  static const _favoritesKey = 'show_sonos_favorites';
  static const _themeKey = 'theme';
  static const _modeKey = 'theme_mode';
  static const _clientIdKey = 'spotify_client_id';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    theme =
        AppThemeId.values.asNameMap()[p.getString(_themeKey)] ??
        AppThemeId.standard;
    themeMode =
        ThemeMode.values.asNameMap()[p.getString(_modeKey)] ?? ThemeMode.system;
    spotifyClientId = p.getString(_clientIdKey);
    showFavorites = p.getBool(_favoritesKey) ?? false;
    showLinkPaste = p.getBool(_linkKey) ?? false;
    volumeKeys = p.getBool(_volumeKeysKey) ?? true;
    mediaControls = p.getBool(_mediaControlsKey) ?? true;
    accentColor = p.getInt(_accentKey);
    backgroundColor = p.getInt(_backgroundKey);
    notifyListeners();
  }

  Future<void> setVolumeKeys(bool value) async {
    volumeKeys = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool(
      _volumeKeysKey,
      value,
    );
  }

  Future<void> setMediaControls(bool value) async {
    mediaControls = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool(
      _mediaControlsKey,
      value,
    );
  }

  Future<void> setShowLinkPaste(bool value) async {
    showLinkPaste = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool(_linkKey, value);
  }

  Future<void> setAccentColor(int? value) async {
    accentColor = value;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    value == null
        ? await p.remove(_accentKey)
        : await p.setInt(_accentKey, value);
  }

  Future<void> setBackgroundColor(int? value) async {
    backgroundColor = value;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    value == null
        ? await p.remove(_backgroundKey)
        : await p.setInt(_backgroundKey, value);
  }

  Future<void> setShowFavorites(bool value) async {
    showFavorites = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool(_favoritesKey, value);
  }

  Future<void> setTheme(AppThemeId value) async {
    theme = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString(
      _themeKey,
      value.name,
    );
  }

  Future<void> setThemeMode(ThemeMode value) async {
    themeMode = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString(
      _modeKey,
      value.name,
    );
  }

  Future<void> setSpotifyClientId(String? value) async {
    final v = value?.trim();
    spotifyClientId = (v == null || v.isEmpty) ? null : v;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    if (spotifyClientId == null) {
      await p.remove(_clientIdKey);
    } else {
      await p.setString(_clientIdKey, spotifyClientId!);
    }
  }
}
