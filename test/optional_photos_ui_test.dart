import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
import 'package:modmove_mobile/features/driver_trip/data/repositories/mock_driver_trip_repository.dart';
import 'package:modmove_mobile/features/driver_trip/domain/repositories/driver_trip_repository.dart';
import 'package:modmove_mobile/features/driver_trip/domain/usecases/driver_trip_actions.dart';
import 'package:modmove_mobile/features/driver_trip/presentation/bloc/job_offer_bloc.dart';
import 'package:modmove_mobile/features/driver_trip/presentation/widgets/job_alert_sheet.dart';

import 'customer/fixtures.dart';

const _session = Session(accessToken: 'a', refreshToken: 'r', userId: 3, fullName: 'Khách', role: 'Customer');

void main() {
  // DECISIONS 3.2: hạn ghép 1 ngày nên đồng hồ hiện "24:00:00"; chữ phải nằm gọn trong vòng 66 px.
  testWidgets('đồng hồ ghép đơn dạng giờ nằm gọn một dòng trong vòng tròn', (tester) async {
    final repo = MockDriverTripRepository(delay: Duration.zero, autoOffer: false, clock: () => DateTime(2026, 11, 8, 9));
    final bloc = JobOfferBloc(DriverTripActions(repo));
    repo.setOnline(true);
    await tester.pump(Duration.zero);
    bloc.add(OfferOpened(repo.current.jobs.first.id));
    for (var i = 0; i < 10 && bloc.state.offer == null; i++) {
      await tester.pump(Duration.zero);
    }
    expect(bloc.state.seconds, greaterThan(3600));
    await tester.pumpWidget(
      RepositoryProvider<DriverTripRepository>.value(
        value: repo,
        child: BlocProvider.value(
          value: bloc,
          child: MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: JobAlertSheet())),
        ),
      ),
    );
    await tester.pump();

    final countdown = find.textContaining(RegExp(r'^\d+:\d\d:\d\d$'));
    final paragraph = tester.renderObject<RenderParagraph>(countdown);
    expect(paragraph.size.width, greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity))); // một dòng, không bị cắt
    expect(tester.getRect(countdown).width, lessThanOrEqualTo(66));

    await tester.pumpWidget(const SizedBox());
    bloc.close();
    repo.close();
    await tester.pump();
  });

  // DECISIONS 6.5: tài xế không chụp ảnh thì khách không duyệt gì, không hiện nhãn "Đã duyệt".
  testWidgets('đơn không có ảnh lấy hàng không hiện nhãn đã duyệt', (tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ApiClient(
      sessions: MemorySessionStore(_session),
      baseUrl: 'http://api',
      client: MockClient((req) async {
        final body = req.url.path.endsWith('/customer/Orders/8')
            ? orderDetailJson(status: 'InTransit', proofStatus: 'Verified')
            : paged([]);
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

    await tester.scrollUntilVisible(find.text('Tài xế không chụp ảnh lấy hàng.'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Đã duyệt'), findsNothing);
  });
}
