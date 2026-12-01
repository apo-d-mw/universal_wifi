import 'package:flutter_test/flutter_test.dart';
import 'package:universal_wifi/universal_wifi.dart';

void main() {
  group('$DiscoveredNetwork', () {
    test('is equal when ssid and source match', () {
      const a = DiscoveredNetwork(ssid: 'net', source: DiscoverySource.ble);
      const b = DiscoveredNetwork(ssid: 'net', source: DiscoverySource.ble);

      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('differs by ssid or source', () {
      const a = DiscoveredNetwork(ssid: 'net', source: DiscoverySource.ble);

      expect(a, isNot(const DiscoveredNetwork(ssid: 'other', source: DiscoverySource.ble)));
      expect(a, isNot(const DiscoveredNetwork(ssid: 'net', source: DiscoverySource.wifiScan)));
    });
  });

  group('$WifiCapabilities', () {
    test('is equal when all flags match', () {
      const a = WifiCapabilities(canScanWifi: true, canScanBle: false, canConnect: true);
      const b = WifiCapabilities(canScanWifi: true, canScanBle: false, canConnect: true);

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(WifiCapabilities.none));
    });
  });

  group('$WifiResult', () {
    test('success compares by value', () {
      expect(const WifiSuccess<String?>('net'), const WifiSuccess<String?>('net'));
      expect(const WifiSuccess<String?>('net'), isNot(const WifiSuccess<String?>(null)));
      expect(const WifiSuccess<String?>('net').isSuccess, isTrue);
    });

    test('failure compares by reason and cause', () {
      expect(
        const WifiFailure<void>(WifiFailureReason.platformError, cause: 5),
        const WifiFailure<void>(WifiFailureReason.platformError, cause: 5),
      );
      expect(
        const WifiFailure<void>(WifiFailureReason.platformError, cause: 5),
        isNot(const WifiFailure<void>(WifiFailureReason.platformError, cause: 6)),
      );
      expect(const WifiFailure<void>(WifiFailureReason.connectionFailed).isSuccess, isFalse);
    });

    test('can be matched exhaustively', () {
      String describe(WifiResult<int> result) => switch (result) {
        WifiSuccess(:final value) => 'ok $value',
        WifiFailure(:final reason) => 'failed ${reason.name}',
      };

      expect(describe(const WifiSuccess(1)), 'ok 1');
      expect(describe(const WifiFailure(WifiFailureReason.permissionDenied)), 'failed permissionDenied');
    });
  });

  group('$BleScanOptions', () {
    String? decoder(BleAdvertisement advertisement) => advertisement.name;

    test('uses the default freshness timings', () {
      final options = BleScanOptions(manufacturerId: 1, ssidFromAdvertisement: decoder);

      expect(options.freshnessTimeout, const Duration(seconds: 10));
      expect(options.freshnessCheckInterval, const Duration(seconds: 5));
    });

    test('has a filter with a manufacturer id or service UUIDs only', () {
      expect(BleScanOptions(manufacturerId: 1, ssidFromAdvertisement: decoder).hasFilter, isTrue);
      expect(BleScanOptions(serviceUuids: const ['180d'], ssidFromAdvertisement: decoder).hasFilter, isTrue);
      expect(BleScanOptions(ssidFromAdvertisement: decoder).hasFilter, isFalse);
    });
  });
}
