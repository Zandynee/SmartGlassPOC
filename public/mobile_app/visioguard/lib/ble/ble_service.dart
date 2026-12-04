// The real glasses over Bluetooth LE (flutter_blue_plus). Implements [GlassesLink],
// so the app talks to it exactly like to the virtual SimGlasses.
//
//   scan → connect → MTU 247 → discover → subscribe tof/imu/ppg/state
//        → READ stateChar once (so the app resumes whatever the glasses are doing)
//
// Emits raw JSON strings per sensor characteristic, the firmware state
// (stateChar: notify + the read above), and link changes. Commands are one
// byte written to cmdChar (see [GlassCmd]).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/ble_config.dart';
import 'glasses_link.dart';

class BleService implements GlassesLink {
  BluetoothDevice? _device;
  BluetoothCharacteristic? _cmd;

  final _imu = StreamController<String>.broadcast();
  final _tof = StreamController<String>.broadcast();
  final _ppg = StreamController<String>.broadcast();
  final _state = StreamController<GlassesState>.broadcast();
  final _link = StreamController<BleLink>.broadcast();
  final _subs = <StreamSubscription>[];

  bool _userDisconnect = false;
  bool _ready = false; // true only once all subscriptions are set up

  @override
  Stream<String> get imu => _imu.stream;
  @override
  Stream<String> get tof => _tof.stream;
  @override
  Stream<String> get ppg => _ppg.stream;
  @override
  Stream<GlassesState> get state => _state.stream;
  @override
  Stream<BleLink> get link => _link.stream;

  /// True while WE are tearing the link down (so it isn't reported as a drop).
  @override
  bool get wasUserDisconnect => _userDisconnect;

  // ── permissions / adapter ───────────────────

  Future<void> _ensurePermissions() async {
    final res = await [Permission.bluetoothScan, Permission.bluetoothConnect].request();
    if (res.values.any((s) => !s.isGranted)) {
      throw 'Izin Bluetooth ditolak. Aktifkan di Pengaturan aplikasi.';
    }
  }

  Future<void> _ensureAdapterOn() async {
    if (await FlutterBluePlus.adapterState.first != BluetoothAdapterState.on) {
      if (Platform.isAndroid) await FlutterBluePlus.turnOn();
    }
  }

  // ── connect / reconnect ─────────────────────

  @override
  Future<void> connect() async {
    _userDisconnect = false;
    try {
      await _ensurePermissions();
      await _ensureAdapterOn();
      await _attach(await _scan());
    } catch (e) {
      await _abort();
      rethrow;
    }
  }

  /// After an unexpected drop: try the known device directly first (fast),
  /// fall back to a full scan. Throws if both fail; the caller retries.
  @override
  Future<void> reconnect() async {
    _userDisconnect = false;
    final known = _device;
    try {
      await _ensurePermissions();
      await _ensureAdapterOn();
      if (known != null) {
        try {
          await _attach(known, timeout: const Duration(seconds: 8));
          return;
        } catch (_) {
          _cleanup();
          try {
            await known.disconnect();
          } catch (_) {}
        }
      }
      await _attach(await _scan());
    } catch (e) {
      await _abort();
      rethrow;
    }
  }

  /// Scan (~8 s, stops early when found).
  Future<BluetoothDevice> _scan() async {
    _link.add(BleLink.scanning);
    ScanResult? found;
    final scanSub = FlutterBluePlus.onScanResults.listen((list) {
      if (list.isNotEmpty && found == null) {
        found = list.last;
        FlutterBluePlus.stopScan();
      }
    });
    await FlutterBluePlus.startScan(
      // If your firmware advertises the 128-bit service UUID instead of the
      // name, swap this for: withServices: [BleConfig.service]
      withNames: [BleConfig.deviceName],
      timeout: const Duration(seconds: 8),
    );
    await FlutterBluePlus.isScanning.where((s) => !s).first;
    await scanSub.cancel();

    final f = found;
    if (f == null) {
      throw 'VisioGuard tidak ditemukan. Pastikan kacamata menyala dan lokasi/Bluetooth aktif.';
    }
    return f.device;
  }

  /// connect → MTU → discover → subscribe → read state → announce "connected".
  Future<void> _attach(BluetoothDevice device, {Duration timeout = const Duration(seconds: 15)}) async {
    _device = device;
    _link.add(BleLink.connecting);
    await device.connect(timeout: timeout, autoConnect: false);

    // The PPG packet (~210 bytes of JSON) is far longer than the default 20-byte ATT payload.
    if (Platform.isAndroid) {
      try {
        await device.requestMtu(247);
      } catch (_) {/* not fatal */}
    }

    _subs.add(device.connectionState.listen((s) {
      if (s == BluetoothConnectionState.disconnected && _ready) {
        _cleanup();
        _link.add(BleLink.disconnected);
      }
    }));

    final services = await device.discoverServices();
    final svc = services.firstWhere(
      (s) => s.uuid == BleConfig.service,
      orElse: () => throw 'Service VisioGuard tidak ditemukan pada perangkat.',
    );

    BluetoothCharacteristic ch(Guid uuid) => svc.characteristics.firstWhere(
          (c) => c.uuid == uuid,
          orElse: () => throw 'Karakteristik $uuid tidak ditemukan.',
        );

    Future<void> subscribe(Guid uuid, StreamController<String> out) async {
      final c = ch(uuid);
      await c.setNotifyValue(true);
      _subs.add(c.onValueReceived.listen(
        (bytes) => out.add(utf8.decode(bytes, allowMalformed: true)),
      ));
    }

    await subscribe(BleConfig.tof, _tof);
    await subscribe(BleConfig.imu, _imu);
    await subscribe(BleConfig.ppg, _ppg);

    // state: notify on change …
    final stateChar = ch(BleConfig.state);
    await stateChar.setNotifyValue(true);
    _subs.add(stateChar.onValueReceived.listen(_emitState));

    _cmd = ch(BleConfig.cmd);

    _ready = true;
    _link.add(BleLink.connected);

    // … plus one explicit read, so a (re)connect resumes the glasses' current state.
    try {
      _emitState(await stateChar.read());
    } catch (_) {/* the next notification will carry it */}
  }

  void _emitState(List<int> bytes) {
    final g = parseGlassesState(utf8.decode(bytes, allowMalformed: true));
    if (g != GlassesState.unknown) _state.add(g); // ignores the boot-time "{}" placeholder
  }

  Future<void> _abort() async {
    _cleanup();
    try {
      await _device?.disconnect();
    } catch (_) {}
    _link.add(BleLink.disconnected);
  }

  // ── commands ────────────────────────────────

  /// Write one byte to cmdChar. Throws if the link is not ready.
  @override
  Future<void> sendCommand(int cmd) async {
    final c = _cmd;
    if (c == null || !_ready) throw 'Kacamata belum terhubung.';
    await c.write(
      [cmd],
      withoutResponse: !c.properties.write && c.properties.writeWithoutResponse,
    );
  }

  // ── teardown ────────────────────────────────

  @override
  Future<void> disconnect() async {
    _userDisconnect = true;
    _cleanup();
    try {
      await _device?.disconnect();
    } catch (_) {/* may already be gone */}
    _link.add(BleLink.disconnected);
  }

  void _cleanup() {
    _ready = false;
    _cmd = null;
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
  }

  @override
  void dispose() {
    _cleanup();
    _imu.close();
    _tof.close();
    _ppg.close();
    _state.close();
    _link.close();
  }
}
