import 'dart:convert';

/// Decodes the raw SSID bytes reported by the WLAN API. SSIDs are usually UTF-8. Bytes that are not valid UTF-8 are
/// read as Latin-1, so every byte still maps to a character.
String decodeSsid(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}
