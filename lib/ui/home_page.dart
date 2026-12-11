import 'package:material_ui/material_ui.dart';

import '../sonos/sonos_controller.dart';
import '../settings/app_settings.dart';
import '../spotify/spotify_auth.dart';
import 'group_card.dart';
import 'player_common.dart';
import 'settings_page.dart';
import 'speakers_info_page.dart';

class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    required this.controller,
    this.spotify,
    this.settings,
  });
  final SonosController controller;
  final SpotifyAuth? spotify;
  final AppSettings? settings;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Sonso'),
            actions: [
              if (settings != null)
                IconButton(
                  tooltip: 'Settings',
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SettingsPage(
                        settings: settings!,
                        spotify: spotify,
                        controller: controller,
                      ),
                    ),
                  ),
                ),
              IconButton(
                tooltip: 'Speaker info',
                icon: const Icon(Icons.info_outline),
                onPressed: c.devices.isEmpty
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => SpeakersInfoPage(controller: c),
                        ),
                      ),
              ),
              GroupAllButton(controller: c),
              IconButton(
                tooltip: 'Search for speakers',
                icon: const Icon(Icons.refresh),
                onPressed: c.discovering ? null : c.discover,
              ),
            ],
            bottom: c.busy || c.discovering
                ? const PreferredSize(
                    preferredSize: Size.fromHeight(2),
                    child: LinearProgressIndicator(minHeight: 2),
                  )
                : null,
          ),
          body: _body(context, c),
        );
      },
    );
  }

  Widget _body(BuildContext context, SonosController c) {
    if (c.groups.isEmpty) {
      if (c.discovering) {
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Looking for speakers…'),
            ],
          ),
        );
      }
      return SafeArea(child: NoSpeakersView(controller: c));
    }

    return Column(
      children: [
        if (c.error != null)
          MaterialBanner(
            content: Text(c.error!),
            actions: [
              TextButton(onPressed: c.refresh, child: const Text('Retry')),
            ],
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: c.refresh,
            child: LayoutBuilder(
              builder: (context, box) {
                // 8px margin plus room for system bars and camera cutouts: Android 15+
                // draws apps edge to edge, behind the navigation bar.
                final pad =
                    const EdgeInsets.all(8) + MediaQuery.paddingOf(context);
                final columns = (box.maxWidth / 440).floor().clamp(1, 4);
                final width =
                    (box.maxWidth - pad.horizontal - (columns - 1) * 12) /
                    columns;
                return SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: pad,
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final g in c.groups)
                        SizedBox(
                          width: width,
                          child: GroupCard(
                            key: ValueKey(g.coordinatorUuid),
                            controller: c,
                            group: g,
                            spotify: spotify,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Shown when no speakers were found: search again or enter an IP.
class NoSpeakersView extends StatefulWidget {
  const NoSpeakersView({super.key, required this.controller});
  final SonosController controller;

  @override
  State<NoSpeakersView> createState() => _NoSpeakersViewState();
}

class _NoSpeakersViewState extends State<NoSpeakersView> {
  final _ip = TextEditingController();
  String? _ipError;

  @override
  void dispose() {
    _ip.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final ok = await widget.controller.addManualIp(_ip.text);
    if (!ok && mounted) {
      setState(() => _ipError = 'No Sonos speaker answered at that address');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.controller.discovering) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Searching for speakers…'),
          ],
        ),
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.speaker_outlined, size: 56),
              const SizedBox(height: 12),
              Text(
                widget.controller.error ?? 'No speakers found',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Make sure this device is on the same Wi-Fi as your Sonos system.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: widget.controller.discover,
                icon: const Icon(Icons.search),
                label: const Text('Search again'),
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _ip,
                decoration: InputDecoration(
                  labelText: 'Or enter a speaker IP address',
                  hintText: '192.168.1.20',
                  errorText: _ipError,
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: _connect,
                  ),
                ),
                keyboardType: TextInputType.url,
                onSubmitted: (_) => _connect(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
