import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modmove_mobile/core/network/api_client.dart';
import 'package:modmove_mobile/core/session/session_store.dart';
import 'package:modmove_mobile/core/theme/app_theme.dart';
import 'package:modmove_mobile/features/auth/data/auth_api.dart';
import 'package:modmove_mobile/features/auth/presentation/auth_cubit.dart';
import 'package:modmove_mobile/features/customer/data/customer_api.dart';
import 'package:modmove_mobile/features/customer/domain/entities/customer_models.dart';
import 'package:modmove_mobile/features/customer/presentation/order_detail/order_detail_screen.dart';
import 'package:modmove_mobile/features/customer/presentation/widgets/route_map.dart';

import 'fixtures.dart';

const _pickup = GeoPoint(10.70, 106.70), _dropoff = GeoPoint(10.80, 106.70);
const _road = '_p~iF~ps|U_ulLnnqC'; // hai điểm bất kỳ: đủ để coi là có đường thật

String _leg(GeoPoint from, GeoPoint to) => '${from.latitude},${from.longitude}>${to.latitude},${to.longitude}';

void main() {
  group('RouteMap hỏi đường thật', () {
    late List<String> calls;
    var fail = false;
    Future<String?> load(GeoPoint from, GeoPoint to) async {
      calls.add(_leg(from, to));
      if (fail) throw Exception('429');
      return _road;
    }

    Widget map({GeoPoint? driver, GeoPoint? target, String? polyline}) => MaterialApp(
      home: Scaffold(
        body: RouteMap(pickup: _pickup, dropoff: _dropoff, driver: driver, target: target, polyline: polyline, loadRoute: load),
      ),
    );

    setUp(() {
      calls = [];
      fail = false;
    });

    testWidgets('tài xế đang tới điểm lấy: đường từ vị trí tài xế tới điểm lấy', (tester) async {
      await tester.pumpWidget(map(driver: const GeoPoint(10.75, 106.75), target: _pickup));
      expect(calls, [_leg(const GeoPoint(10.75, 106.75), _pickup)]);
    });

    testWidgets('tài xế nhích vài trăm mét thì giữ đường cũ; đi quá 1 km mới hỏi lại', (tester) async {
      await tester.pumpWidget(map(driver: GeoPoint(10.75, 106.75), target: _pickup));
      await tester.pumpWidget(map(driver: GeoPoint(10.75, 106.75), target: _pickup)); // cùng toạ độ, đối tượng mới
      await tester.pumpWidget(map(driver: GeoPoint(10.752, 106.75), target: GeoPoint(10.70, 106.70))); // ~220 m
      expect(calls, hasLength(1));

      await tester.pumpWidget(map(driver: const GeoPoint(10.765, 106.75), target: _pickup)); // ~1,7 km
      expect(calls, [_leg(const GeoPoint(10.75, 106.75), _pickup), _leg(const GeoPoint(10.765, 106.75), _pickup)]);
    });

    testWidgets('đã lấy hàng (đổi nơi tới) thì hỏi đường tới điểm giao', (tester) async {
      await tester.pumpWidget(map(driver: const GeoPoint(10.70, 106.70), target: _pickup));
      await tester.pumpWidget(map(driver: const GeoPoint(10.70, 106.70), target: _dropoff));
      expect(calls.last, _leg(const GeoPoint(10.70, 106.70), _dropoff));
    });

    testWidgets('chưa có GPS tài xế: đường từ điểm lấy tới điểm giao', (tester) async {
      await tester.pumpWidget(map(target: _pickup));
      expect(calls, [_leg(_pickup, _dropoff)]);
    });

    testWidgets('báo giá đã có polyline thì không hỏi BE', (tester) async {
      await tester.pumpWidget(map(polyline: _road));
      expect(calls, isEmpty);
    });

    testWidgets('hỏi lỗi (429, mất mạng) thì không hỏi lại mỗi lần vị trí đổi nhẹ', (tester) async {
      fail = true;
      await tester.pumpWidget(map(driver: const GeoPoint(10.75, 106.75), target: _pickup));
      await tester.pump();
      await tester.pumpWidget(map(driver: const GeoPoint(10.752, 106.75), target: _pickup));
      await tester.pump();
      expect(calls, hasLength(1));
    });
  });

  // Ảnh lỗi: đơn MM20261201005 "Tài xế đang tới điểm lấy" mà bản đồ chỉ nối thẳng hai điểm.
  testWidgets('theo dõi đơn: hỏi BE đường thật từ tài xế tới điểm lấy', (tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final routes = <Uri>[];
    http.Response json(Object body) =>
        http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});
    final api = ApiClient(
      sessions: MemorySessionStore(
        const Session(accessToken: 'a', refreshToken: 'r', userId: 3, fullName: 'Khách', role: 'Customer'),
      ),
      baseUrl: 'http://api',
      client: MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/account/Route')) {
          routes.add(req.url);
          return json({'distanceKm': 3.2, 'durationMinutes': 5, 'polyline': _road});
        }
        if (p.endsWith('/customer/Orders/8/tracking')) {
          return json({
            'orderId': 8,
            'orderStatus': 'Accepted',
            'pickup': {'latitude': 10.70, 'longitude': 106.70},
            'dropoff': {'latitude': 10.80, 'longitude': 106.70},
            'driver': {'latitude': 10.75, 'longitude': 106.75, 'at': '2026-12-01T04:38:00Z', 'isStale': false},
            'eta': {'target': 'Pickup', 'durationMinutes': 5},
          });
        }
        if (p.endsWith('/customer/Orders/8')) return json(orderDetailJson(status: 'Accepted'));
        return json(paged([]));
      }),
    );
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider.value(value: api),
          RepositoryProvider(create: (_) => CustomerApi(api)),
        ],
        child: BlocProvider(
          create: (_) => AuthCubit(api: AuthApi(api), sessions: api.sessions),
          child: MaterialApp(theme: buildAppTheme(), home: const OrderDetailScreen(orderId: 8)),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Theo dõi tài xế'), findsOneWidget);
    expect(routes, hasLength(1));
    expect(routes.single.queryParameters, {
      'fromLatitude': '10.75',
      'fromLongitude': '106.75',
      'toLatitude': '10.7',
      'toLongitude': '106.7',
    });
    await tester.pumpWidget(const SizedBox()); // dừng các bộ hẹn giờ làm mới của màn
  });
}
