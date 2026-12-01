import 'package:flutter/foundation.dart';

enum WifiFailureReason {
  /// The current platform is not Android, iOS or Windows.
  unsupportedPlatform,

  /// A scan was started on iOS without `BleScanOptions`.
  bleOptionsRequired,

  /// `BleScanOptions` were given with neither a manufacturer id nor service UUIDs.
  invalidBleOptions,

  /// Location (connect) or Bluetooth (BLE scan) permission was not granted.
  permissionDenied,

  /// Bluetooth is off or not available.
  bluetoothUnavailable,

  /// Wi-Fi scan results are not available (Android) or there is no WLAN interface (Windows).
  wifiUnavailable,

  /// Joining was rejected, or the device is not on the requested network after joining.
  connectionFailed,

  /// An unexpected exception or a non-zero platform return code, see [WifiFailure.cause].
  platformError,
}

/// The outcome of every public call. The package never throws.
@immutable
sealed class WifiResult<T> {
  bool get isSuccess => this is WifiSuccess<T>;

  const WifiResult();
}

final class WifiSuccess<T> extends WifiResult<T> {
  final T value;

  const WifiSuccess(this.value);

  @override
  bool operator ==(Object other) => other is WifiSuccess<T> && other.value == value;

  @override
  int get hashCode => Object.hash(WifiSuccess, value);

  @override
  String toString() => 'WifiSuccess($value)';
}

final class WifiFailure<T> extends WifiResult<T> {
  final WifiFailureReason reason;

  /// The original exception, platform return code or a detail message, so the app can log it.
  final Object? cause;

  const WifiFailure(this.reason, {this.cause});

  @override
  bool operator ==(Object other) => other is WifiFailure<T> && other.reason == reason && other.cause == cause;

  @override
  int get hashCode => Object.hash(WifiFailure, reason, cause);

  @override
  String toString() => 'WifiFailure(${reason.name}${cause == null ? '' : ', cause: $cause'})';
}
