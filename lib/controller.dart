import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show Rect;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'link.dart';
import 'models.dart';

class AppController extends ChangeNotifier {
  late SharedPreferences _prefs;
  String pref(String k, [String d = '']) => _prefs.getString(k) ?? d;
  Future<void> setPref(String k, String v) => _prefs.setString(k, v);
  bool get isDemo => pref('proxy').trim().isEmpty;

  // состояние
  List<TPoint> traj = [];
  int deploy = -1;
  List<WindRow> wind = [];
  String xAxis = 'time';
  LatLng? gps, user;
  List<LatLng> track = [];
  Map<String, double> last = {};
  List<LogEntry> logs = [];
  bool on = false, connecting = false;
  Phase phase = Phase.off;
  String ip = '192.168.1.100', port = '8080';
  final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.system);

  DeviceLink? link;
  StreamSubscription<String>? _sub;
  Timer? _timer, _throttle;
  int lastUpdate = 0;
  bool dirty = false;

  String get stateLabel => phaseText[phase]![0];

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    ip = pref('ip', '192.168.1.100');
    port = pref('port', '8080');
    final th = pref('theme');
    themeMode.value = th == 'dark'
        ? ThemeMode.dark
        : th == 'light'
            ? ThemeMode.light
            : ThemeMode.system;
    _throttle = Timer.periodic(const Duration(milliseconds: 400), (_) {
      if (dirty) {
        dirty = false;
        notifyListeners();
      }
    });
    unawaited(locate());
    if (isDemo) {
      seedDemo();
      unawaited(connect(ip, port, auto: true));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _throttle?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  void refresh() => notifyListeners();

  Future<void> setDark(bool dark) async {
    themeMode.value = dark ? ThemeMode.dark : ThemeMode.light;
    await setPref('theme', dark ? 'dark' : 'light');
    notifyListeners();
  }

  // ---------- журнал ----------
  void log(String msg, [String type = 'info']) {
    logs.add(LogEntry(DateTime.now(), msg, type));
    if (logs.length > 100) logs.removeAt(0);
    notifyListeners();
  }

  // ---------- показания ----------
  void setMetrics(Map d) {
    double? g(String k) => numOf(d[k]);
    void put(String k, double? v) {
      if (v != null && v.isFinite) last[k] = v;
    }

    final a = g('altitude');
    put('alt', a == null ? null : a / 100);
    final v = g('velocity');
    put('vel', v == null ? null : v.abs() / 100);
    final w = g('wind_speed');
    put('ws', w == null ? null : w / 100);
    put('wd', g('wind_direction'));
    put('t', g('temperature'));
    put('h', g('humidity'));
    put('p', g('pressure'));
    put('mf', g('magnetic_field'));
    put('sat', g('satellites'));
    for (final k in ['battery_voltage','battery_current','battery_percent','solar_voltage','solar_current','board_temperature','cpu_temperature','cpu_load','memory_load','rssi','packet_loss','orbit_period','altitude_orbit','inclination','latitude','longitude']) {
      put(k, g(k));
    }
  }

  void applyStatus(Map s) {
    phase = !on
        ? Phase.off
        : s['landed'] == true
            ? Phase.land
            : s['recording'] == true
                ? Phase.rec
                : s['search_mode'] == true
                    ? Phase.search
                    : Phase.idle;
    notifyListeners();
  }

  void setConnected(bool v) {
    on = v;
    connecting = false;
    applyStatus({});
  }

  void setXAxis(String k) {
    xAxis = k;
    notifyListeners();
  }

  // ---------- команды ----------
  void send(String command) {
    final l = link;
    if (!on || l == null) {
      log('Нет подключения к устройству', 'error');
      return;
    }
    if (command == 'START_RECORDING') resetFlight();
    log('Команда: $command');
    l.send(jsonEncode({
      'type': 'COMMAND',
      'data': {'command': command}
    }));
  }

  Future<void> connect(String ipText, String portText,
      {bool auto = false}) async {
    if (on) {
      final l = link;
      if (l != null) unawaited(l.close());
      _onClosed();
      return;
    }
    if (connecting) return;
    final ipV = ipText.trim();
    final portV = int.tryParse(portText.trim());
    if (ipV.isEmpty || portV == null || portV <= 0) {
      log('Введите IP и порт GSM-модуля', 'error');
      return;
    }
    ip = ipV;
    port = '$portV';
    await setPref('ip', ip);
    await setPref('port', port);
    connecting = true;
    notifyListeners();

    final demo = isDemo;
    final l = demo ? DemoLink() : WsLink(pref('proxy').trim());
    try {
      await l.open();
    } catch (e) {
      connecting = false;
      log('Ошибка подключения к прокси', 'error');
      return;
    }
    link = l;
    _sub = l.messages.listen(
      _onMsg,
      onDone: _onClosed,
      onError: (Object _) {
        log('Ошибка подключения к прокси', 'error');
        _onClosed();
      },
    );
    l.send(jsonEncode({
      'type': 'CONFIG',
      'data': {'gsmIp': ipV, 'gsmPort': portV}
    }));
    setConnected(true);
    log(demo ? 'Подключено к демо-устройству' : 'Подключено к прокси', 'success');
    if (auto) send('GET_STATUS');
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      send('GET_STATUS');
      if (lastUpdate > 0 &&
          DateTime.now().millisecondsSinceEpoch - lastUpdate > 10000) {
        log('Нет данных траектории более 10 с', 'warning');
        lastUpdate = 0;
      }
    });
  }

  void _onClosed() {
    if (link == null) return;
    link = null;
    _timer?.cancel();
    _sub?.cancel();
    _sub = null;
    setConnected(false);
    log('Соединение закрыто', 'warning');
  }

  void _onMsg(String raw) {
    try {
      final m = jsonDecode(raw);
      _handle(m['type']?.toString(), m['data']);
    } catch (e) {
      log('Не удалось разобрать сообщение устройства', 'error');
    }
  }

  void _handle(String? type, dynamic data) {
    final Map<String, dynamic> d =
        data is Map ? Map<String, dynamic>.from(data) : {};
    switch (type) {
      case 'CONNECTION_STATUS':
        if (d['connected'] == true) {
          log('GSM-модуль ${d['ip']}:${d['port']} на связи', 'success');
        } else {
          log('GSM-модуль недоступен: ${d['error']}', 'error');
        }
        break;
      case 'TRAJECTORY_UPDATE':
        lastUpdate = DateTime.now().millisecondsSinceEpoch;
        setMetrics(d);
        final List pts = d['points'] is List
            ? d['points'] as List
            : (d['point'] != null ? [d['point']] : []);
        for (final p in pts) {
          if (p is Map) addPoint(TPoint.fromMap(p));
        }
        dirty = true;
        if (d['complete'] == true) log('Траектория завершена', 'success');
        break;
      case 'GPS_UPDATE':
        if (d['valid'] != true) return;
        final lat = numOf(d['latitude']), lon = numOf(d['longitude']);
        if (lat == null || lon == null) return;
        gps = LatLng(lat, lon);
        last['sat'] = numOf(d['satellites']) ?? 0;
        setDevice(lat, lon);
        log('GPS: ${lat.toStringAsFixed(6)}, ${lon.toStringAsFixed(6)}');
        break;
      case 'STATUS_UPDATE':
      case 'SYSTEM_STATE':
        applyStatus(d);
        break;
      case 'WIND_PROFILE':
        final prof = data is Map ? (data['profile'] ?? data) : data;
        setWind(prof);
        break;
      case 'LOG':
        log('${d['message']}', '${d['type'] ?? 'info'}');
        break;
      case 'CALIBRATION_RESULT':
        if (d['success'] == true) {
          log('Калибровка ${d['type']} выполнена', 'success');
        } else {
          log('Калибровка ${d['type']}: ${d['error']}', 'error');
        }
        break;
    }
  }

  // ---------- траектория ----------
  void addPoint(TPoint p) {
    final prev = traj.isEmpty ? null : traj.last;
    if (deploy < 0 && (p.status & 1) != 0) deploy = traj.length;
    p.t = traj.isEmpty ? 0 : (p.timestamp - traj.first.timestamp) / 1000;
    p.dx = prev?.dx ?? 0;
    p.dy = prev?.dy ?? 0;
    if (deploy >= 0) {
      p.dx += p.windX / 10 * 0.1;
      p.dy += p.windY / 10 * 0.1;
    }
    traj.add(p);
  }

  void resetFlight() {
    traj = [];
    deploy = -1;
    clearTrack();
    dirty = true;
  }

  void setWind(dynamic rows) {
    wind = rows is List
        ? [for (final r in rows) if (r is Map) WindRow.fromMap(r)]
        : [];
    log('Ветровой профиль обновлён', 'success');
  }

  void setDevice(double lat, double lon) {
    track.add(LatLng(lat, lon));
    dirty = true;
  }

  void clearTrack() {
    track = [];
    notifyListeners();
  }

  // ---------- демо ----------
  void seedDemo() {
    DemoDevice.seed(_seedEmit);
    dirty = true;
    log('Загружен демонстрационный полёт', 'success');
  }

  void _seedEmit(String type, Map<String, dynamic> data) {
    switch (type) {
      case 'TRAJECTORY_UPDATE':
        setMetrics(data);
        addPoint(TPoint.fromMap(data['point'] as Map));
        break;
      case 'GPS_UPDATE':
        final lat = (data['latitude'] as num).toDouble();
        final lon = (data['longitude'] as num).toDouble();
        gps = LatLng(lat, lon);
        last['sat'] = (data['satellites'] as num).toDouble();
        track.add(LatLng(lat, lon));
        break;
      case 'WIND_PROFILE':
        setWind(data['profile']);
        break;
    }
  }

  // ---------- геолокация ----------
  Future<LatLng?> locate() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        log('Местоположение недоступно', 'warning');
        return null;
      }
      final p = await Geolocator.getCurrentPosition();
      user = LatLng(p.latitude, p.longitude);
      notifyListeners();
      return user;
    } catch (_) {
      log('Местоположение недоступно', 'warning');
      return null;
    }
  }

  // ---------- экспорт и сброс ----------
  Future<void> exportCsv(Rect? origin) async {
    if (traj.isEmpty) {
      log('Нет данных для экспорта', 'warning');
      return;
    }
    final rows = traj.map((p) => [
          p.t.toStringAsFixed(2),
          (p.altitude / 100).toStringAsFixed(2),
          (p.velocity / 100).toStringAsFixed(2),
          p.temperature ?? '',
          p.pressure ?? '',
          (p.windX / 10).toStringAsFixed(2),
          (p.windY / 10).toStringAsFixed(2),
          p.status,
        ].join(','));
    final csv =
        '\uFEFFВремя (с),Высота (м),Скорость (м/с),Температура (°C),Давление (гПа),Ветер X (м/с),Ветер Y (м/с),Статус\n${rows.join('\n')}';
    try {
      final dir = await getTemporaryDirectory();
      final name =
          'trajectory_${DateTime.now().toIso8601String().substring(0, 10)}.csv';
      final f = File('${dir.path}/$name');
      await f.writeAsString(csv);
      await Share.shareXFiles([XFile(f.path, mimeType: 'text/csv')],
          sharePositionOrigin: origin);
      log('CSV сохранён', 'success');
    } catch (e) {
      log('Не удалось сохранить CSV: $e', 'error');
    }
  }

  void resetAll() {
    traj = [];
    deploy = -1;
    wind = [];
    lastUpdate = 0;
    logs.clear();
    log('Данные сброшены');
  }

  double get maxAltitude =>
      traj.isEmpty ? 0 : traj.map((p) => p.altitude / 100).reduce(max);
}
