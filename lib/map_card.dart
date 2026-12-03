import 'dart:convert';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'models.dart';

const _html = r'''<!DOCTYPE html>
<html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
<style>
html,body,#map{margin:0;padding:0;width:100%;height:100%}
body{background:#f3f4f2;font-family:sans-serif}
body.dark{background:#181d24;color:#8e99a6}
body.dark ymaps[class$="-ground-pane"]{filter:invert(100%) hue-rotate(180deg) brightness(.9) contrast(.9)}
.msg{display:flex;height:100%;align-items:center;justify-content:center;text-align:center;padding:20px;color:#6b7683;font-size:14px;box-sizing:border-box}
</style></head>
<body class="__DARK__"><div id="map"></div>
<script>
var S={track:[],user:null,first:true},M=null,line=null,dev=null,usr=null,ready=false;
function note(t){document.getElementById("map").innerHTML="<div class=\"msg\">"+t+"</div>";}
function draw(){
  if(!ready)return;
  var t=S.track||[];
  line.geometry.setCoordinates(t);
  var c=t.length?t[t.length-1]:null;
  if(c){
    if(dev){dev.geometry.setCoordinates(c);}
    else{dev=new ymaps.Placemark(c,{hintContent:"Устройство"},{preset:"islands#redCircleIcon"});M.geoObjects.add(dev);}
    if(S.first){M.setCenter(c,16);S.first=false;}else{M.panTo(c);}
  }else if(dev){M.geoObjects.remove(dev);dev=null;S.first=true;}
  if(S.user){
    if(usr){usr.geometry.setCoordinates(S.user);}
    else{usr=new ymaps.Placemark(S.user,{hintContent:"Вы здесь"},{preset:"islands#blueCircleIcon"});M.geoObjects.add(usr);}
  }
}
window.upd=function(j){
  S.track=j.track||[];S.user=j.user||null;
  document.body.className=j.dark?"dark":"";
  draw();
};
window.goTo=function(lat,lon,z){if(ready){M.setCenter([lat,lon],z||15,{duration:300});}};
</script>
<script src="https://api-maps.yandex.ru/2.1/?apikey=__KEY__&lang=ru_RU" onerror="note('Не удалось загрузить Яндекс.Карты. Проверьте интернет и ключ.')"></script>
<script>
if(window.ymaps){ymaps.ready(function(){
  M=new ymaps.Map("map",{center:[56.8527,53.2115],zoom:13,controls:["zoomControl"]});
  line=new ymaps.Polyline([],{},{strokeColor:"#e4572e",strokeWidth:3});
  M.geoObjects.add(line);ready=true;draw();
});}
</script></body></html>''';

/// Карта поиска (Яндекс.Карты JS API) + кнопки управления поиском под ней.
class MapCard extends StatefulWidget {
  const MapCard({
    super.key,
    required this.apiKey,
    required this.track,
    required this.user,
    required this.enabled,
    required this.onLocate,
    required this.onClear,
    required this.onCommand,
    required this.onOpenSettings,
  });

  final String apiKey;
  final List<LatLng> track;
  final LatLng? user;
  final bool enabled; // есть подключение к устройству
  final Future<LatLng?> Function() onLocate;
  final VoidCallback onClear;
  final void Function(String command) onCommand;
  final VoidCallback onOpenSettings;

  @override
  State<MapCard> createState() => _MapCardState();
}

class _MapCardState extends State<MapCard> {
  WebViewController? _wv;
  bool _loaded = false;
  int _sentLen = -1;
  LatLng? _sentUser;
  bool _sentDark = false;

  @override
  void initState() {
    super.initState();
    final key = widget.apiKey.trim();
    if (key.isEmpty) return;
    final html = _html
        .replaceAll('__KEY__', Uri.encodeQueryComponent(key))
        .replaceAll('__DARK__', C.dark ? 'dark' : '');
    _wv = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(C.panel)
      ..setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
        _loaded = true;
        _push();
      }))
      ..loadHtmlString(html, baseUrl: 'https://localhost/');
  }

  void _push() {
    final wv = _wv;
    if (wv == null || !_loaded) return;
    final u = widget.user;
    final data = jsonEncode({
      'track': [
        for (final p in widget.track) [p.latitude, p.longitude]
      ],
      'user': u == null ? null : [u.latitude, u.longitude],
      'dark': C.dark,
    });
    _sentLen = widget.track.length;
    _sentUser = u;
    _sentDark = C.dark;
    wv.runJavaScript('window.upd && window.upd($data)');
  }

  @override
  void didUpdateWidget(covariant MapCard old) {
    super.didUpdateWidget(old);
    if (widget.track.length != _sentLen ||
        widget.user != _sentUser ||
        C.dark != _sentDark) {
      _push();
    }
  }

  Future<void> _toUser() async {
    final u = widget.user ?? await widget.onLocate();
    if (u != null) {
      _wv?.runJavaScript(
          'window.goTo && window.goTo(${u.latitude}, ${u.longitude}, 15)');
    }
  }

  @override
  Widget build(BuildContext context) {
    final wv = _wv;
    Widget mapArea;
    if (wv == null) {
      mapArea = Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Чтобы показать карту, укажите ключ Яндекс.Карт в настройках',
                textAlign: TextAlign.center,
                style: TextStyle(color: C.mute),
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: widget.onOpenSettings,
                child: const Text('Открыть настройки'),
              ),
            ],
          ),
        ),
      );
    } else {
      mapArea = WebViewWidget(
        controller: wv,
        gestureRecognizers: {
          Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
        },
      );
    }

    final on = widget.enabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 340,
          decoration: BoxDecoration(
            color: C.panel,
            border: Border.all(color: C.line),
            borderRadius: BorderRadius.circular(6),
          ),
          clipBehavior: Clip.antiAlias,
          child: mapArea,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(onPressed: _toUser, child: const Text('Где я')),
            OutlinedButton(
                onPressed: widget.onClear, child: const Text('Очистить')),
            OutlinedButton(
              onPressed: on ? () => widget.onCommand('START_SEARCH') : null,
              child: const Text('Начать поиск'),
            ),
            OutlinedButton(
              onPressed: on ? () => widget.onCommand('STOP_SEARCH') : null,
              child: const Text('Остановить поиск'),
            ),
            OutlinedButton(
              onPressed: on ? () => widget.onCommand('SIGNAL_ON') : null,
              child: const Text('Включить сигнал'),
            ),
            OutlinedButton(
              onPressed: on ? () => widget.onCommand('SIGNAL_OFF') : null,
              child: const Text('Выключить сигнал'),
            ),
          ],
        ),
      ],
    );
  }
}
