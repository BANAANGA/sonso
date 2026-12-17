import 'package:material_ui/material_ui.dart';

import '../sonos/models.dart';
import '../sonos/sonos_controller.dart';
import '../spotify/spotify_auth.dart';
import 'group_sheet.dart';
import 'music_page.dart';
import 'player_common.dart';
import 'sound_sheet.dart';

class GroupCard extends StatelessWidget {
  const GroupCard({
    super.key,
    required this.controller,
    required this.group,
    this.spotify,
  });
  final SonosController controller;
  final SonosGroup group;
  final SpotifyAuth? spotify;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = controller.stateOf(group);
    final playing =
        s.playState == PlayState.playing ||
        s.playState == PlayState.transitioning;
    final track = s.track;
    final single = group.members.length == 1;
    final solo = group.coordinator;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _AlbumArt(
                  url: track?.artUrl,
                  playing: playing,
                  kind: track?.kind,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.label,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track?.title.isNotEmpty == true
                            ? track!.title
                            : 'Nothing playing',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                      if (track?.artist.isNotEmpty == true)
                        Text(
                          track!.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Music',
                  icon: const Icon(Icons.library_music_outlined),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => MusicPage(
                        controller: controller,
                        group: group,
                        spotify: spotify,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Queue',
                  icon: const Icon(Icons.queue_music),
                  onPressed: () => showQueueSheet(context, controller, group),
                ),
                IconButton(
                  tooltip: 'Sound & settings',
                  icon: const Icon(Icons.tune),
                  onPressed: () => showSoundSheet(context, controller, group),
                ),
                IconButton(
                  tooltip: 'Group speakers',
                  icon: const Icon(Icons.speaker_group_outlined),
                  onPressed: controller.busy
                      ? null
                      : () => showGroupSheet(context, controller, group),
                ),
              ],
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, box) {
                final transport = <Widget>[
                  ShuffleButton(controller: controller, group: group),
                  IconButton(
                    tooltip: 'Previous',
                    icon: const Icon(Icons.skip_previous),
                    onPressed: track?.canSkip == false
                        ? null
                        : () => controller.previous(group),
                  ),
                  IconButton.filled(
                    tooltip: playing ? 'Pause' : 'Play',
                    iconSize: 28,
                    icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                    onPressed: () => controller.togglePlay(group),
                  ),
                  IconButton(
                    tooltip: 'Next',
                    icon: const Icon(Icons.skip_next),
                    onPressed: track?.canSkip == false
                        ? null
                        : () => controller.next(group),
                  ),
                  RepeatButton(controller: controller, group: group),
                ];
                final volume = <Widget>[
                  const SizedBox(width: 4),
                  if (single)
                    _MuteButton(
                      muted: s.muted[solo.uuid] ?? false,
                      onPressed: () => controller.toggleMute(group, solo),
                    )
                  else ...[
                    _MuteButton(
                      muted: controller.groupMuted(group),
                      onPressed: () => controller.toggleMuteGroup(group),
                    ),
                    IconButton(
                      tooltip: 'Same volume for all speakers',
                      icon: const Icon(Icons.equalizer, size: 20),
                      onPressed: () => controller.syncVolumes(group),
                    ),
                  ],
                  Expanded(
                    child: single
                        ? _VolumeSlider(
                            value: s.volumes[solo.uuid] ?? s.groupVolume,
                            onChanged: (v) =>
                                controller.setSpeakerVolume(group, solo, v),
                          )
                        : _VolumeSlider(
                            value: s.groupVolume,
                            onChangeStart: () =>
                                controller.beginGroupVolumeChange(group),
                            onChanged: (v) =>
                                controller.setGroupVolume(group, v),
                          ),
                  ),
                ];
                // On a phone the play buttons get a row of their own.
                if (box.maxWidth < 520) {
                  return Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: transport,
                      ),
                      Row(children: volume.skip(1).toList()),
                    ],
                  );
                }
                return Row(children: [...transport, ...volume]);
              },
            ),
            if (!single)
              Theme(
                data: theme.copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: const EdgeInsets.only(right: 8),
                  title: Text(
                    '${group.members.length} speakers',
                    style: theme.textTheme.bodyMedium,
                  ),
                  children: [
                    for (final m in group.members)
                      Row(
                        children: [
                          SizedBox(
                            width: 110,
                            child: Text(
                              m.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          _MuteButton(
                            muted: s.muted[m.uuid] ?? false,
                            onPressed: () => controller.toggleMute(group, m),
                          ),
                          Expanded(
                            child: _VolumeSlider(
                              value: s.volumes[m.uuid] ?? 0,
                              onChanged: (v) =>
                                  controller.setSpeakerVolume(group, m, v),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AlbumArt extends StatelessWidget {
  const _AlbumArt({required this.url, required this.playing, this.kind});
  final String? url;
  final bool playing;
  final TrackKind? kind;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      color: scheme.surfaceContainerHighest,
      child: Icon(switch (kind) {
        TrackKind.tv => Icons.tv,
        TrackKind.lineIn => Icons.input,
        _ => playing ? Icons.graphic_eq : Icons.music_note,
      }, color: scheme.onSurfaceVariant),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox.square(
        dimension: 64,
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

class _MuteButton extends StatelessWidget {
  const _MuteButton({required this.muted, required this.onPressed});
  final bool muted;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: muted ? 'Unmute' : 'Mute',
    icon: Icon(muted ? Icons.volume_off : Icons.volume_up, size: 20),
    color: muted ? Theme.of(context).colorScheme.error : null,
    onPressed: onPressed,
  );
}

class _VolumeSlider extends StatelessWidget {
  const _VolumeSlider({
    required this.value,
    required this.onChanged,
    this.onChangeStart,
  });
  final int value;
  final ValueChanged<int> onChanged;
  final VoidCallback? onChangeStart;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Slider(
          value: value.clamp(0, 100).toDouble(),
          max: 100,
          onChangeStart: onChangeStart == null ? null : (_) => onChangeStart!(),
          onChanged: (v) => onChanged(v.round()),
        ),
      ),
      SizedBox(
        width: 28,
        child: Text('$value', style: Theme.of(context).textTheme.bodySmall),
      ),
    ],
  );
}
