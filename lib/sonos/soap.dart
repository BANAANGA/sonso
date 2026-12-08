import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

/// A UPnP service on a Sonos speaker (port 1400).
enum SonosService {
  avTransport('AVTransport', '/MediaRenderer/AVTransport/Control'),
  renderingControl(
    'RenderingControl',
    '/MediaRenderer/RenderingControl/Control',
  ),
  groupRenderingControl(
    'GroupRenderingControl',
    '/MediaRenderer/GroupRenderingControl/Control',
  ),
  zoneGroupTopology('ZoneGroupTopology', '/ZoneGroupTopology/Control'),
  deviceProperties('DeviceProperties', '/DeviceProperties/Control'),
  contentDirectory('ContentDirectory', '/MediaServer/ContentDirectory/Control');

  const SonosService(this.name, this.controlPath);
  final String name;
  final String controlPath;
}

class SoapException implements Exception {
  SoapException(this.action, this.statusCode, this.body);
  final String action;
  final int statusCode;
  final String body;

  /// UPnP error code from the fault body, if any (e.g. 701 = transition not available).
  String? get upnpErrorCode =>
      RegExp(r'<errorCode>(\d+)</errorCode>').firstMatch(body)?.group(1);

  @override
  String toString() =>
      'SOAP $action failed: HTTP $statusCode${upnpErrorCode != null ? ' (UPnP error $upnpErrorCode)' : ''}';
}

String xmlEscape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

final http.Client _client = http.Client();

/// Sends a SOAP action to a speaker and returns the output arguments by name.
Future<Map<String, String>> soapCall(
  String ip,
  SonosService service,
  String action, [
  Map<String, Object> args = const {},
  Duration timeout = const Duration(seconds: 4),
]) async {
  final urn = 'urn:schemas-upnp-org:service:${service.name}:1';
  final argXml = args.entries
      .map((e) => '<${e.key}>${xmlEscape(e.value.toString())}</${e.key}>')
      .join();
  final body =
      '<?xml version="1.0" encoding="utf-8"?>'
      '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
      's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
      '<s:Body><u:$action xmlns:u="$urn">$argXml</u:$action></s:Body>'
      '</s:Envelope>';

  final res = await _client
      .post(
        Uri.parse('http://$ip:1400${service.controlPath}'),
        headers: {
          'Content-Type': 'text/xml; charset="utf-8"',
          'SOAPACTION': '"$urn#$action"',
        },
        body: body,
      )
      .timeout(timeout);

  if (res.statusCode != 200) {
    throw SoapException(action, res.statusCode, res.body);
  }

  final doc = XmlDocument.parse(res.body);
  final response = doc.descendants.whereType<XmlElement>().firstWhere(
    (e) => e.localName == '${action}Response',
  );
  return {
    for (final child in response.childElements)
      child.localName: child.innerText,
  };
}
