import 'package:flutter_test/flutter_test.dart';
import 'package:readr/data/sync/api.dart';

void main() {
  test('addresses without a scheme get https unless they are in the home network', () {
    // A server on the internet typed without a scheme must not get the password in clear.
    expect(ReadrApi.normalizeServer('readr.example.com'), 'https://readr.example.com');
    expect(ReadrApi.normalizeServer('readr.example.com:8443/'), 'https://readr.example.com:8443');
    for (final local in [
      '192.168.1.10:8080',
      '10.0.0.2',
      '172.20.1.1',
      '100.101.102.103',
      'localhost:8080',
      'pi.local',
      'nas.home.arpa',
      '[fd00::1]:8080',
    ]) {
      expect(ReadrApi.normalizeServer(local), 'http://$local', reason: local);
    }
    expect(ReadrApi.normalizeServer('172.32.0.1'), 'https://172.32.0.1');
    expect(
      ReadrApi.normalizeServer('http://readr.example.com//'),
      'http://readr.example.com',
      reason: 'a typed scheme stays',
    );
  });
}
