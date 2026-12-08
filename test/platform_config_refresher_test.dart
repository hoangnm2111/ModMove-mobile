import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modmove_mobile/core/config/platform_config.dart';
import 'package:modmove_mobile/core/config/platform_config_cubit.dart';
import 'package:modmove_mobile/core/config/platform_config_refresher.dart';

PlatformConfig radiusConfig(int meters) => PlatformConfig.fromJson({
  'loadingFee': 100000,
  'requiredDeposit': 200000,
  'matchingRadiusKm': 5,
  'rules': {'arrivalRadiusMeters': meters},
});

/// Hiện bán kính đang áp dụng; dựng lại khi cubit đổi số (như màn chuyến đi).
class _RadiusLabel extends StatelessWidget {
  const _RadiusLabel();
  @override
  Widget build(BuildContext context) {
    watchPlatformConfig(context);
    return Text('r=${AppRules.rules.arrivalRadiusMeters}', textDirection: TextDirection.ltr);
  }
}

void main() {
  tearDown(AppRules.reset);

  testWidgets('Admin đổi bán kính: màn chuyến đi tự đọc lại sau mỗi chu kỳ, không cần mở lại app (GB-52)', (tester) async {
    var meters = 500, calls = 0;
    final cubit = PlatformConfigCubit(() async {
      calls++;
      return radiusConfig(meters);
    });
    addTearDown(cubit.close);

    await tester.pumpWidget(BlocProvider.value(
      value: cubit,
      child: const PlatformConfigRefresher(every: Duration(seconds: 15), child: _RadiusLabel()),
    ));
    await tester.pump();
    expect(calls, 1, reason: 'tải ngay khi mở màn');
    expect(find.text('r=500'), findsOneWidget);

    meters = 0; // Admin đặt 0 trên web
    await tester.pump(const Duration(seconds: 15));
    await tester.pump();
    expect(calls, 2);
    expect(find.text('r=0'), findsOneWidget);

    await tester.pumpWidget(const SizedBox()); // rời màn: dừng hẹn giờ
    await tester.pump(const Duration(seconds: 60));
    expect(calls, 2);
  });

  testWidgets('quay lại app từ nền thì tải lại ngay', (tester) async {
    var calls = 0;
    final cubit = PlatformConfigCubit(() async {
      calls++;
      return radiusConfig(500);
    });
    addTearDown(cubit.close);
    await tester.pumpWidget(BlocProvider.value(value: cubit, child: const PlatformConfigRefresher(child: _RadiusLabel())));
    await tester.pump();
    expect(calls, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(calls, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('màn dựng riêng không có cubit thì không lỗi, không hẹn giờ', (tester) async {
    await tester.pumpWidget(const PlatformConfigRefresher(child: _RadiusLabel()));
    expect(find.text('r=${PlatformRules.fallback.arrivalRadiusMeters}'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
