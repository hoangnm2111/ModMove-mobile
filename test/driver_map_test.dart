import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapvina_gl/mapvina_gl.dart' as mv;
import 'package:modmove_mobile/features/driver_trip/data/polyline.dart';
import 'package:modmove_mobile/features/driver_trip/domain/entities/trip_models.dart';
import 'package:modmove_mobile/features/driver_trip/presentation/widgets/driver_map.dart';

void main() {
  group('decodePolyline', () {
    test('MapVina polyline from the real Directions answer', () {
      final points = decodePolyline(r'svt`Ak{bjSKBeAXa@Ls@ReAZ}@VE@E@a@L');
      expect(points.first.latitude, closeTo(10.760896, 1e-5));
      expect(points.first.longitude, closeTo(106.679739, 1e-5));
      expect(points.last.latitude, closeTo(10.762624, 1e-5)); // the step's end_location
      expect(points.last.longitude, closeTo(106.679063, 1e-5));
    });

    test('Google documentation example', () {
      final points = decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
      expect(points.map((p) => (p.latitude, p.longitude)), [
        (38.5, -120.2),
        (40.7, -120.95),
        (43.252, -126.453),
      ]);
    });

    test('empty string has no points', () => expect(decodePolyline(''), isEmpty));
  });

  group('DriverMap', () {
    testWidgets('shows the retry screen when the map is unavailable', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: DriverMap(available: false))),
      );
      expect(find.text('Chưa tải được bản đồ'), findsOneWidget);
      expect(find.text('Thử lại bản đồ'), findsOneWidget);
      expect(find.byType(mv.MapVinaMap), findsNothing);
    });

    testWidgets('mounts the MapVina map when available', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: DriverMap(position: GeoPoint(10.7769, 106.7009)))),
      );
      expect(find.byType(mv.MapVinaMap), findsOneWidget);
      expect(find.text('Vị trí tài xế'), findsOneWidget);
    });

    Widget searching(double? radiusMeters) => MaterialApp(
      home: Scaffold(
        body: DriverMap(
          position: const GeoPoint(10.7769, 106.7009),
          searching: true,
          searchRadiusMeters: radiusMeters,
        ),
      ),
    );

    testWidgets('nhãn vùng nhận đơn: số nguyên bỏ .0, số thập phân giữ nguyên', (tester) async {
      await tester.pumpWidget(searching(5000));
      expect(find.text('Vùng nhận đơn · 5 km'), findsOneWidget);

      await tester.pumpWidget(searching(7500));
      expect(find.text('Vùng nhận đơn · 7.5 km'), findsOneWidget);
    });

    testWidgets('bán kính đổi lúc đang mở thì nhãn đổi theo, không dựng lại màn', (tester) async {
      await tester.pumpWidget(searching(5000));
      final map = tester.state(find.byType(DriverMap));

      await tester.pumpWidget(searching(12000));

      expect(find.text('Vùng nhận đơn · 12 km'), findsOneWidget);
      expect(find.text('Vùng nhận đơn · 5 km'), findsNothing);
      expect(tester.state(find.byType(DriverMap)), same(map));
    });

    testWidgets('bán kính 0 (chưa biết) thì không ghi vùng nhận đơn', (tester) async {
      await tester.pumpWidget(searching(0));
      expect(find.textContaining('Vùng nhận đơn'), findsNothing);
      expect(find.text('Vị trí tài xế'), findsOneWidget);
    });
  });

  // Chuyến đang chạy được tải lại mỗi 5 giây thành GeoPoint mới. So theo tham chiếu thì DriverMap tưởng điểm đến đổi,
  // bỏ đường thật, vẽ đường chim bay rồi hỏi lại BE: bản đồ nháy qua lại và tốn lượt MapVina.
  test('GeoPoint so theo toạ độ, không theo tham chiếu', () {
    final a = GeoPoint(10.7348, 106.7057), b = GeoPoint(10.7348, 106.7057);
    expect(identical(a, b), isFalse);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a == GeoPoint(10.7349, 106.7057), isFalse);
  });

  group('formatRadiusKm', () {
    test('số nguyên không có .0, số lẻ giữ nguyên', () {
      expect(formatRadiusKm(5000), '5');
      expect(formatRadiusKm(10000), '10');
      expect(formatRadiusKm(7500), '7.5');
      expect(formatRadiusKm(2250), '2.25');
    });
  });
}
