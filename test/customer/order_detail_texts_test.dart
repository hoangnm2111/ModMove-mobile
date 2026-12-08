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
import 'package:modmove_mobile/features/customer/presentation/order_detail/order_detail_screen.dart';

import 'fixtures.dart';

const _session = Session(accessToken: 'a', refreshToken: 'r', userId: 3, fullName: 'Khách', role: 'Customer');

Future<void> _show(WidgetTester tester, Map<String, dynamic> order) async {
  tester.view.physicalSize = const Size(420, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = ApiClient(
    sessions: MemorySessionStore(_session),
    baseUrl: 'http://api',
    client: MockClient((req) async {
      final body = req.url.path.endsWith('/customer/Orders/8') ? order : paged([]);
      return http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});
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
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  group('tài xế đến điểm lấy: lời nhắc theo lựa chọn ảnh của khách (DECISIONS 6.5)', () {
    testWidgets('khách chọn Có: tài xế chụp ảnh để khách duyệt', (tester) async {
      await _show(tester, orderDetailJson(status: 'Arrived'));
      expect(find.textContaining('chụp ảnh lấy hàng để bạn duyệt'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('khách chọn Không: xe chạy ngay sau khi lấy hàng', (tester) async {
      await _show(tester, {...orderDetailJson(status: 'Arrived'), 'requirePickupPhotos': false});
      expect(find.textContaining('không cần ảnh lấy hàng nên xe chạy ngay'), findsOneWidget);
      expect(find.text('Không cần tài xế chụp'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('đã giao hàng (GB-23)', () {
    String hoursAgo(int h) => DateTime.now().toUtc().subtract(Duration(hours: h)).toIso8601String();

    testWidgets('còn hạn: có nút khiếu nại và thời gian còn lại', (tester) async {
      await _show(tester, orderDetailJson(deliveredAt: hoursAgo(1)));
      expect(find.text('Khiếu nại'), findsOneWidget);
      expect(find.textContaining('hết hạn'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('quá 24 giờ: không còn "(còn đã hết hạn)", báo sắp tự hoàn tất, vẫn xác nhận được', (tester) async {
      await _show(tester, orderDetailJson(deliveredAt: hoursAgo(30)));
      expect(find.textContaining('hết hạn khiếu nại. Đơn sẽ tự hoàn tất trong ít phút'), findsOneWidget);
      expect(find.textContaining('(còn'), findsNothing);
      expect(find.text('Khiếu nại'), findsNothing);
      expect(find.text('Xác nhận đã nhận hàng'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('hàng hoá: khối lượng không có ".0", kích thước ghi rõ dài, rộng, cao', (tester) async {
    await _show(tester, orderDetailJson(deliveredAt: '2026-11-04T16:30:00Z'));
    await tester.scrollUntilVisible(find.text('Kích thước lớn nhất'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('3 kiện • 120 kg'), findsOneWidget);
    expect(find.text('Dài 100 × Rộng 60 × Cao 50 cm'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
