import 'package:http/http.dart' as http;

import 'diagnostics.dart';
import 'models.dart';
import 'soap.dart';
import 'speaker_info.dart';

/// One read-only check against a speaker.
class _Check {
  const _Check(this.name, this.ok, [this.detail = '']);
  final String name;
  final bool ok;
  final String detail;
}

Future<_Check> _run(String name, Future<String?> Function() body) async {
  try {
    final detail = await body();
    return _Check(name, true, detail ?? '');
  } on SoapException catch (e) {
    return _Check(
      name,
      false,
      'HTTP ${e.statusCode}'
      '${e.upnpErrorCode != null ? ' UPnP ${e.upnpErrorCode}' : ''}',
    );
  } catch (e) {
    return _Check(name, false, e.runtimeType.toString());
  }
}

Future<String?> _page(String ip, String path) async {
  final res = await http
      .get(Uri.http('$ip:1400', path))
      .timeout(const Duration(seconds: 4));
  if (res.statusCode != 200) throw SoapException(path, res.statusCode, '');
  return res.body;
}

/// Streaming-service numbers (`SA_RINCON<n>_`) found in Favorites. They show
/// which accounts the speaker uses, without naming anyone.
Set<String> serviceTypes(String didl) => {
  for (final m in RegExp(r'SA_RINCON(\d+)_').allMatches(didl)) m.group(1)!,
};

/// Reads what every speaker answers and returns a text report that is safe
/// to share: no IP or MAC addresses, serial numbers, room names or account
/// details. Only reads; changes nothing.
Future<String> buildCompatReport(List<SonosDevice> devices) async {
  final out = StringBuffer('Sonso compatibility report\n');
  var n = 0;
  for (final d in devices) {
    n++;
    final ip = d.ip;
    out.writeln('\n== Device $n (${d.role}) ==');
    final info = await fetchSpeakerInfo(d);
    out.writeln(
      'model: ${info.model ?? '?'} ${info.modelNumber ?? ''}\n'
      'software: ${info.softwareVersion ?? '?'}  hardware: ${info.hardwareVersion ?? '?'}',
    );
    final zp = await const NetworkProbe().info(ip);
    if (zp != null) out.writeln('zp status page: software ${zp.software}');

    String? favorites;
    final checks = <_Check>[
      await _run('device_description.xml', () async {
        await _page(ip, '/xml/device_description.xml');
        return null;
      }),
      await _run('/status/zp', () async {
        await _page(ip, '/status/zp');
        return null;
      }),
      await _run('/status/ifconfig', () async {
        await _page(ip, '/status/ifconfig');
        return null;
      }),
      await _run('/status/proc/ath_rincon/status', () async {
        await _page(ip, '/status/proc/ath_rincon/status');
        return null;
      }),
      await _run('AVTransport GetTransportInfo', () async {
        final r = await soapCall(
          ip,
          SonosService.avTransport,
          'GetTransportInfo',
          {'InstanceID': 0},
        );
        return r['CurrentTransportState'];
      }),
      await _run('AVTransport GetPositionInfo', () async {
        await soapCall(ip, SonosService.avTransport, 'GetPositionInfo', {
          'InstanceID': 0,
        });
        return null;
      }),
      await _run('AVTransport GetMediaInfo', () async {
        await soapCall(ip, SonosService.avTransport, 'GetMediaInfo', {
          'InstanceID': 0,
        });
        return null;
      }),
      await _run('RenderingControl GetVolume', () async {
        final r = await soapCall(
          ip,
          SonosService.renderingControl,
          'GetVolume',
          {'InstanceID': 0, 'Channel': 'Master'},
        );
        return 'volume ${r['CurrentVolume']}';
      }),
      await _run('RenderingControl GetBass', () async {
        await soapCall(ip, SonosService.renderingControl, 'GetBass', {
          'InstanceID': 0,
        });
        return null;
      }),
      await _run('DeviceProperties GetZoneInfo', () async {
        await soapCall(ip, SonosService.deviceProperties, 'GetZoneInfo');
        return null;
      }),
      await _run('ZoneGroupTopology GetZoneGroupState', () async {
        final r = await soapCall(
          ip,
          SonosService.zoneGroupTopology,
          'GetZoneGroupState',
        );
        return '${'<ZoneGroupMember '.allMatches(r['ZoneGroupState'] ?? '').length} members';
      }),
      await _run('ContentDirectory Browse FV:2 (Favorites)', () async {
        final r = await soapCall(ip, SonosService.contentDirectory, 'Browse', {
          'ObjectID': 'FV:2',
          'BrowseFlag': 'BrowseDirectChildren',
          'Filter': '*',
          'StartingIndex': 0,
          'RequestedCount': 100,
          'SortCriteria': '',
        });
        favorites = r['Result'];
        return '${r['TotalMatches']} favorites';
      }),
      await _run('ContentDirectory Browse Q:0 (Queue)', () async {
        final r = await soapCall(ip, SonosService.contentDirectory, 'Browse', {
          'ObjectID': 'Q:0',
          'BrowseFlag': 'BrowseDirectChildren',
          'Filter': '*',
          'StartingIndex': 0,
          'RequestedCount': 1,
          'SortCriteria': '',
        });
        return '${r['TotalMatches']} tracks';
      }),
    ];
    for (final c in checks) {
      out.writeln(
        '${c.ok ? 'ok  ' : 'FAIL'}  ${c.name}${c.detail.isEmpty ? '' : '  (${c.detail})'}',
      );
    }
    final types = serviceTypes(favorites ?? '');
    if (types.isNotEmpty) {
      out.writeln(
        'service types in favorites: ${(types.toList()..sort()).join(', ')}',
      );
    }
  }
  out.writeln('\nEnd of report');
  return out.toString();
}
