// ignore_for_file: avoid_print
// Read-only check: finds speakers and prints groups, volume and what's playing.
import 'package:sonso/sonos/discovery.dart';
import 'package:sonso/sonos/sonos_api.dart';

Future<void> main() async {
  final ips = await discoverSonos();
  print('Found ${ips.length} speaker(s): $ips');
  if (ips.isEmpty) return;
  final groups = await SonosApi.getGroups(ips.first);
  for (final g in groups) {
    final c = g.coordinator.ip;
    final state = await SonosApi.getPlayState(c);
    final track = await SonosApi.getTrack(c);
    final gv = await SonosApi.getGroupVolume(c);
    print(
      '\n[${g.label}] ${state.name}, group vol $gv'
      '${track != null ? ' — ${track.artist} · ${track.title}' : ''}',
    );
    for (final m in g.members) {
      print(
        '   ${m.name.padRight(20)} ${m.ip.padRight(15)} vol ${await SonosApi.getVolume(m.ip)}',
      );
    }
  }
}
