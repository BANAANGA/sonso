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

    void openMusic() => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            MusicPage(controller: controller, group: group, spotify: spotify),
      ),
    );
    void openQueue() => showQueueSheet(context, controller, group);
    void openSound() => showSoundSheet(context, controller, group);
    final VoidCallback? openGroup = controller.busy
        ? null
        : () => showGroupSheet(context, controller, group);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, box) {
          // On a phone the text gets the whole width, the play buttons a row
          // of their own and the other buttons a labelled strip at the bottom.
          final phone = box.maxWidth < 520;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: phone
                    ? const EdgeInsets.fromLTRB(14, 14, 6, 0)
                    : const EdgeInsets.fromLTRB(16, 16, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _AlbumArt(
                          url: track?.artUrl,
                          playing: playing,
                          kind: track?.kind,
                          size: phone ? 56 : 64,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                group.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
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
                        if (!phone) ...[
                          IconButton(
                            tooltip: 'Music',
                            icon: const Icon(Icons.library_music_outlined),
                            onPressed: openMusic,
                          ),
                          IconButton(
                            tooltip: 'Queue',
                            icon: const Icon(Icons.queue_music),
                            onPressed: openQueue,
                          ),
                          IconButton(
                            tooltip: 'Sound & settings',
                            icon: const Icon(Icons.tune),
                            onPressed: openSound,
                          ),
                          IconButton(
                            tooltip: 'Group speakers',
                            icon: const Icon(Icons.speaker_group_outlined),
                            onPressed: openGroup,
                          ),
                        ],
                      ],
                    ),
                    SizedBox(height: phone ? 4 : 8),
                    Builder(
                      builder: (context) {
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
                            icon: Icon(
                              playing ? Icons.pause : Icons.play_arrow,
                            ),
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
                              onPressed: () =>
                                  controller.toggleMute(group, solo),
                            )
                          else ...[
                            _MuteButton(
                              muted: controller.groupMuted(group),
                              onPressed: () =>
                                  controller.toggleMuteGroup(group),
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
                                    value:
                                        s.volumes[solo.uuid] ?? s.groupVolume,
                                    onChanged: (v) => controller
                                        .setSpeakerVolume(group, solo, v),
                                  )
                                : _VolumeSlider(
                                    value: s.groupVolume,
                                    onChangeStart: () => controller
                                        .beginGroupVolumeChange(group),
                                    onChanged: (v) =>
                                        controller.setGroupVolume(group, v),
                                  ),
                          ),
                        ];
                        if (phone) {
                          return Column(
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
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
                          dense: true,
                          visualDensity: VisualDensity.compact,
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
                                    onPressed: () =>
                                        controller.toggleMute(group, m),
                                  ),
                                  Expanded(
                                    child: _VolumeSlider(
                                      value: s.volumes[m.uuid] ?? 0,
                                      onChanged: (v) => controller
                                          .setSpeakerVolume(group, m, v),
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
              if (phone) ...[
                Divider(
                  height: 1,
                  color: theme.colorScheme.outlineVariant.withValues(
                    alpha: 0.5,
                  ),
                ),
                Row(
                  children: [
                    _StripButton(
                      icon: Icons.library_music_outlined,
                      label: 'Music',
                      onTap: openMusic,
                    ),
                    _StripButton(
                      icon: Icons.queue_music,
                      label: 'Queue',
                      onTap: openQueue,
                    ),
                    _StripButton(
                      icon: Icons.tune,
                      label: 'Sound',
                      tooltip: 'Sound & settings',
                      onTap: openSound,
                    ),
                    _StripButton(
                      icon: Icons.speaker_group_outlined,
                      label: 'Group',
                      tooltip: 'Group speakers',
                      onTap: openGroup,
                    ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// A button with an icon and a label, one of four along the bottom of a card
/// on a phone.
class _StripButton extends StatelessWidget {
  const _StripButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.tooltip,
  });
  final IconData icon;
  final String label;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = onTap == null
        ? theme.disabledColor
        : theme.colorScheme.onSurfaceVariant;
    return Expanded(
      child: Tooltip(
        message: tooltip ?? label,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 22, color: color),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: theme.textTheme.labelSmall?.copyWith(color: color),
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

class _AlbumArt extends StatelessWidget {
  const _AlbumArt({
    required this.url,
    required this.playing,
    this.kind,
    this.size = 64,
  });
  final double size;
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
