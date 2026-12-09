import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:modmove_mobile/core/network/api_client.dart';
import 'package:modmove_mobile/core/session/session_store.dart';
import 'package:modmove_mobile/features/driver_account/driver_account_models.dart';
import 'package:modmove_mobile/features/driver_account/driver_ratings_screen.dart';
import 'package:modmove_mobile/features/driver_account/driver_trips_screen.dart';
import 'package:modmove_mobile/features/driver_account/driver_wallet_screen.dart';
import 'package:modmove_mobile/features/driver_trip/data/driver_api.dart';

import 'driver_backend_test.dart' show FakeBackend;

Widget _host(Widget screen, {FakeBackend? backend}) {
  backend ??= FakeBackend();
  final api = DriverApi(
    ApiClient(
      sessions: MemorySessionStore(
        const Session(accessToken: 'a', refreshToken: 'r', userId: 5, fullName: 'T', role: 'Driver'),
      ),
      client: MockClient(backend.handle),
      baseUrl: 'http://test/api',
    ),
  );
  return RepositoryProvider<DriverApi>.value(value: api, child: MaterialApp(home: screen));
}

void main() {
  testWidgets('ví tài xế hiện số dư, ngân hàng, thu nhập và lịch sử giao dịch từ BE', (tester) async {
    await tester.pumpWidget(_host(const DriverWalletScreen()));
    await tester.pumpAndSettle();
    expect(find.text('500.000đ'), findsOneWidget);
    expect(find.text('Vietcombank'), findsOneWidget);
    expect(find.text('Thực nhận'), findsWidgets);
    expect(find.text('Tổng số dư'), findsOneWidget);
    expect(find.text('620.000đ'), findsWidgets);
    await tester.tap(find.text('Giao dịch'));
    await tester.pumpAndSettle();
    expect(find.text('Thu nhập chuyến'), findsOneWidget);
    expect(find.text('+252.000đ'), findsOneWidget);
    expect(find.text('-20.000đ'), findsOneWidget);
    expect(find.text('Tự bù tiền cọc từ thu nhập'), findsOneWidget);
    expect(find.text('30.000đ'), findsOneWidget);
    await tester.tap(find.text('Rút tiền').first);
    await tester.pumpAndSettle();
    expect(find.text('Chưa có yêu cầu rút tiền.'), findsOneWidget);
  });

  testWidgets('danh sách chuyến lấy từ BE', (tester) async {
    await tester.pumpWidget(_host(const DriverTripsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('#MMDEMO010'), findsOneWidget);
    expect(find.text('Thực nhận 189.000đ'), findsOneWidget);
  });

  testWidgets('đánh giá hiện điểm trung bình, phân bố và nhận xét', (tester) async {
    await tester.pumpWidget(_host(const DriverRatingsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('3,5'), findsOneWidget);
    expect(find.text('2 đánh giá'), findsOneWidget);
    expect(find.text('Giao nhanh, thân thiện'), findsOneWidget);
  });

  test('câu nhắc rút tiền theo DECISIONS 5.1', () {
    DriverWallet w({required bool active}) => DriverWallet.fromJson({
      'walletStatus': 'Active',
      'depositBalance': 200000,
      'earningsBalance': 50000,
      'walletTotal': 250000,
      'missingDepositAmount': 0,
      'maxWithdrawableAmount': active ? 50000 : 250000,
      'requiredDeposit': 200000,
      'canReceiveOrders': true,
      'hasActiveOrder': active,
      'pendingWithdrawalAmount': 0,
    });
    expect(withdrawSplitNote(w(active: false)), contains('trừ vào tiền cọc'));
    expect(withdrawSplitNote(w(active: false)), contains('200.000đ'));
    expect(withdrawSplitNote(w(active: false)), contains('50.000đ'));
    expect(withdrawSplitNote(w(active: true)), isNot(contains('trừ vào tiền cọc')));
    expect(withdrawDoneWarning({'depositBelowRequired': true, 'depositBalanceAfter': 150000}, 200000), contains('150.000đ'));
    expect(withdrawDoneWarning({'depositBelowRequired': false, 'depositBalanceAfter': 250000}, 200000), isNull);
  });

  testWidgets('hộp rút tiền nói rõ trừ thu nhập trước, rồi trừ cọc (UC-DRV-22)', (tester) async {
    await tester.pumpWidget(_host(const DriverWalletScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(ListView), matching: find.text('Rút tiền')).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('trừ vào tiền cọc'), findsOneWidget);
  });

  testWidgets('doanh thu liệt kê từng chuyến với chi tiết cước (UC-DRV-23)', (tester) async {
    await tester.pumpWidget(_host(const DriverWalletScreen()));
    await tester.pumpAndSettle();
    final item = find.byKey(const Key('earning-MMDEMO010'));
    final list = find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(item, 200, scrollable: list);
    await tester.drag(list, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#MMDEMO010'));
    await tester.pumpAndSettle();
    await tester.drag(list, const Offset(0, -600));
    await tester.pumpAndSettle();
    for (final t in ['Cước quãng đường', '180.000đ', 'Phí bốc xếp', '50.000đ', 'Giảm giá', '-20.000đ', 'Thực nhận', '189.000đ']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
  });

  testWidgets('kỳ không có chuyến hoàn thành thì báo rõ', (tester) async {
    await tester.pumpWidget(_host(const DriverWalletScreen(), backend: FakeBackend()..earningItems = []));
    await tester.pumpAndSettle();
    final empty = find.text('Chưa có chuyến hoàn thành trong kỳ này.');
    await tester.scrollUntilVisible(
      empty,
      200,
      scrollable: find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first,
    );
    expect(empty, findsOneWidget);
  });
}
