// ignore_for_file: avoid_print
// Read-only: prints the speaker info the app shows.
import 'package:sonso/sonos/discovery.dart';
import 'package:sonso/sonos/sonos_api.dart';
import 'package:sonso/sonos/speaker_info.dart';

Future<void> main() async {
  final ips = await discoverSonos();
  final topo = await SonosApi.getTopology(ips.first);
  final infos = await Future.wait(topo.devices.map(fetchSpeakerInfo));
  String name(String mac) {
    for (final i in infos) {
      if (i.mac != null && sameDeviceMac(i.mac!, mac)) {
        return i.device.room + (i.device.role == 'Room' ? '' : ' (${i.model})');
      }
    }
    return mac;
  }

  for (final i in infos) {
    print(
      '${i.device.room} [${i.device.role}] ${i.model} ${i.modelNumber} ip=${i.device.ip} mac=${i.mac} '
      'if=${i.activeInterface} unavailable=${i.radioStatsUnavailable} conn=${i.connection}/${i.wifiMode} ch=${i.wifiChannel} nf=${i.noiseFloorDbm} fw=${i.softwareVersion} best=${i.bestPeerSignal}',
    );
    for (final p in i.peers.where((p) => p.best > 0)) {
      print('     -> ${name(p.mac)}: ${p.from}/${p.to} ${signalLabel(p.best)}');
    }
  }
}
