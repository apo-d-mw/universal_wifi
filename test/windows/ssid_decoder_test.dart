import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_wifi/src/windows/ssid_decoder.dart';

void main() {
  group('decodeSsid', () {
    test('decodes an ASCII ssid as before', () {
      expect(decodeSsid('Home-Network_5G'.codeUnits), 'Home-Network_5G');
    });

    test('decodes a UTF-8 ssid', () {
      expect(decodeSsid(utf8.encode('Café Wi-Fi ☕ 网络')), 'Café Wi-Fi ☕ 网络');
    });

    test('falls back to Latin-1 for bytes that are not valid UTF-8', () {
      expect(decodeSsid([0x43, 0x61, 0x66, 0xE9]), 'Café');
    });

    test('keeps embedded zero bytes and decodes an empty ssid', () {
      expect(decodeSsid([0x41, 0x00, 0x42]), 'A\u0000B');
      expect(decodeSsid([]), '');
    });
  });
}
