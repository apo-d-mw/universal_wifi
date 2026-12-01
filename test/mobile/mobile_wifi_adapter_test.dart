import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:universal_wifi/src/ble/ble_advertisement_scanner.dart';
import 'package:universal_wifi/src/mobile/mobile_wifi_adapter.dart';
import 'package:universal_wifi/universal_wifi.dart';

class MockBleAdvertisementScanner extends Mock implements BleAdvertisementScanner {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final bleOptions = BleScanOptions(manufacturerId: 0xFFFF, ssidFromAdvertisement: (_) => null);
  late MockBleAdvertisementScanner bleAdvertisementScanner;
  late MobileWifiAdapter sut;

  void onNetworksUpdated(List<DiscoveredNetwork> _) {}

  DiscoveredNetwork wifi(String ssid) => DiscoveredNetwork(ssid: ssid, source: DiscoverySource.wifiScan);
  DiscoveredNetwork ble(String ssid) => DiscoveredNetwork(ssid: ssid, source: DiscoverySource.ble);

  setUpAll(() {
    registerFallbackValue(bleOptions);
  });

  setUp(() {
    bleAdvertisementScanner = MockBleAdvertisementScanner();
    sut = MobileWifiAdapter(bleAdvertisementScanner: bleAdvertisementScanner);

    when(() => bleAdvertisementScanner.startScan(any(), any())).thenAnswer((_) async => const WifiSuccess(null));
    when(() => bleAdvertisementScanner.stopScan()).thenAnswer((_) async => const WifiSuccess(null));
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  group('[$MobileWifiAdapter]', () {
    group('on iOS', () {
      setUp(() {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      });

      test('startScan scans for BLE advertisements', () async {
        await sut.startScan(onNetworksUpdated, bleOptions);

        verify(() => bleAdvertisementScanner.startScan(bleOptions, onNetworksUpdated)).called(1);
      });

      test('startScan reports the result of the BLE scan', () async {
        when(() => bleAdvertisementScanner.startScan(any(), any()))
            .thenAnswer((_) async => const WifiFailure(WifiFailureReason.bluetoothUnavailable));

        expect(
          await sut.startScan(onNetworksUpdated, bleOptions),
          const WifiFailure<void>(WifiFailureReason.bluetoothUnavailable),
        );
      });

      test('startScan fails with bleOptionsRequired without BLE options', () async {
        expect(
          await sut.startScan(onNetworksUpdated, null),
          const WifiFailure<void>(WifiFailureReason.bleOptionsRequired),
        );
        verifyNever(() => bleAdvertisementScanner.startScan(any(), any()));
      });

      test('stopScan stops the BLE scan', () async {
        await sut.startScan(onNetworksUpdated, bleOptions);

        expect(await sut.stopScan(), const WifiSuccess<void>(null));

        verify(() => bleAdvertisementScanner.stopScan()).called(1);
      });
    });

    group('on Android', () {
      const wifiScanChannel = MethodChannel('wifi_scan');
      const scannedResultsChannel = EventChannel('wifi_scan/onScannedResultsAvailable');
      late int canGetScannedResultsCode;
      late List<String> scannedSsids;
      late MockStreamHandlerEventSink? scannedResultsSink;
      late List<List<DiscoveredNetwork>> reportedNetworks;

      void onNetworksReported(List<DiscoveredNetwork> networks) => reportedNetworks.add(networks);

      void Function(List<DiscoveredNetwork>) capturedBleCallback() =>
          verify(() => bleAdvertisementScanner.startScan(any(), captureAny())).captured.single
              as void Function(List<DiscoveredNetwork>);

      Future<void> emitWifiScanResults() async {
        scannedResultsSink?.success([]);
        await pumpEventQueue();
      }

      setUp(() {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        canGetScannedResultsCode = 1;
        scannedSsids = [];
        scannedResultsSink = null;
        reportedNetworks = [];

        messenger.setMockMethodCallHandler(wifiScanChannel, (call) async {
          return switch (call.method) {
            'canGetScannedResults' => canGetScannedResultsCode,
            'startScan' => true,
            'getScannedResults' =>
              scannedSsids
                  .map((ssid) => {'ssid': ssid, 'bssid': '', 'capabilities': '', 'frequency': 2412, 'level': -50})
                  .toList(),
            _ => null,
          };
        });
        messenger.setMockStreamHandler(
          scannedResultsChannel,
          MockStreamHandler.inline(onListen: (_, sink) => scannedResultsSink = sink),
        );
      });

      tearDown(() async {
        await sut.stopScan();
        messenger.setMockMethodCallHandler(wifiScanChannel, null);
        messenger.setMockStreamHandler(scannedResultsChannel, null);
      });

      test('startScan starts both the wifi and the BLE scan', () async {
        expect(await sut.startScan(onNetworksReported, bleOptions), const WifiSuccess<void>(null));

        verify(() => bleAdvertisementScanner.startScan(bleOptions, any())).called(1);
        expect(scannedResultsSink, isNotNull);
      });

      test('startScan succeeds with only the BLE scan when wifi results are not available', () async {
        canGetScannedResultsCode = 3;

        expect(await sut.startScan(onNetworksReported, bleOptions), const WifiSuccess<void>(null));
        verify(() => bleAdvertisementScanner.startScan(any(), any())).called(1);
      });

      test('startScan succeeds with only the wifi scan when the BLE scan cannot start', () async {
        when(() => bleAdvertisementScanner.startScan(any(), any()))
            .thenAnswer((_) async => const WifiFailure(WifiFailureReason.bluetoothUnavailable));

        expect(await sut.startScan(onNetworksReported, bleOptions), const WifiSuccess<void>(null));
      });

      test('startScan fails with the wifi scan reason when neither scan can start', () async {
        canGetScannedResultsCode = 3;
        when(() => bleAdvertisementScanner.startScan(any(), any()))
            .thenAnswer((_) async => const WifiFailure(WifiFailureReason.bluetoothUnavailable));

        expect(
          await sut.startScan(onNetworksReported, bleOptions),
          isA<WifiFailure<void>>().having((f) => f.reason, 'reason', WifiFailureReason.wifiUnavailable),
        );
      });

      test('startScan without BLE options runs only the wifi scan', () async {
        expect(await sut.startScan(onNetworksReported, null), const WifiSuccess<void>(null));

        verifyNever(() => bleAdvertisementScanner.startScan(any(), any()));
        expect(scannedResultsSink, isNotNull);

        await sut.stopScan();
        verifyNever(() => bleAdvertisementScanner.stopScan());
      });

      test('every update reports the latest results of both scans', () async {
        await sut.startScan(onNetworksReported, bleOptions);
        final bleCallback = capturedBleCallback();

        // the first wifi results are cached ones and are ignored
        scannedSsids = ['net-cached'];
        await emitWifiScanResults();
        expect(reportedNetworks, isEmpty);

        scannedSsids = ['net-wifi'];
        await emitWifiScanResults();
        bleCallback([ble('net-ble')]);
        scannedSsids = ['net-wifi-2'];
        await emitWifiScanResults();

        expect(reportedNetworks, [
          [wifi('net-wifi')],
          [wifi('net-wifi'), ble('net-ble')],
          [wifi('net-wifi-2'), ble('net-ble')],
        ]);
      });

      test('stopScan stops the wifi updates before waiting for the BLE scan to stop', () async {
        final bleStopped = Completer<WifiResult<void>>();
        when(() => bleAdvertisementScanner.stopScan()).thenAnswer((_) => bleStopped.future);
        await sut.startScan(onNetworksReported, bleOptions);
        await emitWifiScanResults();

        final stopped = sut.stopScan();
        scannedSsids = ['net-late'];
        await emitWifiScanResults();
        bleStopped.complete(const WifiSuccess(null));

        expect(await stopped, const WifiSuccess<void>(null));
        expect(reportedNetworks, isEmpty);
      });

      test('stopScan stops the BLE scan and forgets the previous results', () async {
        await sut.startScan(onNetworksReported, bleOptions);
        capturedBleCallback()([ble('net-ble')]);

        await sut.stopScan();
        verify(() => bleAdvertisementScanner.stopScan()).called(1);

        reportedNetworks.clear();
        await sut.startScan(onNetworksReported, bleOptions);
        capturedBleCallback()([ble('net-ble-2')]);

        expect(reportedNetworks, [
          [ble('net-ble-2')],
        ]);
      });
    });

    group('connect', () {
      const permissionChannel = MethodChannel('flutter.baseflow.com/permissions/methods');
      const wifiIotChannel = MethodChannel('wifi_iot');
      const networkInfoChannel = MethodChannel('dev.fluttercommunity.plus/network_info');
      const locationPermission = 3;
      late int permissionStatus;
      late bool? connectResult;
      late String? wifiName;
      late List<MethodCall> wifiIotCalls;

      setUp(() {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        permissionStatus = 1;
        connectResult = true;
        wifiName = '"net"';
        wifiIotCalls = [];

        messenger.setMockMethodCallHandler(permissionChannel, (call) async {
          return switch (call.method) {
            'requestPermissions' => {locationPermission: permissionStatus},
            'checkPermissionStatus' => permissionStatus,
            _ => null,
          };
        });
        messenger.setMockMethodCallHandler(wifiIotChannel, (call) async {
          wifiIotCalls.add(call);
          return switch (call.method) {
            'connect' => connectResult,
            'isEnabled' => true,
            _ => true,
          };
        });
        messenger.setMockMethodCallHandler(networkInfoChannel, (call) async {
          return switch (call.method) {
            'wifiName' => wifiName,
            _ => null,
          };
        });
      });

      tearDown(() {
        messenger.setMockMethodCallHandler(permissionChannel, null);
        messenger.setMockMethodCallHandler(wifiIotChannel, null);
        messenger.setMockMethodCallHandler(networkInfoChannel, null);
      });

      test('succeeds once the device is on the network, comparing without the Android quotes', () async {
        expect(await sut.connect('net', 'secret'), const WifiSuccess<void>(null));

        final connectCall = wifiIotCalls.firstWhere((call) => call.method == 'connect');
        expect(connectCall.arguments['ssid'], 'net');
        expect(connectCall.arguments['password'], 'secret');
        expect(connectCall.arguments['security'], 'WPA');
        expect(wifiIotCalls.where((call) => call.method == 'forceWifiUsage').single.arguments, {'useWifi': true});
      });

      test('fails with permissionDenied when location is not granted', () async {
        permissionStatus = 0;

        expect(
          await sut.connect('net', 'secret'),
          isA<WifiFailure<void>>().having((f) => f.reason, 'reason', WifiFailureReason.permissionDenied),
        );
        expect(wifiIotCalls, isEmpty);
      });

      test('fails with connectionFailed when joining is rejected', () async {
        connectResult = false;

        expect(
          await sut.connect('net', 'secret'),
          isA<WifiFailure<void>>().having((f) => f.reason, 'reason', WifiFailureReason.connectionFailed),
        );
      });

      test('fails with connectionFailed when the device is on another network after joining', () async {
        wifiName = '"other"';

        expect(
          await sut.connect('net', 'secret'),
          isA<WifiFailure<void>>().having((f) => f.reason, 'reason', WifiFailureReason.connectionFailed),
        );
      });

      test('fails with platformError when a plugin throws', () async {
        messenger.setMockMethodCallHandler(networkInfoChannel, (_) async => throw PlatformException(code: 'boom'));

        expect(
          await sut.connect('net', 'secret'),
          isA<WifiFailure<void>>()
              .having((f) => f.reason, 'reason', WifiFailureReason.platformError)
              .having((f) => f.cause, 'cause', isA<PlatformException>()),
        );
      });

      test('disconnect stops forcing wifi usage and leaves the network', () async {
        expect(await sut.disconnect(), const WifiSuccess<void>(null));

        expect(wifiIotCalls.map((call) => call.method), ['forceWifiUsage', 'disconnect']);
        expect(wifiIotCalls.first.arguments, {'useWifi': false});
      });

      test('currentNetwork reports the network without the Android quotes', () async {
        expect(await sut.currentNetwork(), const WifiSuccess<String?>('net'));
      });

      test('currentNetwork keeps the name as is on iOS', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        wifiName = '"net"';

        expect(await sut.currentNetwork(), const WifiSuccess<String?>('"net"'));
      });

      test('currentNetwork reports null when not connected', () async {
        wifiName = null;

        expect(await sut.currentNetwork(), const WifiSuccess<String?>(null));
      });
    });
  });
}
