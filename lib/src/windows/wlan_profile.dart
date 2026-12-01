/// A temporary WPA2-PSK / AES WLAN profile for `WlanConnect`. SSID and password are XML-escaped.
String wlanProfile(String ssid, String password) {
  final escapedSsid = _escapeXml(ssid);
  final escapedPassword = _escapeXml(password);
  return '''<?xml version="1.0"?>
    <WLANProfile xmlns="
    http://www.microsoft.com/networking/WLAN/profile/v1">
    <name>$escapedSsid</name>
    <SSIDConfig>
    <SSID>
    <name>$escapedSsid</name>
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
    <keyMaterial>$escapedPassword</keyMaterial>
    </sharedKey>
    </security>
    </MSM>
    </WLANProfile>''';
}

String _escapeXml(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');
