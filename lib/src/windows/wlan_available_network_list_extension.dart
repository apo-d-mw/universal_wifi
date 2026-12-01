import 'dart:ffi';

import 'package:win32/win32.dart';

extension WlanListPointerExtension on Pointer<WLAN_AVAILABLE_NETWORK_LIST> {
  List<WLAN_AVAILABLE_NETWORK> get network {
    final networks = <WLAN_AVAILABLE_NETWORK>[];

    // the array starts after dwNumberOfItems and dwIndex
    final ptr = Pointer<WLAN_AVAILABLE_NETWORK>.fromAddress(address + sizeOf<Uint32>() + sizeOf<Uint32>());

    for (var i = 0; i < ref.dwNumberOfItems; i++) {
      final network = (ptr + i).ref;
      networks.add(network);
    }

    return networks;
  }
}
