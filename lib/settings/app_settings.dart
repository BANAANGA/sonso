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
    notifyListeners();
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
