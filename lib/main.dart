import 'dart:math' show sqrt;
import 'dart:ui' show FontFeature;
import 'package:fl_chart/fl_chart.dart' show FlSpot;
import 'package:flutter/material.dart';
import 'assistant.dart';
import 'charts.dart';
import 'controller.dart';
import 'models.dart';
import 'scene3d.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final c = AppController();
  await c.init();
  runApp(OduvanchikApp(c));
}

class OduvanchikApp extends StatelessWidget {
  const OduvanchikApp(this.c, {super.key});
  final AppController c;

  ThemeData _theme(Pal p, Brightness b) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(6));
    OutlineInputBorder border(Color col) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: col));
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: p.ink, brightness: b).copyWith(
        primary: p.ink,
        onPrimary: p.onInk,
        surface: p.panel,
        onSurface: p.ink,
      ),
      scaffoldBackgroundColor: p.bg,
      canvasColor: p.panel,
      dividerColor: p.line,
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: p.panel,
        hintStyle: TextStyle(color: p.mute),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        border: border(p.line),
        enabledBorder: border(p.line),
        focusedBorder: border(p.blue),
        disabledBorder: border(p.line),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.ink,
          foregroundColor: p.onInk,
          shape: shape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.ink,
          backgroundColor: p.panel,
          side: BorderSide(color: p.line),
          shape: shape,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: c.themeMode,
      builder: (context, mode, _) => MaterialApp(
        title: 'РОС-КУБ | CubeSat',
        debugShowCheckedModeBanner: false,
        theme: _theme(lightPal, Brightness.light),
        darkTheme: _theme(darkPal, Brightness.dark),
        themeMode: mode,
        builder: (context, child) {
          final sys = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
          C.dark = mode == ThemeMode.dark || (mode == ThemeMode.system && sys);
          return child ?? const SizedBox();
        },
        home: HomePage(c),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage(this.c, {super.key});
  final AppController c;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  AppController get c => widget.c;
  late final Assistant assistant = Assistant(c);
  late final TextEditingController ipCtl = TextEditingController(text: c.ip);
  late final TextEditingController portCtl = TextEditingController(text: c.port);

  int _tab = 0;
  bool _english = false;

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final labels = _english
        ? ['MISSION', 'TELEMETRY', 'CONTROL', 'AI ASSISTANT']
        : ['МИССИЯ', 'ТЕЛЕМЕТРИЯ', 'УПРАВЛЕНИЕ', 'ИИ-АССИСТЕНТ'];
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) => Column(children: [
            _header(context),
            Expanded(child: IndexedStack(index: _tab, children: [
              _page([
                _stateSec(), _metricsSec(), _twoCols(_titled('ОРБИТАЛЬНЫЙ ПРОФИЛЬ', _view3d()), _titled('ТЕЛЕМЕТРИЯ МИССИИ', _satelliteSummary())),
                _logSec(), _footer()
              ]),
              _page([
                _metricsSec(), _mainChartSec(),
                _twoCols(_titled('УСКОРЕНИЕ / IMU', _accChart()), _titled('ОРИЕНТАЦИЯ', _oriChart())),
                _windSec(), _satelliteDetails(), _logSec()
              ]),
              _page([_controlPanel(context), _cmdsSec(context)]),
              AssistantPage(assistant),
            ])),
            Container(
              decoration: BoxDecoration(color: C.panel, border: Border(top: BorderSide(color: C.line))),
              child: NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: (v) => setState(() => _tab = v),
                backgroundColor: C.panel,
                indicatorColor: C.blue.withOpacity(.16),
                destinations: [
                  for (int i=0;i<4;i++) NavigationDestination(
                    icon: Icon([Icons.satellite_alt, Icons.query_stats, Icons.tune, Icons.auto_awesome][i]),
                    label: labels[i])
                ],
              ),
            )
          ]),
        ),
      ),
    );
  }

  Widget _page(List<Widget> children) => SingleChildScrollView(
    child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1320),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      ),
    )),
  );

  Widget _satelliteSummary() => Container(
    width: double.infinity, padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color:C.panel,border:Border.all(color:C.line),borderRadius:BorderRadius.circular(8)),
    child: Column(crossAxisAlignment:CrossAxisAlignment.start, children:[
      Text('CUBESAT // FLIGHT COMPUTER',style:TextStyle(color:C.blue,fontWeight:FontWeight.bold,letterSpacing:1.2)),
      const SizedBox(height:10),
      Text('Канал телеметрии: ${c.on ? "АКТИВЕН" : "ОЖИДАНИЕ"}',style:TextStyle(color:c.on?C.ok:C.warn)),
      const SizedBox(height:6),
      Text('Пакетов принято: ${c.traj.length}  •  Последнее обновление: ${DateTime.now().toLocal().toString().substring(11,19)}',style:TextStyle(color:C.mute)),
      const SizedBox(height:10),
      Text('Орбитальная телеметрия • бортовые подсистемы • навигация • энергетика',style:TextStyle(color:C.mute))
    ])
  );

  Widget _satelliteDetails() {
    final telemetry = <List<String>>[
      ['Напряжение АКБ','battery_voltage','В'],['Ток АКБ','battery_current','А'],
      ['Заряд АКБ','battery_percent','%'],['Напряжение СБ','solar_voltage','В'],
      ['Ток солнечных панелей','solar_current','А'],['Температура платы','board_temperature','°C'],
      ['Температура CPU','cpu_temperature','°C'],['Загрузка CPU','cpu_load','%'],
      ['Память','memory_load','%'],['Уровень сигнала RSSI','rssi','dBm'],
      ['Потери пакетов','packet_loss','%'],['Высота орбиты','altitude_orbit','км'],
      ['Наклонение орбиты','inclination','°'],['Период обращения','orbit_period','мин'],
      ['Широта','latitude','°'],['Долгота','longitude','°']
    ];
    return _sec(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      _h2('РАСШИРЕННАЯ ТЕЛЕМЕТРИЯ CUBESAT'),
      Wrap(spacing:12,runSpacing:14,children:[
        for(final r in telemetry) SizedBox(width:155,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(r[0],style:TextStyle(fontSize:11,color:C.mute)),
          Text(c.last[r[1]]==null?'—':'${c.last[r[1]]!.toStringAsFixed(2)} ${r[2]}',style:const TextStyle(fontSize:18,fontWeight:FontWeight.w600))
        ]))
      ]),
      const SizedBox(height:10),
      Text('Демо-значения синтезированы симулятором и не являются данными действующего спутника. Для реальной телеметрии требуется согласованный формат пакетов и шлюз связи.',style:TextStyle(fontSize:11,color:C.warn))
    ]));
  }



  Widget _controlPanel(BuildContext context) => _sec(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    _h2('ПАНЕЛЬ УПРАВЛЕНИЯ МИССИЕЙ'),
    Wrap(spacing:10,runSpacing:10,children:[
      FilledButton.icon(onPressed:c.on?()=>c.send('GET_STATUS'):null,icon:const Icon(Icons.sensors),label:const Text('Опросить борт')),
      OutlinedButton.icon(onPressed:c.on?()=>c.send('GET_GPS'):null,icon:const Icon(Icons.gps_fixed),label:const Text('Запросить навигацию')),
      OutlinedButton.icon(onPressed:c.on?()=>c.send('GET_WIND'):null,icon:const Icon(Icons.air),label:const Text('Профиль среды')),
      OutlinedButton.icon(onPressed:c.on?()=>c.send('START_RECORDING'):null,icon:const Icon(Icons.play_arrow),label:const Text('Старт сбора')),
      OutlinedButton.icon(onPressed:c.on?()=>c.send('STOP_RECORDING'):null,icon:const Icon(Icons.stop),label:const Text('Стоп сбора')),
    ]),
    const SizedBox(height:16),
    Text('АДРЕС ТЕЛЕМЕТРИИ',style:TextStyle(color:C.mute,fontSize:12)),
    const SizedBox(height:8),
    Wrap(spacing:8,runSpacing:8,children:[
      SizedBox(width:210,child:TextField(controller:ipCtl,enabled:!c.on,decoration:const InputDecoration(hintText:'IP / hostname'))),
      SizedBox(width:100,child:TextField(controller:portCtl,enabled:!c.on,decoration:const InputDecoration(hintText:'Порт'))),
      FilledButton(onPressed:c.connecting?null:()=>c.connect(ipCtl.text,portCtl.text),child:Text(c.on?'Отключить':'Подключить'))
    ]),
    const SizedBox(height:8),
    Text('При пустом адресе прокси приложение запускает демонстрационный поток. Реальные значения появятся после подключения совместимого бортового шлюза.',style:TextStyle(color:C.mute,fontSize:12))
  ]));


  // ---------- каркас ----------
  Widget _sec(Widget child, {bool last = false}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 20),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: C.line)),
        ),
        child: child,
      );

  Widget _h2(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(t,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w600, color: C.mute)),
      );

  Widget _titled(String title, Widget child) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [_h2(title), child],
      );

  Widget _twoCols(Widget a, Widget b) => _sec(LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth > 860) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: a),
                const SizedBox(width: 24),
                Expanded(child: b),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [a, const SizedBox(height: 24), b],
          );
        },
      ));

  // ---------- шапка ----------
  Widget _header(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: C.panel,
        border: Border(bottom: BorderSide(color: C.line)),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('РОС-КУБ  /  CUBESAT',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                  color: c.on ? C.ok : C.mute, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(c.on ? 'Подключено' : 'Не подключено',
                style: TextStyle(color: C.mute)),
          ]),
          SizedBox(
            width: 140,
            child: TextField(
              controller: ipCtl,
              enabled: !c.on,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(hintText: 'IP GSM-модуля'),
            ),
          ),
          SizedBox(
            width: 80,
            child: TextField(
              controller: portCtl,
              enabled: !c.on,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(hintText: 'Порт'),
            ),
          ),
          FilledButton(
            onPressed: c.connecting
                ? null
                : () => c.connect(ipCtl.text, portCtl.text),
            child: Text(c.connecting
                ? 'Подключение…'
                : c.on
                    ? 'Отключиться'
                    : 'Подключиться'),
          ),
          
          OutlinedButton(
              onPressed: () => _settings(context), child: const Text('Настройки')),
          TextButton(onPressed: () => setState(() => _english = !_english), child: Text(_english ? 'RU' : 'EN')),
          IconButton(
            tooltip: C.dark ? 'Светлая тема' : 'Тёмная тема',
            onPressed: () => c.setDark(!C.dark),
            icon: Icon(
              C.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              color: C.ink,
            ),
          ),
        ],
      ),
    );
  }

  // ---------- состояние ----------
  Widget _stateSec() {
    final txt = phaseText[c.phase]!;
    return _sec(Wrap(
      spacing: 16,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(txt[0],
            style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: phaseColor(c.phase))),
        Text(txt[1], style: TextStyle(color: C.mute)),
        FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: C.acc, foregroundColor: Colors.white),
          onPressed: c.on ? () => c.send('START_RECORDING') : null,
          child: const Text('Начать запись'),
        ),
        OutlinedButton(
          onPressed: c.on ? () => c.send('STOP_RECORDING') : null,
          child: const Text('Остановить запись'),
        ),
      ],
    ));
  }

  Widget _metricsSec() {
    const tab = [FontFeature.tabularFigures()];
    return _sec(Wrap(
      runSpacing: 14,
      children: [
        for (final m in metricDefs)
          SizedBox(
            width: 160,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.label, style: TextStyle(fontSize: 12, color: C.mute)),
                Text.rich(TextSpan(children: [
                  TextSpan(
                    text: c.last[m.key] == null
                        ? '—'
                        : c.last[m.key]!.toStringAsFixed(m.digits),
                    style: const TextStyle(
                        fontSize: 24, fontFeatures: tab, fontWeight: FontWeight.w500),
                  ),
                  if (m.unit.isNotEmpty)
                    TextSpan(
                        text: ' ${m.unit}',
                        style: TextStyle(fontSize: 13, color: C.mute)),
                  if (m.key == 'wd' && c.last['wd'] != null)
                    TextSpan(
                        text: '  ${dirNames[(c.last['wd']! / 45).round() % 8]}',
                        style: TextStyle(fontSize: 12, color: C.mute)),
                ])),
              ],
            ),
          ),
      ],
    ));
  }

  // ---------- графики ----------
  Widget _mainChartSec() {
    final ax = axes[c.xAxis]!;
    final T = c.traj;
    final d = c.deploy;
    Widget chart;
    String drift = '';
    if (T.isEmpty) {
      chart = ChartBox(series: [Series('', C.ink, [])], xLabel: ax.label);
    } else {
      final all = [for (final p in T) FlSpot(ax.fn(p), p.altitude / 100)];
      final last = all.length - 1;
      final series = d < 0
          ? [Series('Падение', C.ink, decimate(all), width: 2.5)]
          : [
              Series('Свободное падение', C.ink, decimate(all.sublist(0, d + 1)),
                  width: 2.5),
              Series('Под куполом', C.acc, decimate(all.sublist(d)), width: 2.5),
            ];
      final markers = [
        if (d >= 0) ChartMarker('Раскрытие', C.acc, all[d].x, all[d].y),
        ChartMarker('Последняя точка', C.ok, all[last].x, all[last].y),
      ];
      chart = ChartBox(series: series, markers: markers, xLabel: ax.label);
      final p = T.last;
      if (d >= 0) {
        drift =
            'Снос: ${sqrt(p.dx * p.dx + p.dy * p.dy).toStringAsFixed(1)} м (X ${p.dx.toStringAsFixed(1)}, Y ${p.dy.toStringAsFixed(1)})';
      }
    }
    return _sec(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Профиль полёта (высота, м)',
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: C.mute)),
            Text('Ось X', style: TextStyle(color: C.mute)),
            DropdownButton<String>(
              value: c.xAxis,
              isDense: true,
              underline: const SizedBox(),
              items: [
                for (final e in axes.entries)
                  DropdownMenuItem(
                      value: e.key,
                      child: Text(e.value.label, style: const TextStyle(fontSize: 13))),
              ],
              onChanged: (v) {
                if (v != null) c.setXAxis(v);
              },
            ),
            Text(drift, style: TextStyle(color: C.mute)),
          ],
        ),
        const SizedBox(height: 10),
        chart,
      ],
    ));
  }

  Widget _accChart() {
    final T = c.traj;
    List<FlSpot> s(double Function(TPoint) f) => [for (final p in T) FlSpot(p.t, f(p))];
    return ChartBox(
      xLabel: 'Время, с',
      height: 260,
      series: [
        Series('X', C.blue, decimate(s((p) => p.ax)), width: 1.5),
        Series('Y', C.ok, decimate(s((p) => p.ay)), width: 1.5),
        Series('Z', C.warn, decimate(s((p) => p.az)), width: 1.5),
      ],
    );
  }

  Widget _oriChart() {
    final T = c.traj;
    List<FlSpot> s(double Function(TPoint) f) => [for (final p in T) FlSpot(p.t, f(p))];
    return ChartBox(
      xLabel: 'Время, с',
      height: 260,
      series: [
        Series('Крен', C.blue, decimate(s((p) => p.roll)), width: 1.5),
        Series('Тангаж', C.ok, decimate(s((p) => p.pitch)), width: 1.5),
        Series('Рыскание', C.warn, decimate(s((p) => p.yaw)), width: 1.5),
      ],
    );
  }

  Widget _view3d() => Container(
        height: 340,
        decoration: BoxDecoration(
          color: C.panel,
          border: Border.all(color: C.line),
          borderRadius: BorderRadius.circular(6),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          Positioned.fill(child: Scene3D(pts: c.traj)),
          Positioned(
            left: 8,
            bottom: 6,
            child: Text('Палец — вращение, щипок — масштаб, двойной тап — сброс',
                style: TextStyle(fontSize: 10, color: C.mute)),
          ),
        ]),
      );


  // ---------- ветер ----------
  Widget _windSec() {
    final head = TextStyle(fontSize: 12, color: C.mute, fontWeight: FontWeight.w500);
    Widget cell(String t, {TextStyle? st}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          child: Text(t, style: st),
        );
    return _sec(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _h2('Ветровой профиль'),
        if (c.wind.isEmpty)
          Text('Нет данных. Запросите профиль у устройства.',
              style: TextStyle(color: C.mute))
        else
          Table(
            border: TableBorder(horizontalInside: BorderSide(color: C.line)),
            children: [
              TableRow(children: [
                cell('Слой', st: head),
                cell('Высота, м', st: head),
                cell('Скорость, м/с', st: head),
                cell('Напр., °', st: head),
                cell('Замеров', st: head),
              ]),
              for (var i = 0; i < c.wind.length; i++)
                TableRow(children: [
                  cell('${i + 1}'),
                  cell('${c.wind[i].start}–${c.wind[i].end}'),
                  cell(c.wind[i].speed.toStringAsFixed(1)),
                  cell('${c.wind[i].dir.round()}'),
                  cell(c.wind[i].samples),
                ]),
            ],
          ),
      ],
    ));
  }

  // ---------- команды ----------
  Widget _cmdsSec(BuildContext context) {
    const groups = {
      'Данные': [
        ['Статус', 'GET_STATUS'],
        ['Траектория', 'GET_TRAJECTORY'],
        ['GPS', 'GET_GPS'],
        ['Ветровой профиль', 'GET_WIND'],
      ],
      'Калибровка': [
        ['Обнулить высоту', 'CALIBRATE_ZERO'],
        ['MPU', 'CALIBRATE_MPU'],
        ['Магнитометр', 'CALIBRATE_MAG'],
        ['Полная', 'CALIBRATE_ALL'],
        ['Проверить', 'CHECK_CALIBRATION'],
      ],
    };
    Widget group(String name, List<Widget> buttons) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name, style: TextStyle(fontSize: 12, color: C.mute)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: buttons),
          ],
        );
    return _sec(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _h2('Команды'),
        Wrap(spacing: 28, runSpacing: 16, children: [
          for (final e in groups.entries)
            group(e.key, [
              for (final b in e.value)
                OutlinedButton(
                  onPressed: c.on ? () => c.send(b[1]) : null,
                  child: Text(b[0]),
                ),
            ]),
          group('Данные на телефоне', [
            Builder(
              builder: (ctx) => OutlinedButton(
                onPressed: () {
                  final box = ctx.findRenderObject() as RenderBox?;
                  final origin = box == null
                      ? null
                      : box.localToGlobal(Offset.zero) & box.size;
                  c.exportCsv(origin);
                },
                child: const Text('Сохранить CSV'),
              ),
            ),
            OutlinedButton(onPressed: c.resetAll, child: const Text('Сбросить')),
          ]),
        ]),
      ],
    ));
  }

  // ---------- журнал ----------
  Widget _logSec() {
    Color col(String t) => t == 'error'
        ? C.acc
        : t == 'warning'
            ? C.warn
            : t == 'success'
                ? C.ok
                : C.ink;
    String two(int n) => n.toString().padLeft(2, '0');
    final L = c.logs;
    return _sec(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _h2('Журнал'),
          Container(
            height: 180,
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: C.panel,
              border: Border.all(color: C.line),
              borderRadius: BorderRadius.circular(6),
            ),
            child: ListView.builder(
              reverse: true,
              itemCount: L.length,
              itemBuilder: (_, i) {
                final e = L[L.length - 1 - i];
                final t = e.time;
                return Text.rich(
                  TextSpan(children: [
                    TextSpan(
                        text: '${two(t.hour)}:${two(t.minute)}:${two(t.second)}  ',
                        style: TextStyle(color: C.mute)),
                    TextSpan(text: e.msg, style: TextStyle(color: col(e.type))),
                  ]),
                  style: const TextStyle(fontSize: 13),
                );
              },
            ),
          ),
        ],
      ),
      last: true,
    );
  }

  Widget _footer() => Padding(
        padding: EdgeInsets.fromLTRB(0, 8, 0, 28),
        child: Wrap(
          spacing: 24,
          runSpacing: 6,
          children: [
            Text('РОСКОСМОС • CUBESAT MISSION CONTROL',
                style: TextStyle(fontSize: 13, color: C.mute)),
            Text('Снегирев Максим Алексеевич • Ижевск • 2026 • Роскосмос',
                style: TextStyle(fontSize: 13, color: C.mute)),
          ],
        ),
      );

  // ---------- настройки ----------
  Future<void> _settings(BuildContext context) async {
    final base = TextEditingController(text: c.pref('aiBase'));
    final model = TextEditingController(text: c.pref('aiModel'));
    final key = TextEditingController(text: c.pref('aiKey'));
    
    final proxy = TextEditingController(text: c.pref('proxy'));
    Widget field(String label, TextEditingController ctl,
            {String? hint, bool secret = false}) =>
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 12, color: C.mute)),
              const SizedBox(height: 4),
              TextField(
                controller: ctl,
                obscureText: secret,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(hintText: hint),
              ),
            ],
          ),
        );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.panel,
        title: const Text('Настройки', style: TextStyle(fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            field('Адрес API ассистента (OpenAI-совместимый)', base,
                hint: 'https://api.openai.com/v1'),
            field('Модель', model, hint: 'gpt-4o-mini'),
            field('API-ключ', key, secret: true),
            field('WebSocket-прокси (пусто — демо-режим)', proxy,
                hint: 'ws://192.168.1.10:3000'),
            Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('Ключи хранятся только на этом устройстве.',
                  style: TextStyle(fontSize: 12, color: C.mute)),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true), child: const Text('Сохранить')),
        ],
      ),
    );
    if (ok != true) return;
    final oldProxy = c.pref('proxy');
    await c.setPref('aiBase', base.text.trim());
    await c.setPref('aiModel', model.text.trim());
    await c.setPref('aiKey', key.text.trim());
    await c.setPref('proxy', proxy.text.trim());
    c.refresh();
    if (oldProxy != proxy.text.trim()) {
      c.log('Адрес прокси изменён: переподключитесь', 'warning');
    }
  }
}
