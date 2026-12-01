import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:universal_wifi/src/mobile/mobile_wifi_adapter.dart';
import 'package:universal_wifi/src/universal_wifi.dart';
import 'package:universal_wifi/src/wifi_platform_adapter.dart';
import 'package:universal_wifi/src/windows/windows_wifi_adapter.dart';
import 'package:universal_wifi/universal_wifi.dart';

class FakeWifiPlatformAdapter extends Mock implements WifiPlatformAdapter {}

void main() {
  final bleOptions = BleScanOptions(manufacturerId: 0xFFFF, ssidFromAdvertisement: (_) => null);
  late FakeWifiPlatformAdapter adapter;
  late UniversalWifi sut;

  void onNetworksUpdated(List<DiscoveredNetwork> _) {}

  setUpAll(() {
    registerFallbackValue(bleOptions);
  });

  setUp(() {
    adapter = FakeWifiPlatformAdapter();
    sut = UniversalWifi.withAdapter(adapter);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    when(() => adapter.startScan(any(), any())).thenAnswer((_) async => const WifiSuccess(null));
    when(() => adapter.stopScan()).thenAnswer((_) async => const WifiSuccess(null));
    when(() => adapter.connect(any(), any())).thenAnswer((_) async => const WifiSuccess(null));
    when(() => adapter.disconnect()).thenAnswer((_) async => const WifiSuccess(null));
    when(() => adapter.currentNetwork()).thenAnswer((_) async => const WifiSuccess('net'));
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  group('[$UniversalWifi]', () {
    group('platform selection', () {
      test('uses the mobile adapter on Android and iOS', () {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        expect(platformAdapter(), isA<MobileWifiAdapter>());

        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        expect(platformAdapter(), isA<MobileWifiAdapter>());
      });

      test('uses the windows adapter on Windows', () {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;

        expect(platformAdapter(), isA<WindowsWifiAdapter>());
      });

      for (final platform in [TargetPlatform.macOS, TargetPlatform.linux, TargetPlatform.fuchsia]) {
        test('has no adapter on ${platform.name}', () {
          debugDefaultTargetPlatformOverride = platform;

          expect(platformAdapter(), isNull);
        });
      }

      test('every call fails with unsupportedPlatform on an unsupported platform', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        final unsupported = UniversalWifi();
        const failure = WifiFailure<void>(WifiFailureReason.unsupportedPlatform, cause: 'macOS');

        expect(await unsupported.startScan(onNetworksUpdated, ble: bleOptions), failure);
        expect(await unsupported.stopScan(), failure);
        expect(await unsupported.connect('net', 'secret'), failure);
        expect(await unsupported.disconnect(), failure);
        expect(
          await unsupported.currentNetwork(),
          const WifiFailure<String?>(WifiFailureReason.unsupportedPlatform, cause: 'macOS'),
        );
      });
    });

    group('capabilities', () {
      test('match the platform', () {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        expect(
          UniversalWifi.capabilities,
          const WifiCapabilities(canScanWifi: true, canScanBle: true, canConnect: true),
        );

        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        expect(
          UniversalWifi.capabilities,
          const WifiCapabilities(canScanWifi: false, canScanBle: true, canConnect: true),
        );

        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        expect(
          UniversalWifi.capabilities,
          const WifiCapabilities(canScanWifi: true, canScanBle: false, canConnect: true),
        );

        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        expect(UniversalWifi.capabilities, WifiCapabilities.none);
      });
    });

    group('delegation', () {
      test('startScan passes the callback and the BLE options to the adapter', () async {
        expect(await sut.startScan(onNetworksUpdated, ble: bleOptions), const WifiSuccess<void>(null));

        verify(() => adapter.startScan(onNetworksUpdated, bleOptions)).called(1);
      });

      test('startScan ignores the BLE options on Windows', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;

        await sut.startScan(onNetworksUpdated, ble: bleOptions);

        verify(() => adapter.startScan(onNetworksUpdated, null)).called(1);
      });

      test('passes through the adapter results', () async {
        when(() => adapter.connect(any(), any()))
            .thenAnswer((_) async => const WifiFailure(WifiFailureReason.connectionFailed, cause: 'rejected'));

        expect(
          await sut.connect('net', 'secret'),
          const WifiFailure<void>(WifiFailureReason.connectionFailed, cause: 'rejected'),
        );
        verify(() => adapter.connect('net', 'secret')).called(1);
        expect(await sut.stopScan(), const WifiSuccess<void>(null));
        expect(await sut.disconnect(), const WifiSuccess<void>(null));
        expect(await sut.currentNetwork(), const WifiSuccess<String?>('net'));
      });

      test('turns an exception from the adapter into platformError', () async {
        final exception = StateError('unexpected');
        when(() => adapter.startScan(any(), any())).thenThrow(exception);
        when(() => adapter.stopScan()).thenThrow(exception);
        when(() => adapter.connect(any(), any())).thenThrow(exception);
        when(() => adapter.disconnect()).thenThrow(exception);
        when(() => adapter.currentNetwork()).thenThrow(exception);
        final failure = WifiFailure<void>(WifiFailureReason.platformError, cause: exception);

        expect(await sut.startScan(onNetworksUpdated), failure);
        expect(await sut.stopScan(), failure);
        expect(await sut.connect('net', 'secret'), failure);
        expect(await sut.disconnect(), failure);
        expect(await sut.currentNetwork(), WifiFailure<String?>(WifiFailureReason.platformError, cause: exception));
      });
    });
  });
}
