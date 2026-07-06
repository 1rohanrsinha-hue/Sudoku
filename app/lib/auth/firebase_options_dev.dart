// TODO(accounts): dev-only, emulator-targeted Firebase config. Every value
// below is a well-formed but fake placeholder — the demo-sudoku-app project
// ID is auto-authorized by the Firebase Local Emulator Suite and requires no
// real Firebase project. `flutterfire configure` overwrites this file
// wholesale once a real project exists.
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';

const devFirebaseOptions = FirebaseOptions(
  apiKey: 'AIzaSyDEMO0000000000000000000000000',
  appId: '1:000000000000:ios:0000000000000000',
  messagingSenderId: '000000000000',
  projectId: 'demo-sudoku-app',
);

// TODO(dev): the Mac's LAN IP, for reaching the emulator from a physical
// device. The iOS Simulator can use 'localhost' (it shares the Mac's
// network stack), but a physical device cannot — 'localhost' on-device
// means the device itself, not the Mac. Update this whenever the Mac's IP
// changes (new network, DHCP renewal, etc.). Find it with:
//   ipconfig getifaddr en0
// run in a terminal on the Mac that's running `firebase emulators:start`.
const _devMacLanIp = '192.168.1.100';

bool get _isSimulator =>
    Platform.isIOS &&
    Platform.environment.containsKey('SIMULATOR_DEVICE_NAME');

// 'localhost' on the iOS Simulator, the hardcoded LAN IP above on a
// physical iOS device. Android emulator would need '10.0.2.2' instead —
// not handled here, since the active debug target right now is iOS only.
//
// Known limitation (device-verified, iOS 26): the LAN-IP path is only
// reachable in PROFILE mode on a physical device — debug mode (JIT) crashes
// with EXC_BAD_ACCESS on Firebase's native init, a Flutter/Dart-VM bug
// (flutter#184254 / flutter#184533), not something this file or main()
// causes or can fix. Confirmed: simulator debug works, phone profile works,
// only phone DEBUG crashes. Day-to-day dev happens on the simulator; use
// profile mode on the phone for on-device testing against this LAN IP.
String get emulatorHost => _isSimulator ? 'localhost' : _devMacLanIp;
