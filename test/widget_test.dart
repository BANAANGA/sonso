import 'package:flutter_test/flutter_test.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/sonos_api.dart';
import 'package:sonso/sonos/speaker_info.dart';

void main() {
  test('parses groups, hides invisible members, coordinator first', () {
    const xml =
        '<ZoneGroupState><ZoneGroups>'
        '<ZoneGroup Coordinator="RINCON_B" ID="RINCON_B:1">'
        '<ZoneGroupMember UUID="RINCON_A" Location="http://10.0.0.2:1400/xml/device_description.xml" ZoneName="Kitchen"/>'
        '<ZoneGroupMember UUID="RINCON_B" Location="http://10.0.0.3:1400/xml/device_description.xml" ZoneName="Living"/>'
        '<ZoneGroupMember UUID="RINCON_C" Location="http://10.0.0.4:1400/xml/device_description.xml" ZoneName="Living" Invisible="1"/>'
        '</ZoneGroup>'
        '<ZoneGroup Coordinator="RINCON_D" ID="RINCON_D:2">'
        '<ZoneGroupMember UUID="RINCON_D" Location="http://10.0.0.5:1400/xml/device_description.xml" ZoneName="Bath"/>'
        '</ZoneGroup></ZoneGroups></ZoneGroupState>';
    final groups = SonosApi.parseZoneGroupState(xml);
    expect(groups.map((g) => g.label), ['Bath', 'Living + 1']);
    final living = groups[1];
    expect(living.members.map((m) => m.name), ['Living', 'Kitchen']);
    expect(living.coordinator.ip, '10.0.0.3');
  });

  test('parses track metadata, radio stream text and relative art', () {
    const didl =
        '<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" '
        'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" '
        'xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" '
        'xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/"><item>'
        '<dc:title>x-sonosapi-stream</dc:title>'
        '<r:streamContent>Dean Martin - Let It Snow</r:streamContent>'
        '<upnp:albumArtURI>/getaa?u=abc</upnp:albumArtURI>'
        '</item></DIDL-Lite>';
    final t = SonosApi.parseTrackMetadata(didl, '10.0.0.3')!;
    expect(t.artist, 'Dean Martin');
    expect(t.title, 'Let It Snow');
    expect(t.artUrl, 'http://10.0.0.3:1400/getaa?u=abc');
    expect(SonosApi.parseTrackMetadata('NOT_IMPLEMENTED', 'x'), isNull);
  });

  test('lists hidden devices and satellites', () {
    const xml =
        '<ZoneGroups><ZoneGroup Coordinator="RINCON_A">'
        '<ZoneGroupMember UUID="RINCON_A" Location="http://10.0.0.2:1400/x" ZoneName="Living">'
        '<Satellite UUID="RINCON_S" Location="http://10.0.0.9:1400/x" ZoneName="Living"/>'
        '</ZoneGroupMember></ZoneGroup></ZoneGroups>';
    final d = SonosApi.parseDevices(xml);
    expect(d.map((e) => '${e.ip} ${e.role}'), [
      '10.0.0.9 Home theater',
      '10.0.0.2 Room',
    ]);
  });

  test('parses radio status and matches peer MACs', () {
    final info = SpeakerInfo(
      device: const SonosDevice(
        uuid: 'RINCON_02AABB11223301400',
        room: 'X',
        ip: '1',
        role: 'Room',
      ),
    );
    parseRadioStatus(
      'Home channel is 2462\n   IEEE channel: 11\n'
      'Noise Floor: -112 dBm (chain 0 ctl)\nNoise Floor: -100 dBm (chain 1 ctl)\n'
      'Node 02:CC:DD:44:55:61 - FROM 34 : TO 38 : STP 03 : MODEL 20.1: KEY 5\n'
      'Node 02:12:34:56:78:9B - FROM 00  00 : TO 00 : STP 00 : MODEL 32.1: KEY -1\n',
      info,
    );
    expect(info.wifiChannel, 11);
    expect(info.frequencyMhz, 2462);
    expect(info.noiseFloorDbm, -100);
    expect(info.peers.length, 2);
    expect(info.bestPeerSignal, 38);
    expect(macFromUuid('RINCON_02AABB11223301400'), '02:AA:BB:11:22:33');
    expect(sameDeviceMac('02:AA:BB:11:22:33', '06:AA:BB:11:22:33'), isTrue);
    expect(sameDeviceMac('02:CC:DD:44:55:60', '02:CC:DD:44:55:61'), isTrue);
    expect(sameDeviceMac('02:CC:DD:44:55:60', '02:EE:FF:66:77:89'), isFalse);
  });

  test('flags speakers whose traffic uses a radio Sonos does not report', () {
    SpeakerInfo beam() =>
        SpeakerInfo(
            device: const SonosDevice(
              uuid: 'RINCON_X',
              room: 'B',
              ip: '1',
              role: 'Room',
            ),
          )
          ..wifiChannel = 11
          ..peers = [
            const PeerSignal(mac: 'AA:BB:CC:DD:EE:FF', from: 0, to: 0),
          ];
    const ifconfig =
        'apcli0    Link encap:Ethernet  HWaddr 02:98:76:54:32:10\n'
        '          RX bytes:314764329 (300.1 MiB)  TX bytes:3 (0 B)\n'
        'ath0      Link encap:Ethernet  HWaddr 02:98:76:54:32:10\n'
        '          RX bytes:0 (0.0 B)  TX bytes:0 (0.0 B)\n'
        'br0       Link encap:Ethernet  HWaddr 02:98:76:54:32:10\n'
        '          RX bytes:999999999 (1 GiB)  TX bytes:1 (0 B)\n';
    final info = beam();
    parseInterfaces(ifconfig, info);
    expect(info.activeInterface, 'apcli0');
    expect(info.radioStatsUnavailable, isTrue);
    expect(info.wifiChannel, isNull);
    expect(info.peers, isEmpty);

    final normal = beam();
    parseInterfaces(ifconfig.replaceAll('apcli0', 'ath1'), normal);
    expect(normal.radioStatsUnavailable, isFalse);
    expect(normal.wifiChannel, 11);
  });

  test('marks the sub and surrounds from the topology', () {
    const xml =
        '<ZoneGroups><ZoneGroup Coordinator="RINCON_A">'
        '<ZoneGroupMember UUID="RINCON_A" Location="http://10.0.0.2:1400/x" '
        'ZoneName="Living" '
        'HTSatChanMapSet="RINCON_A:LF,RF;RINCON_S:SW;RINCON_R:RR">'
        '<Satellite UUID="RINCON_S" Location="http://10.0.0.9:1400/x" ZoneName="Living"/>'
        '<Satellite UUID="RINCON_R" Location="http://10.0.0.8:1400/x" ZoneName="Living"/>'
        '</ZoneGroupMember></ZoneGroup></ZoneGroups>';
    final d = {for (final e in SonosApi.parseDevices(xml)) e.uuid: e};
    expect(d['RINCON_A']!.role, 'Room');
    expect(d['RINCON_S']!.role, 'Sub');
    expect(d['RINCON_R']!.role, 'Surround');
  });

  test('recognises TV and line-in without track details', () {
    final tv = SonosApi.parseTrack(
      'x-sonos-htastream:RINCON_X:spdif',
      'NOT_IMPLEMENTED',
      '1',
    )!;
    expect(tv.title, 'TV');
    expect(tv.kind, TrackKind.tv);
    expect(tv.canSkip, isFalse);
    expect(
      SonosApi.parseTrack('x-rincon-stream:RINCON_X', '', '1')!.kind,
      TrackKind.lineIn,
    );
    expect(SonosApi.parseTrack('', 'NOT_IMPLEMENTED', '1'), isNull);
  });
}
