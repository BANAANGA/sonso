import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:app_links/app_links.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const _scopes = [
  'playlist-read-private',
  'playlist-read-collaborative',
  'user-library-read',
  'user-read-recently-played',
];

/// Phones get the login back through the sonso:// link; desktops through a
/// short-lived server on 127.0.0.1 (Spotify doesn't accept "localhost").
const _mobileRedirect = 'sonso://callback';
const _desktopPort = 43821;
const _desktopRedirect = 'http://127.0.0.1:$_desktopPort/callback';

const _refreshKey = 'spotify_refresh_token';

/// Logs in to Spotify (OAuth 2 with PKCE) and keeps the access token fresh.
class SpotifyAuth extends ChangeNotifier {
  /// The user's own Spotify Client ID (Settings). Sonso ships without one:
  /// Spotify only lets an app's owner and invited accounts log in.
  String? _clientId;
  String? get clientId => _clientId;
  bool get hasClientId => _clientId != null;

  static String? _clean(String? id) =>
      (id == null || id.trim().isEmpty) ? null : id.trim();

  /// Sets the Client ID saved in settings, at startup (keeps the login).
  void restoreClientId(String? id) => _clientId = _clean(id);

  /// Switches to another Spotify app; logs out if it changed, because tokens
  /// belong to one app.
  Future<void> setClientId(String? id) async {
    final next = _clean(id);
    if (next == _clientId) return;
    _clientId = next;
    await logout();
    notifyListeners();
  }

  String? _accessToken;
  DateTime _expires = DateTime.fromMillisecondsSinceEpoch(0);
  String? _refreshToken;
  bool loggingIn = false;
  String? error;

  bool get loggedIn => _refreshToken != null;

  static bool get _mobile => Platform.isAndroid || Platform.isIOS;
  static String get redirectUri => _mobile ? _mobileRedirect : _desktopRedirect;

  /// Loads a saved login, if any.
  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _refreshToken = prefs.getString(_refreshKey);
    notifyListeners();
  }

  Future<void> logout() async {
    _accessToken = null;
    _refreshToken = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_refreshKey);
    notifyListeners();
  }

  /// Opens Spotify's login page in the browser and waits for the result.
  Future<bool> login() async {
    if (_clientId == null) {
      error = 'Add your own Spotify Client ID in Settings first.';
      notifyListeners();
      return false;
    }
    loggingIn = true;
    error = null;
    notifyListeners();
    HttpServer? server;
    StreamSubscription<Uri>? linkSub;
    try {
      final verifier = _randomString(64);
      final state = _randomString(16);
      final challenge = base64Url
          .encode(sha256.convert(ascii.encode(verifier)).bytes)
          .replaceAll('=', '');
      final authUrl = Uri.https('accounts.spotify.com', '/authorize', {
        'client_id': _clientId,
        'response_type': 'code',
        'redirect_uri': redirectUri,
        'code_challenge_method': 'S256',
        'code_challenge': challenge,
        'state': state,
        'scope': _scopes.join(' '),
      });

      final callback = Completer<Uri>();
      if (_mobile) {
        linkSub = AppLinks().uriLinkStream.listen((uri) {
          if (uri.scheme == 'sonso' && !callback.isCompleted) {
            callback.complete(uri);
          }
        });
      } else {
        server = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          _desktopPort,
        );
        server.listen((req) async {
          if (req.uri.path != '/callback') {
            req.response.statusCode = 404;
            await req.response.close();
            return;
          }
          req.response.headers.contentType = ContentType.html;
          req.response.write(
            '<html><body style="font-family:sans-serif;text-align:center;'
            'margin-top:20vh"><h2>Sonso is connected to Spotify</h2>'
            '<p>You can close this tab.</p></body></html>',
          );
          await req.response.close();
          if (!callback.isCompleted) callback.complete(req.uri);
        });
      }

      if (!await launchUrl(authUrl, mode: LaunchMode.externalApplication)) {
        throw Exception('Could not open the browser');
      }

      final result = await callback.future.timeout(const Duration(minutes: 5));
      if (result.queryParameters['state'] != state) {
        throw Exception('Login response did not match the request');
      }
      final code = result.queryParameters['code'];
      if (code == null) {
        throw Exception(result.queryParameters['error'] ?? 'Login cancelled');
      }
      await _tokenRequest({
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': redirectUri,
        'code_verifier': verifier,
      });
      return true;
    } on TimeoutException {
      error = 'Login timed out';
      return false;
    } catch (e) {
      error = 'Spotify login failed: $e';
      return false;
    } finally {
      await linkSub?.cancel();
      await server?.close(force: true);
      loggingIn = false;
      notifyListeners();
    }
  }

  /// A valid access token, refreshed when needed.
  Future<String> accessToken() async {
    if (_accessToken != null &&
        DateTime.now().isBefore(
          _expires.subtract(const Duration(minutes: 1)),
        )) {
      return _accessToken!;
    }
    if (_refreshToken == null) throw StateError('Not logged in to Spotify');
    await _tokenRequest({
      'grant_type': 'refresh_token',
      'refresh_token': _refreshToken!,
    });
    return _accessToken!;
  }

  Future<void> _tokenRequest(Map<String, String> body) async {
    final res = await http.post(
      Uri.https('accounts.spotify.com', '/api/token'),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {...body, 'client_id': _clientId},
    );
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode != 200) {
      if (json['error'] == 'invalid_grant') {
        // Refresh token revoked or expired: start over.
        await logout();
      }
      throw Exception(json['error_description'] ?? json['error'] ?? res.body);
    }
    _accessToken = json['access_token'] as String;
    _expires = DateTime.now().add(
      Duration(seconds: (json['expires_in'] as num?)?.toInt() ?? 3600),
    );
    // Spotify may rotate the refresh token.
    final refresh = json['refresh_token'] as String?;
    if (refresh != null) {
      _refreshToken = refresh;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_refreshKey, refresh);
    }
  }

  static String _randomString(int length) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final r = Random.secure();
    return List.generate(length, (_) => chars[r.nextInt(chars.length)]).join();
  }
}
