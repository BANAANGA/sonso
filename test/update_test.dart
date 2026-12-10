import 'package:flutter_test/flutter_test.dart';
import 'package:sonso/update/mac_updater.dart';

void main() {
  test('compares versions', () {
    expect(isNewerVersion('v0.11.0', '0.10.1'), isTrue);
    expect(isNewerVersion('0.10.1', '0.10.1+18'), isFalse);
    expect(isNewerVersion('v0.9.9', '0.10.0'), isFalse);
    expect(isNewerVersion('1.0.0', '0.99.9'), isTrue);
  });

  test('picks the macOS zip of a newer release', () {
    final release = {
      'tag_name': 'v0.11.0',
      'assets': [
        {'name': 'sonso-0.11.0-arm64-v8a.apk', 'browser_download_url': 'a'},
        {'name': 'sonso-0.11.0-macos.zip', 'browser_download_url': 'b'},
      ],
    };
    final u = updateFromRelease(release, '0.10.1');
    expect(u?.version, '0.11.0');
    expect(u?.zipUrl, 'b');
    expect(updateFromRelease(release, '0.11.0'), isNull);
    expect(
      updateFromRelease({'tag_name': 'v0.12.0', 'assets': []}, '0.11.0'),
      isNull,
    );
  });
}
