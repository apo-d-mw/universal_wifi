import 'package:flutter_test/flutter_test.dart';
import 'package:universal_wifi/src/windows/wlan_profile.dart';
import 'package:xml/xml.dart';

/// The profile as it was produced before XML escaping was added, for comparison.
String unescapedProfile(String ssid, String password) {
  return '''<?xml version="1.0"?>
    <WLANProfile xmlns="
    http://www.microsoft.com/networking/WLAN/profile/v1">
    <name>$ssid</name>
    <SSIDConfig>
    <SSID>
    <name>$ssid</name>
    </SSID>
    </SSIDConfig>
    <connectionType>ESS</connectionType>
    <connectionMode>auto</connectionMode>
    <MSM>
    <security>  
    <authEncryption>
    <authentication>WPA2PSK</authentication>
    <encryption>AES</encryption>
    <useOneX>false</useOneX>
    </authEncryption>
    <sharedKey>
    <keyType>passPhrase</keyType>
    <protected>false</protected>
    <keyMaterial>$password</keyMaterial>
    </sharedKey>
    </security>
    </MSM>
    </WLANProfile>''';
}

void main() {
  group('wlanProfile', () {
    test('is unchanged for a plain ssid and password', () {
      expect(wlanProfile('Home-Network_5G', 'pass word 123'), unescapedProfile('Home-Network_5G', 'pass word 123'));
    });

    test('produces well-formed XML for an ssid and password with XML special characters', () {
      const ssid = 'Tom & Jerry\'s <"Net">';
      const password = 'p&ss<w>rd"\'';

      final document = XmlDocument.parse(wlanProfile(ssid, password));

      final names = document.findAllElements('name').map((element) => element.innerText).toList();
      expect(names, [ssid, ssid]);
      expect(document.findAllElements('keyMaterial').single.innerText, password);
    });

    test('was not well-formed before escaping', () {
      expect(() => XmlDocument.parse(unescapedProfile('a <b', 'x')), throwsA(isA<XmlException>()));
    });

    test('uses WPA2-PSK with AES and a passphrase', () {
      final document = XmlDocument.parse(wlanProfile('net', 'secret'));

      expect(document.findAllElements('authentication').single.innerText, 'WPA2PSK');
      expect(document.findAllElements('encryption').single.innerText, 'AES');
      expect(document.findAllElements('keyType').single.innerText, 'passPhrase');
    });
  });
}
