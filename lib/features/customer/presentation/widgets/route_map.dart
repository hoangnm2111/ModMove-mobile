import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mapvina_gl/mapvina_gl.dart' as mv;

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../driver_trip/data/polyline.dart';
import '../../../driver_trip/domain/entities/trip_models.dart' as trip;
import '../../domain/entities/customer_models.dart';

// Same start-up as the driver map: mapvina_gl resets the native key when a map is created, so the key is set
// again from Kotlin first and only then the real style (served by the backend, which holds the MapVina key) is loaded.
const _keyChannel = MethodChannel('vn.modmove/mapvina');
const _emptyStyle = '{"version":8,"sources":{},"layers":[]}';
const _loadTimeout = Duration(seconds: 12);
// Like DriverMap: a road the backend has not cached costs one of MapVina Free's 200 routes/day, so a moving driver
// gets a new road only every 1 km; in between the drawn road is trimmed to what lies ahead of the driver.
const _roadRefreshMeters = 1000;

/// Bản đồ lộ trình: điểm lấy (cam), điểm giao (xanh) và đường đi thật.
/// Đặt xe: đường có sẵn trong báo giá ([polyline]). Theo dõi đơn: [driver] (chấm xanh dương) và [target] là nơi tài xế
/// đang tới, đường vẽ từ tài xế tới đó và hỏi BE qua [loadRoute]. Chưa có đường thật thì nối thẳng (nét mảnh, mờ).
/// Bản đồ lỗi thì hiện ô báo và nút thử lại.
class RouteMap extends StatefulWidget {
  const RouteMap({
    super.key,
    required this.pickup,
    required this.dropoff,
    this.driver,
    this.target,
    this.polyline,
    this.loadRoute,
    this.height = 220,
  });
  final GeoPoint pickup, dropoff;
  final GeoPoint? driver;

  /// Nơi tài xế đang tới (điểm lấy hoặc điểm giao). Có cả [driver] thì đường đi bắt đầu từ tài xế,
  /// không thì đường đi là từ điểm lấy tới điểm giao.
  final GeoPoint? target;
  final String? polyline;

  /// Hỏi đường lái xe thật (polyline) khi không có sẵn [polyline]. Lỗi hoặc `null` thì nối thẳng.
  final Future<String?> Function(GeoPoint from, GeoPoint to)? loadRoute;
  final double height;

  @override
  State<RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<RouteMap> {
  mv.MapVinaMapController? _map;
  Timer? _timeout;
  var _generation = 0;
  var _keyed = false, _ready = false, _failed = false;
  mv.Line? _line;
  mv.Circle? _from, _to, _car;

  /// Đường BE trả cho đoạn [_roadFrom] → [_roadTo].
  List<mv.LatLng>? _road;
  GeoPoint? _roadFrom, _roadTo;

  mv.LatLng _ll(GeoPoint p) => mv.LatLng(p.latitude, p.longitude);
  mv.LatLng get _a => _ll(widget.pickup);
  mv.LatLng get _b => _ll(widget.dropoff);

  bool get _given => widget.polyline?.isNotEmpty ?? false;

  /// Hai đầu của đường đang vẽ.
  (GeoPoint, GeoPoint) get _ends {
    final d = widget.driver, t = widget.target;
    return d != null && t != null ? (d, t) : (widget.pickup, widget.dropoff);
  }

  /// Đường thật của đoạn đang vẽ; `null` khi chưa có (vẽ đường thẳng).
  List<mv.LatLng>? get _roadPoints {
    if (_given) {
      final road = _decode(widget.polyline!);
      return road.length > 1 ? road : null;
    }
    return _roadTo == _ends.$2 ? _road : null;
  }

  List<mv.LatLng> get _path {
    final (from, to) = _ends;
    final start = _ll(from), end = _ll(to), road = _roadPoints;
    return road == null ? [start, end] : [start, ..._ahead(start, road), end];
  }

  @override
  void initState() {
    super.initState();
    _loadRoad();
  }

  @override
  void didUpdateWidget(RouteMap old) {
    super.didUpdateWidget(old);
    final moved =
        old.pickup != widget.pickup ||
        old.dropoff != widget.dropoff ||
        old.target != widget.target ||
        old.polyline != widget.polyline;
    // Tài xế di chuyển thì chỉ dời chấm, giữ góc nhìn người dùng đang xem; lần đầu có GPS thì canh lại cho thấy cả xe.
    final car = old.driver != widget.driver;
    _loadRoad();
    if (moved || car) unawaited(_draw(fit: moved || old.driver == null));
  }

  /// Hỏi BE đường thật: lần đầu, khi đổi nơi tới, hoặc khi tài xế đã đi quá [_roadRefreshMeters] từ lần hỏi trước.
  /// Trong lúc chờ vẫn vẽ đường cũ (cùng nơi tới) nên bản đồ không nháy sang đường thẳng.
  void _loadRoad() {
    final load = widget.loadRoute;
    if (load == null || _given) return;
    final (from, to) = _ends;
    final sameTarget = _roadTo == to;
    if (sameTarget && _roadFrom != null && _meters(_roadFrom!, from) < _roadRefreshMeters) return;
    if (!sameTarget) _road = null; // đường cũ dẫn tới nơi khác
    _roadFrom = from; // đặt trước khi gọi: lỗi (429, mất mạng) thì không hỏi lại ở mỗi lần vị trí đổi
    _roadTo = to;
    load(from, to).then<String?>((p) => p, onError: (_) => null).then((p) {
      if (!mounted || p == null || _roadTo != to) return; // nơi tới đã đổi trong lúc chờ
      final road = _decode(p);
      if (road.length < 2) return;
      final first = _road == null;
      _road = road;
      unawaited(_draw(fit: first)); // các lần làm mới sau không dời camera
    });
  }

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (map == null || !mounted) return;
    try {
      if (!_keyed) {
        _keyed = true;
        await _keyChannel.invokeMethod<void>('setApiKey', AppConfig.mapVinaKey);
        await map.setStyle(AppConfig.mapVinaStyleUrl);
        return;
      }
      _timeout?.cancel();
      _line = _from = _to = _car = null; // a reloaded style has no annotations left
      _ready = true;
      await _draw(fit: true);
    } on PlatformException {
      _fail();
    } on MissingPluginException {
      _fail();
    }
  }

  Future<void> _draw({bool fit = false}) async {
    final map = _map;
    if (map == null || !_ready || !mounted) return;
    try {
      final path = _path, road = _roadPoints != null;
      final line = mv.LineOptions(
        geometry: path,
        lineColor: '#F66818',
        lineWidth: road ? 5 : 3,
        lineOpacity: road ? 1 : .6,
      );
      if (_line == null) {
        _line = await map.addLine(line);
      } else {
        await map.updateLine(_line!, line);
      }
      Future<mv.Circle> dot(mv.Circle? c, mv.LatLng at, String color, {double radius = 7}) async {
        final o = mv.CircleOptions(
          geometry: at,
          circleRadius: radius,
          circleColor: color,
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 3,
        );
        if (c == null) return map.addCircle(o);
        await map.updateCircle(c, o);
        return c;
      }

      _from = await dot(_from, _a, '#F66818');
      _to = await dot(_to, _b, '#1E9E5A');
      final d = widget.driver;
      final car = d == null ? null : _ll(d);
      if (car != null) {
        _car = await dot(_car, car, '#2563EB', radius: 9);
      } else if (_car != null) {
        await map.removeCircle(_car!);
        _car = null;
      }
      if (fit) {
        final pts = [...path, _a, _b, ?car];
        final lats = pts.map((p) => p.latitude), lngs = pts.map((p) => p.longitude);
        await map.animateCamera(
          mv.CameraUpdate.newLatLngBounds(
            mv.LatLngBounds(
              southwest: mv.LatLng(lats.reduce(math.min) - .002, lngs.reduce(math.min) - .002),
              northeast: mv.LatLng(lats.reduce(math.max) + .002, lngs.reduce(math.max) + .002),
            ),
            left: 30,
            top: 30,
            right: 30,
            bottom: 30,
          ),
        );
      }
    } on PlatformException {
      // The map went away mid-draw (step changed); nothing to repair.
    }
  }

  void _fail() {
    if (!mounted) return;
    _timeout?.cancel();
    setState(() {
      _failed = true;
      _map = null;
      _keyed = _ready = false;
    });
  }

  void _retry() => setState(() {
    _failed = false;
    _generation++;
  });

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: SizedBox(
      height: widget.height,
      child: _failed
          ? ColoredBox(
              color: AppColors.line,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Chưa tải được bản đồ.', style: appText(size: 13, color: AppColors.secondary)),
                    TextButton(onPressed: _retry, child: const Text('Thử lại')),
                  ],
                ),
              ),
            )
          : mv.MapVinaMap(
              key: ValueKey('route-map-$_generation'),
              styleString: _emptyStyle,
              initialCameraPosition: mv.CameraPosition(target: _a, zoom: 12),
              onMapCreated: (c) {
                _map = c;
                _timeout = Timer(_loadTimeout, _fail);
              },
              onStyleLoadedCallback: () => unawaited(_onStyleLoaded()),
              // The booking form scrolls: drags that start on the map move the map.
              gestureRecognizers: {Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new)},
              tiltGesturesEnabled: false,
              rotateGesturesEnabled: false,
              logoEnabled: true,
            ),
    ),
  );
}

List<mv.LatLng> _decode(String polyline) =>
    decodePolyline(polyline).map((g) => mv.LatLng(g.latitude, g.longitude)).toList();

double _meters(GeoPoint a, GeoPoint b) =>
    trip.GeoPoint(a.latitude, a.longitude).distanceTo(trip.GeoPoint(b.latitude, b.longitude));

/// Phần đường còn ở phía trước: bỏ các điểm trước điểm gần [me] nhất, để đường không vẽ lùi về chỗ tài xế đã qua.
List<mv.LatLng> _ahead(mv.LatLng me, List<mv.LatLng> road) {
  double d2(mv.LatLng p) {
    final dy = p.latitude - me.latitude, dx = p.longitude - me.longitude;
    return dy * dy + dx * dx;
  }

  var nearest = 0;
  for (var i = 1; i < road.length; i++) {
    if (d2(road[i]) < d2(road[nearest])) nearest = i;
  }
  return road.sublist(nearest);
}
