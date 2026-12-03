import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Канал связи с устройством: настоящий WebSocket-прокси или демо.
abstract class DeviceLink {
  Future<void> open();
  Stream<String> get messages;
  void send(String data);
  Future<void> close();
}

class WsLink implements DeviceLink {
  WsLink(this.url);
  final String url;
  WebSocketChannel? _ch;

  @override
  Future<void> open() async {
    final ch = WebSocketChannel.connect(Uri.parse(url));
    _ch = ch;
    await ch.ready;
  }

  @override
  Stream<String> get messages => _ch!.stream.map((e) => e.toString());

  @override
  void send(String data) => _ch?.sink.add(data);

  @override
  Future<void> close() async {
    await _ch?.sink.close();
  }
}

class DemoLink implements DeviceLink {
  final _ctl = StreamController<String>();
  late final DemoDevice dev = DemoDevice(_emit);

  void _emit(String type, Map<String, dynamic> data) {
    final s = jsonEncode({'type': type, 'data': data});
    Timer(const Duration(milliseconds: 20), () {
      if (!_ctl.isClosed) _ctl.add(s);
    });
  }

  @override
  Future<void> open() => Future.delayed(const Duration(milliseconds: 500));

  @override
  Stream<String> get messages => _ctl.stream;

  @override
  void send(String data) => dev.handle(data);

  @override
  Future<void> close() async {
    dev.dispose();
    await _ctl.close();
  }
}

typedef Emit = void Function(String type, Map<String, dynamic> data);

class DemoFlight {
  double t = 0, alt = 1200, v = 0, x = 0, y = 0;
  bool rec = true, landed = false, open = false;
}

/// Симулятор устройства (аналог DemoSocket из HTML-версии).
class DemoDevice {
  DemoDevice(this.emit);
  static DemoFlight? shared;

  final Emit emit;
  DemoFlight? f = shared;
  bool search = false;
  int? ts;
  Timer? iv;
  final _rnd = Random();

  double _r() => _rnd.nextDouble() - .5;

  /// Прогоняет полный полёт мгновенно и отдаёт все события в [emit].
  static void seed(Emit emit) {
    final d = DemoDevice(emit);
    final fl = DemoFlight();
    d.f = fl;
    d.ts = DateTime.now().millisecondsSinceEpoch - 120000;
    for (var i = 0; fl.alt > 0 && i < 5000; i++) {
      d.ts = d.ts! + 100;
      d.tick();
    }
    shared = fl;
    d.handle(jsonEncode({
      'type': 'COMMAND',
      'data': {'command': 'GET_WIND'}
    }));
  }

  void dispose() => iv?.cancel();

  void status() {
    final fl = f;
    emit('STATUS_UPDATE', {
      'recording': fl?.rec ?? false,
      'landed': fl?.landed ?? false,
      'search_mode': search,
    });
  }

  List<double> wind(double a) => [3 + a / 200, 250 + a / 30];

  void gps() {
    final x = f?.x ?? 0, y = f?.y ?? 0;
    emit('GPS_UPDATE', {
      'valid': true,
      'satellites': 9,
      'latitude': 56.8527 + y / 111320,
      'longitude': 53.2115 + x / (111320 * cos(0.992)),
    });
  }

  void stop([bool landed = false]) {
    iv?.cancel();
    final fl = f;
    if (fl != null) {
      fl.rec = false;
      fl.landed = landed;
    }
    status();
  }

  void handle(String raw) {
    final m = jsonDecode(raw) as Map;
    final Map data = m['data'] is Map ? m['data'] as Map : {};
    if (m['type'] == 'CONFIG') {
      emit('CONNECTION_STATUS',
          {'connected': true, 'ip': data['gsmIp'], 'port': data['gsmPort']});
      return;
    }
    final c = (data['command'] ?? '').toString();
    const logs = {
      'SIGNAL_ON': 'Сигнал включён',
      'SIGNAL_OFF': 'Сигнал выключен',
      'CALIBRATE_ZERO': 'Высота обнулена',
      'CHECK_CALIBRATION': 'Калибровка в норме',
      'GET_TRAJECTORY': 'Траектория передана',
    };
    if (c == 'START_RECORDING') {
      stop();
      search = false;
      f = DemoFlight();
      iv = Timer.periodic(const Duration(milliseconds: 100), (_) => tick());
      status();
    } else if (c == 'STOP_RECORDING') {
      stop();
    } else if (c == 'GET_GPS') {
      gps();
    } else if (c == 'GET_STATUS') {
      status();
    } else if (c == 'START_SEARCH' || c == 'STOP_SEARCH') {
      search = c == 'START_SEARCH';
      status();
    } else if (c == 'GET_WIND') {
      emit('WIND_PROFILE', {
        'profile': [0, 1, 2, 3, 4, 5].map((i) {
          final w = wind(i * 200 + 100.0);
          return {
            'altitude_start': i * 200,
            'altitude_end': i * 200 + 200,
            'speed_avg': w[0],
            'direction_avg': w[1] % 360,
            'samples': 40 + i * 7,
          };
        }).toList()
      });
    } else if (RegExp(r'^CALIBRATE_(MPU|MAG|ALL)$').hasMatch(c)) {
      Timer(const Duration(milliseconds: 900), () {
        emit('CALIBRATION_RESULT', {'success': true, 'type': c.substring(10)});
      });
    }
    final lg = logs[c];
    if (lg != null) emit('LOG', {'message': lg, 'type': 'success'});
  }

  void tick() {
    final fl = f;
    if (fl == null) return;
    const dt = 0.1;
    fl.t += dt;
    if (!fl.open && fl.alt <= 600) {
      fl.open = true;
      emit('LOG', {'message': 'Парашют раскрылся', 'type': 'success'});
    }
    fl.v = fl.open ? fl.v + (6 - fl.v) * dt * 1.2 : min(fl.v + 9.8 * dt, 48.0);
    fl.alt = max(0.0, fl.alt - fl.v * dt);
    final w = wind(fl.alt);
    final d = w[1];
    final sp = w[0] + _r();
    final a = (d + _r() * 8) * pi / 180;
    final wx = sp * sin(a), wy = sp * cos(a);
    final o = fl.open;
    if (o) {
      fl.x += wx * dt;
      fl.y += wy * dt;
    }
    final sw = o ? 3.0 : 25.0;
    final land = fl.alt <= 0;
    final p = <String, dynamic>{
      'timestamp': (ts ?? DateTime.now().millisecondsSinceEpoch).toDouble(),
      'altitude': fl.alt * 100,
      'velocity': -fl.v * 100,
      'wind_speed': sp * 100,
      'wind_direction': d % 360,
      'wind_speed_x': wx * 10,
      'wind_speed_y': wy * 10,
      'temperature': 15 - fl.alt * .0065 + _r() * .2,
      'humidity': 55 + _r() * 2,
      'pressure': 1013 * exp(-fl.alt / 8400),
      'magnetic_field': 48 + _r(),
      'ax': _r() * (o ? 2 : 8),
      'ay': _r() * (o ? 2 : 8),
      'az': (o ? 9.8 : .5) + _r() * 2,
      'roll': sin(fl.t) * sw,
      'pitch': cos(fl.t * .8) * sw,
      'yaw': (fl.t * (o ? 6 : 40)) % 360,
      'status': o ? 1 : 0,
      // CubeSat demo bus telemetry (synthetic until a real OBC gateway is connected).
      'battery_voltage': 7.4 + _r() * .08,
      'battery_current': .35 + _r() * .04,
      'battery_percent': 82 + _r() * 1.5,
      'solar_voltage': 8.1 + _r() * .2,
      'solar_current': .62 + _r() * .05,
      'board_temperature': 28 + _r() * 1.2,
      'cpu_temperature': 41 + _r() * 1.5,
      'cpu_load': 18 + _r() * 8,
      'memory_load': 36 + _r() * 3,
      'rssi': -74 + _r() * 3,
      'packet_loss': max(0, _r() * 1.2),
      'orbit_period': 94.6,
      'altitude_orbit': 525 + _r() * 1.5,
      'inclination': 97.6,
      'latitude': 56.8527 + fl.y / 111320,
      'longitude': 53.2115 + fl.x / (111320 * cos(0.992)),
    };
    emit('TRAJECTORY_UPDATE', {...p, 'point': p, 'complete': land});
    if ((fl.t * 10).round() % 10 == 0 || land) gps();
    if (land) {
      stop(true);
      emit('LOG', {'message': 'Приземление', 'type': 'success'});
    }
  }
}
