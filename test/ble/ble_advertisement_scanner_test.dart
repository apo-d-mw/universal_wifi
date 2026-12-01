import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:universal_ble/universal_ble.dart';
import 'package:universal_wifi/src/ble/ble_advertisement_scanner.dart';
import 'package:universal_wifi/universal_wifi.dart';

import 'mock_universal_ble_platform.dart';

void main() {
  late MockUniversalBlePlatform platform;
  late BleAdvertisementScanner sut;
  late List<List<DiscoveredNetwork>> updates;
  final options = testOptions();

  setUpAll(() {
    registerFallbackValue(FakeScanFilter());
  });

  setUp(() {
    platform = MockUniversalBlePlatform();
    UniversalBle.setInstance(platform);
    UniversalBle.timeout = null;

    updates = [];

    when(() => platform.requestPermissions(withAndroidFineLocation: any(named: 'withAndroidFineLocation')))
        .thenAnswer((_) async {});
    when(() => platform.getBluetoothAvailabilityState()).thenAnswer((_) async => AvailabilityState.poweredOn);
    when(
      () => platform.startScan(
        scanFilter: any(named: 'scanFilter'),
        platformConfig: any(named: 'platformConfig'),
      ),
    ).thenAnswer((_) async {});
    when(() => platform.stopScan()).thenAnswer((_) async {});

    sut = BleAdvertisementScanner();
  });

  void emitScanResult(BleDevice device) => platform.onScanResultUpdate?.call(device);

  ScanFilter capturedScanFilter() =>
      verify(() => platform.startScan(scanFilter: captureAny(named: 'scanFilter'))).captured.single as ScanFilter;

  void verifyNoPlatformScan() => verifyNever(
    () => platform.startScan(
      scanFilter: any(named: 'scanFilter'),
      platformConfig: any(named: 'platformConfig'),
    ),
  );

  group('[$BleAdvertisementScanner]', () {
    group('startScan', () {
      test('succeeds and starts the platform scan when preconditions are met', () async {
        final result = await sut.startScan(options, updates.add);

        expect(result, const WifiSuccess<void>(null));
        verify(() => platform.startScan(scanFilter: any(named: 'scanFilter'))).called(1);
      });

      test('filters on the configured manufacturer id', () async {
        await sut.startScan(options, updates.add);

        final scanFilter = capturedScanFilter();
        expect(scanFilter.withManufacturerData.single.companyIdentifier, testManufacturerId);
        expect(scanFilter.withServices, isEmpty);
      });

      test('fails with permissionDenied and does not scan when the permission is refused', () async {
        final exception = UniversalBleException(code: UniversalBleErrorCode.bluetoothUnauthorized, message: 'denied');
        when(() => platform.requestPermissions(withAndroidFineLocation: any(named: 'withAndroidFineLocation')))
            .thenThrow(exception);

        final result = await sut.startScan(options, updates.add);

        expect(result, WifiFailure<void>(WifiFailureReason.permissionDenied, cause: exception));
        verifyNoPlatformScan();
      });

      test('fails with bluetoothUnavailable and does not scan when bluetooth is powered off', () async {
        when(() => platform.getBluetoothAvailabilityState()).thenAnswer((_) async => AvailabilityState.poweredOff);

        final result = await sut.startScan(options, updates.add);

        expect(
          result,
          const WifiFailure<void>(WifiFailureReason.bluetoothUnavailable, cause: AvailabilityState.poweredOff),
        );
        verifyNoPlatformScan();
      });

      test('filters on service UUIDs only when no manufacturer id is given', () async {
        await sut.startScan(testOptions(manufacturerId: null, serviceUuids: [testServiceUuid]), updates.add);

        final scanFilter = capturedScanFilter();
        expect(scanFilter.withServices, [testServiceUuid]);
        expect(scanFilter.withManufacturerData, isEmpty);
      });

      test('passes both the manufacturer id and the service UUIDs to the scan filter', () async {
        await sut.startScan(testOptions(serviceUuids: [testServiceUuid]), updates.add);

        final scanFilter = capturedScanFilter();
        expect(scanFilter.withServices, [testServiceUuid]);
        expect(scanFilter.withManufacturerData.single.companyIdentifier, testManufacturerId);
      });

      test('fails with invalidBleOptions and does not scan without any filter', () async {
        final result = await sut.startScan(testOptions(manufacturerId: null), updates.add);

        expect(result, isA<WifiFailure<void>>().having((f) => f.reason, 'reason', WifiFailureReason.invalidBleOptions));
        verifyNever(() => platform.requestPermissions(withAndroidFineLocation: any(named: 'withAndroidFineLocation')));
        verifyNoPlatformScan();
      });

      test('fails with platformError when the platform scan throws', () async {
        final exception = Exception('scan failed');
        when(
          () => platform.startScan(
            scanFilter: any(named: 'scanFilter'),
            platformConfig: any(named: 'platformConfig'),
          ),
        ).thenThrow(exception);

        final result = await sut.startScan(options, updates.add);

        expect(result, WifiFailure<void>(WifiFailureReason.platformError, cause: exception));
      });
    });

    group('scan results', () {
      test('maps an advertisement to the ssid returned by the decoder', () async {
        await sut.startScan(options, updates.add);

        emitScanResult(bleDeviceWith(payload: 'ABCDEFGH'));

        expect(updates.last, [bleNetwork('device-ABCDEFGH')]);
      });

      test('reports each distinct device once, keeping previously seen ones', () async {
        await sut.startScan(options, updates.add);

        emitScanResult(bleDeviceWith(payload: 'AAAAAAAA'));
        emitScanResult(bleDeviceWith(payload: 'BBBBBBBB'));

        expect(updates.last, [bleNetwork('device-AAAAAAAA'), bleNetwork('device-BBBBBBBB')]);
      });

      test('does not duplicate a device that advertises repeatedly', () async {
        await sut.startScan(options, updates.add);

        final device = bleDeviceWith(payload: 'ABCDEFGH');
        emitScanResult(device);
        emitScanResult(device);

        expect(updates, everyElement([bleNetwork('device-ABCDEFGH')]));
      });

      test('does not report again when a known device re-advertises', () async {
        await sut.startScan(options, updates.add);

        final device = bleDeviceWith(payload: 'ABCDEFGH');
        emitScanResult(device);
        emitScanResult(device);

        expect(updates.length, 1);
      });

      test('ignores an advertisement the decoder rejects', () async {
        await sut.startScan(options, updates.add);

        emitScanResult(bleDeviceWith(payload: 'AB'));

        expect(updates, isEmpty);
      });

      test('ignores an advertisement without the expected manufacturer data', () async {
        await sut.startScan(options, updates.add);

        emitScanResult(bleDeviceWith(payload: 'ABCDEFGH', companyId: otherManufacturerId));

        expect(updates, isEmpty);
      });

      test('uses the first payload when a company id appears more than once', () async {
        await sut.startScan(options, updates.add);

        emitScanResult(
          BleDevice(
            deviceId: 'device-id',
            name: null,
            manufacturerDataList: [
              ManufacturerData(testManufacturerId, Uint8List.fromList('FIRST123'.codeUnits)),
              ManufacturerData(testManufacturerId, Uint8List.fromList('SECOND12'.codeUnits)),
            ],
          ),
        );

        expect(updates.last, [bleNetwork('device-FIRST123')]);
      });

      test('hands the whole advertisement to the decoder', () async {
        final advertisements = <BleAdvertisement>[];
        await sut.startScan(
          testOptions(
            manufacturerId: null,
            serviceUuids: [testServiceUuid],
            decoder: (advertisement) {
              advertisements.add(advertisement);
              final serviceData = advertisement.serviceData[testServiceUuid];
              return serviceData == null ? null : ascii.decode(serviceData);
            },
          ),
          updates.add,
        );

        emitScanResult(
          BleDevice(
            deviceId: 'device-id',
            name: 'sensor',
            services: [testServiceUuid],
            manufacturerDataList: [
              ManufacturerData(otherManufacturerId, Uint8List.fromList([1, 2])),
            ],
            serviceData: {testServiceUuid: Uint8List.fromList('net-1'.codeUnits)},
          ),
        );

        final advertisement = advertisements.single;
        expect(advertisement.name, 'sensor');
        expect(advertisement.serviceUuids, [testServiceUuid]);
        expect(advertisement.manufacturerData[otherManufacturerId], [1, 2]);
        expect(advertisement.serviceData[testServiceUuid], 'net-1'.codeUnits);
        expect(updates.last, [bleNetwork('net-1')]);
      });
    });

    group('freshness', () {
      final untilDropped = options.freshnessTimeout + options.freshnessCheckInterval;

      test('drops a device that stopped advertising for longer than the timeout', () {
        fakeAsync((async) {
          sut.startScan(options, updates.add);
          async.flushMicrotasks();

          emitScanResult(bleDeviceWith(payload: 'AAAAAAAA'));
          expect(updates.last, [bleNetwork('device-AAAAAAAA')]);

          async.elapse(untilDropped);

          expect(updates.last, isEmpty);
        });
      });

      test('keeps a device that keeps advertising', () {
        fakeAsync((async) {
          sut.startScan(options, updates.add);
          async.flushMicrotasks();

          final device = bleDeviceWith(payload: 'AAAAAAAA');

          for (var i = 0; i < 4; i++) {
            emitScanResult(device);
            async.elapse(options.freshnessTimeout ~/ 2);
          }

          expect(updates.last, [bleNetwork('device-AAAAAAAA')]);
        });
      });

      test('drops only the stale device and keeps the fresh one', () {
        fakeAsync((async) {
          sut.startScan(options, updates.add);
          async.flushMicrotasks();

          emitScanResult(bleDeviceWith(payload: 'AAAAAAAA'));
          async.elapse(options.freshnessTimeout ~/ 2);
          emitScanResult(bleDeviceWith(payload: 'BBBBBBBB'));

          async.elapse(untilDropped - options.freshnessTimeout ~/ 2);

          expect(updates.last, [bleNetwork('device-BBBBBBBB')]);
        });
      });

      test('reports the shrunken list without waiting for another advertisement', () {
        fakeAsync((async) {
          sut.startScan(options, updates.add);
          async.flushMicrotasks();

          emitScanResult(bleDeviceWith(payload: 'AAAAAAAA'));
          final updateCountAfterAdvertisement = updates.length;

          async.elapse(untilDropped);

          expect(updates.length, greaterThan(updateCountAfterAdvertisement));
        });
      });

      test('stays quiet while a sweep finds nothing to drop', () {
        fakeAsync((async) {
          sut.startScan(options, updates.add);
          async.flushMicrotasks();

          emitScanResult(bleDeviceWith(payload: 'AAAAAAAA'));
          final updateCountAfterAdvertisement = updates.length;

          async.elapse(options.freshnessCheckInterval);

          expect(updates.length, updateCountAfterAdvertisement);
        });
      });

      test('drops several devices that go stale at the same time', () {
        fakeAsync((async) {
          sut.startScan(options, updates.add);
          async.flushMicrotasks();

          emitScanResult(bleDeviceWith(payload: 'AAAAAAAA'));
          emitScanResult(bleDeviceWith(payload: 'BBBBBBBB'));
          emitScanResult(bleDeviceWith(payload: 'CCCCCCCC'));

          async.elapse(untilDropped);

          expect(updates.last, isEmpty);
        });
      });

      test('uses the freshness timings from the options', () {
        fakeAsync((async) {
          const shortOptions = BleScanOptions(
            manufacturerId: testManufacturerId,
            ssidFromAdvertisement: testDecoder,
            freshnessTimeout: Duration(seconds: 2),
            freshnessCheckInterval: Duration(seconds: 1),
          );
          sut.startScan(shortOptions, updates.add);
          async.flushMicrotasks();

          emitScanResult(bleDeviceWith(payload: 'AAAAAAAA'));
          async.elapse(const Duration(seconds: 4));

          expect(updates.last, isEmpty);
        });
      });
    });

    group('stopScan', () {
      test('stops the platform scan', () async {
        await sut.startScan(options, updates.add);

        final result = await sut.stopScan();

        expect(result, const WifiSuccess<void>(null));
        verify(() => platform.stopScan()).called(1);
      });

      test('forgets the devices discovered so far', () async {
        await sut.startScan(options, updates.add);
        emitScanResult(bleDeviceWith(payload: 'AAAAAAAA'));

        await sut.stopScan();
        await sut.startScan(options, updates.add);
        emitScanResult(bleDeviceWith(payload: 'BBBBBBBB'));

        expect(updates.last, [bleNetwork('device-BBBBBBBB')]);
      });

      test('stops the freshness timer', () {
        fakeAsync((async) {
          sut.startScan(options, updates.add);
          async.flushMicrotasks();
          emitScanResult(bleDeviceWith(payload: 'AAAAAAAA'));

          sut.stopScan();
          async.flushMicrotasks();
          final updateCount = updates.length;

          async.elapse(const Duration(seconds: 30));

          expect(updates.length, updateCount);
          expect(async.periodicTimerCount, 0);
        });
      });

      test('fails with platformError when the platform stop throws', () async {
        await sut.startScan(options, updates.add);
        final exception = Exception('stop failed');
        when(() => platform.stopScan()).thenThrow(exception);

        expect(await sut.stopScan(), WifiFailure<void>(WifiFailureReason.platformError, cause: exception));
      });

      test('fails with platformError when the platform stop throws a non-bluetooth BLE error', () async {
        await sut.startScan(options, updates.add);
        final exception = UniversalBleException(code: UniversalBleErrorCode.failed, message: 'stop failed');
        when(() => platform.stopScan()).thenThrow(exception);

        expect(await sut.stopScan(), WifiFailure<void>(WifiFailureReason.platformError, cause: exception));
      });

      test('succeeds without touching the platform when no scan was started', () async {
        expect(await sut.stopScan(), const WifiSuccess<void>(null));
        verifyNever(() => platform.stopScan());
      });

      test('succeeds without touching the platform when the scan failed to start because bluetooth is off', () async {
        when(() => platform.getBluetoothAvailabilityState()).thenAnswer((_) async => AvailabilityState.poweredOff);
        await sut.startScan(options, updates.add);

        expect(await sut.stopScan(), const WifiSuccess<void>(null));
        verifyNever(() => platform.stopScan());
      });

      test('succeeds when bluetooth was turned off during the scan', () async {
        await sut.startScan(options, updates.add);
        when(() => platform.stopScan()).thenThrow(
          UniversalBleException(code: UniversalBleErrorCode.bluetoothNotEnabled, message: 'Bluetooth not enabled'),
        );

        expect(await sut.stopScan(), const WifiSuccess<void>(null));
      });

      test('stops the platform scan only once when called twice', () async {
        await sut.startScan(options, updates.add);

        await sut.stopScan();
        await sut.stopScan();

        verify(() => platform.stopScan()).called(1);
      });
    });
  });
}
