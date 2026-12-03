import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'models.dart';

class AxisDef {
  final String label;
  final double Function(TPoint) fn;
  const AxisDef(this.label, this.fn);
}

final Map<String, AxisDef> axes = {
  'time': AxisDef('Время, с', (p) => p.t),
  'temperature': AxisDef('Температура, °C', (p) => p.temperature ?? 0),
  'pressure': AxisDef('Давление, гПа', (p) => p.pressure ?? 0),
  'distance_x': AxisDef('Снос по X, м', (p) => p.dx),
  'distance_y': AxisDef('Снос по Y, м', (p) => p.dy),
  'velocity': AxisDef('Скорость, м/с', (p) => p.velocity.abs() / 100),
  'wind_speed': AxisDef('Ветер, м/с', (p) => p.windSpeed / 100),
};

class Series {
  final String name;
  final Color color;
  final List<FlSpot> spots;
  final double width;
  Series(this.name, this.color, this.spots, {this.width = 2});
}

class ChartMarker {
  final String name;
  final Color color;
  final double x, y;
  ChartMarker(this.name, this.color, this.x, this.y);
}

List<FlSpot> decimate(List<FlSpot> s, [int maxPts = 1200]) {
  if (s.length <= maxPts) return s;
  final step = (s.length / maxPts).ceil();
  final out = <FlSpot>[
    for (var i = 0; i < s.length; i += step) s[i],
  ];
  if (out.last != s.last) out.add(s.last);
  return out;
}

class ChartBox extends StatelessWidget {
  const ChartBox({
    super.key,
    required this.series,
    this.markers = const [],
    required this.xLabel,
    this.height = 300,
  });

  final List<Series> series;
  final List<ChartMarker> markers;
  final String xLabel;
  final double height;

  @override
  Widget build(BuildContext context) {
    final empty = series.every((s) => s.spots.isEmpty);
    final tick = TextStyle(fontSize: 10, color: C.mute);
    final legend = Wrap(
      spacing: 14,
      runSpacing: 4,
      children: [
        for (final s in series)
          if (s.spots.isNotEmpty) _legend(s.name, s.color),
        for (final m in markers) _legend(m.name, m.color, dot: true),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: height,
          child: empty
              ? Center(
                  child: Text('Ждём данные траектории',
                      style: TextStyle(color: C.mute)))
              : RepaintBoundary(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 8, 12, 0),
                    child: LineChart(
                      LineChartData(
                        lineBarsData: [
                          for (final s in series)
                            if (s.spots.isNotEmpty)
                              LineChartBarData(
                                spots: s.spots,
                                isCurved: false,
                                color: s.color,
                                barWidth: s.width,
                                dotData: const FlDotData(show: false),
                              ),
                          for (final m in markers)
                            LineChartBarData(
                              spots: [FlSpot(m.x, m.y)],
                              color: m.color,
                              barWidth: 0,
                              dotData: FlDotData(
                                show: true,
                                getDotPainter: (a, b, c, d) =>
                                    FlDotCirclePainter(
                                  radius: 5,
                                  color: m.color,
                                  strokeWidth: 1.5,
                                  strokeColor: C.panel,
                                ),
                              ),
                            ),
                        ],
                        gridData: FlGridData(
                          show: true,
                          getDrawingHorizontalLine: (v) =>
                              FlLine(color: C.grid, strokeWidth: 1),
                          getDrawingVerticalLine: (v) =>
                              FlLine(color: C.grid, strokeWidth: 1),
                        ),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false)),
                          bottomTitles: AxisTitles(
                            axisNameSize: 22,
                            axisNameWidget: Text(xLabel,
                                style: TextStyle(
                                    fontSize: 11, color: C.mute)),
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 24,
                              getTitlesWidget: (v, meta) => Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(meta.formattedValue, style: tick),
                              ),
                            ),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 44,
                              getTitlesWidget: (v, meta) => Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Text(meta.formattedValue,
                                    style: tick, textAlign: TextAlign.right),
                              ),
                            ),
                          ),
                        ),
                        lineTouchData: const LineTouchData(enabled: false),
                      ),
                      duration: Duration.zero,
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 6),
        legend,
      ],
    );
  }

  Widget _legend(String name, Color c, {bool dot = false}) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: dot ? 9 : 16,
            height: dot ? 9 : 3,
            decoration: BoxDecoration(
              color: c,
              borderRadius: BorderRadius.circular(dot ? 5 : 1),
            ),
          ),
          const SizedBox(width: 6),
          Text(name, style: TextStyle(fontSize: 12, color: C.mute)),
        ],
      );
}
