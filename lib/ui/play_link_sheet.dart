import 'package:material_ui/material_ui.dart';

import '../sonos/models.dart';
import '../sonos/music.dart';
import '../sonos/sonos_controller.dart';
import '../spotify/spotify_links.dart';

/// Asks which group should play a shared Spotify link, then plays it.
Future<void> showPlayLinkSheet(
  BuildContext context,
  SonosController controller,
  SpotifyRef ref,
) {
  final messenger = ScaffoldMessenger.of(context);
  final what = 'Spotify ${spotifyTypeLabel(ref.type)}';
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Play $what on…',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (controller.groups.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Looking for speakers…'),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final g in controller.groups)
                    ListTile(
                      leading: const Icon(Icons.speaker_group_outlined),
                      title: Text(g.label),
                      subtitle: Text(
                        controller.stateOf(g).track?.title ?? 'Nothing playing',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: ref.type == 'track'
                          ? null
                          : IconButton(
                              tooltip: 'Shuffle',
                              icon: const Icon(Icons.shuffle),
                              onPressed: () => _go(
                                sheetContext,
                                messenger,
                                controller,
                                g,
                                ref,
                                what,
                                true,
                              ),
                            ),
                      onTap: () => _go(
                        sheetContext,
                        messenger,
                        controller,
                        g,
                        ref,
                        what,
                        false,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _go(
  BuildContext sheetContext,
  ScaffoldMessengerState messenger,
  SonosController controller,
  SonosGroup group,
  SpotifyRef ref,
  String what,
  bool shuffle,
) async {
  Navigator.pop(sheetContext);
  messenger.showSnackBar(SnackBar(content: Text('Starting $what…')));
  final ok = await controller.playSpotify(group, ref, shuffle: shuffle);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        ok
            ? 'Playing $what on ${group.label}'
            : controller.error ?? 'Could not play $what',
      ),
    ),
  );
}
