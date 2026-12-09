import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modmove_mobile/app/app.dart';
import 'package:modmove_mobile/core/widgets/app_widgets.dart';
import 'package:modmove_mobile/features/driver_trip/data/repositories/mock_driver_trip_repository.dart';
import 'package:modmove_mobile/features/driver_trip/domain/entities/trip_models.dart';
import 'package:modmove_mobile/features/driver_trip/domain/repositories/driver_trip_repository.dart';

import 'driver_trip_ui_test.dart' show AssetCargoPhotos, clickTrip;

/// DECISIONS 6.5: khách chọn lúc đặt đơn có cần tài xế chụp ảnh hàng để duyệt hay không;
/// màn hình tài xế hiện đúng loại hàng và kích thước khách khai (không còn chữ viết cứng).
Future<MockDriverTripRepository> _toInspection(
  WidgetTester tester, {
  required bool requirePickupPhotos,
  String? cargoNotes,
  List<String> cargoPhotoUrls = const [],
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = MockDriverTripRepository(
    delay: Duration.zero,
    autoOffer: false,
    requirePickupPhotos: requirePickupPhotos,
    cargoNotes: cargoNotes,
    cargoPhotoUrls: cargoPhotoUrls,
  );
  await tester.runAsync(() => repo.setOnline(true));
  await tester.pumpWidget(ModMoveApp(screen: 'driver-home', tripRepository: repo, cargoPhotos: AssetCargoPhotos()));
  await tester.pumpAndSettle();
  await tester.tap(find.text('12 Nguyễn Văn Linh, Quận 7'));
  await tester.pumpAndSettle();
  await clickTrip(tester, find.text('Xem chi tiết'));

  // Chi tiết đơn: loại hàng + kích thước khách khai, không phải thùng xe viết cứng
  expect(find.textContaining('Thùng xe 3,1'), findsNothing);
  expect(find.text('Đồ nội thất · Lớn nhất: Dài 120 × Rộng 60 × Cao 80 cm'), findsOneWidget);
  expect(
    find.text(requirePickupPhotos ? 'Khách yêu cầu chụp ảnh hàng khi lấy để duyệt trước khi chạy.' : 'Khách không yêu cầu ảnh lấy hàng.'),
    findsOneWidget,
  );

  await tester.tap(find.byKey(const Key('accept-job')));
  await tester.pumpAndSettle();
  await tester.runAsync(() => repo.simulate(TripSimulation.nearPickup));
  await tester.pumpAndSettle();
  await clickTrip(tester, find.byKey(const Key('arrive-pickup')));
  expect(repo.current.trip!.stage, TripStage.arrived);
  for (var i = 0; i < 4; i++) {
    await clickTrip(tester, find.byKey(Key('cargo-check-$i')));
  }
  return repo;
}

void main() {
  testWidgets('khách chọn Có: bắt buộc đủ 2 ảnh, chưa có ảnh thì không bấm xác nhận được', (tester) async {
    final repo = await _toInspection(tester, requirePickupPhotos: true);
    addTearDown(repo.close);

    expect(find.text('Ảnh bằng chứng 0/5 (ít nhất 2)'), findsOneWidget);
    expect(find.byKey(const Key('pickup-photos-required')), findsOneWidget);
    expect(find.byKey(const Key('pickup-photos-skipped')), findsNothing);
    expect(tester.widget<PrimaryButton>(find.byKey(const Key('submit-inspection'))).onPressed, isNull);
    // Kiểm tra hàng theo số liệu khách khai, không còn "Đồ gia dụng" / "xe 1 tấn"
    expect(find.byKey(const Key('inspection-cargo-type')), findsOneWidget);
    expect(find.text('Đồ nội thất'), findsOneWidget);
    expect(find.textContaining('Đồ gia dụng'), findsNothing);
    expect(find.textContaining('xe 1 tấn'), findsNothing);
    expect(find.textContaining('Dài 120 × Rộng 60 × Cao 80 cm'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('khách chọn Không: ẩn phần chụp ảnh, xác nhận xong là chuyến chạy luôn', (tester) async {
    final repo = await _toInspection(tester, requirePickupPhotos: false);
    addTearDown(repo.close);

    expect(find.byKey(const Key('pickup-photos-skipped')), findsOneWidget);
    expect(find.byKey(const Key('photo-0')), findsNothing);
    expect(find.textContaining('Ảnh bằng chứng'), findsNothing);

    await clickTrip(tester, find.byKey(const Key('submit-inspection')));
    expect(repo.current.trip!.stage, TripStage.inTransit);
    expect(find.text('Đang chờ khách xác nhận'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('màn kiểm tra hàng hiện ghi chú và ảnh hàng khách gửi (UC-DRV-09, GB-06)', (tester) async {
    final repo = await _toInspection(
      tester,
      requirePickupPhotos: true,
      cargoNotes: 'Dễ vỡ, xếp nhẹ',
      cargoPhotoUrls: const ['https://x/c1.jpg', 'https://x/c2.jpg'],
    );
    addTearDown(repo.close);
    // Các lần bấm danh sách kiểm tra đã cuộn màn xuống; cuộn lại lên đầu để thấy thẻ hàng.
    await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('inspection-cargo-notes')), findsOneWidget);
    expect(find.text('Dễ vỡ, xếp nhẹ'), findsOneWidget);
    expect(find.byKey(const Key('inspection-cargo-photos')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('đơn không có ghi chú, không có ảnh hàng: không hiện khối trống', (tester) async {
    final repo = await _toInspection(tester, requirePickupPhotos: true);
    addTearDown(repo.close);
    await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('inspection-cargo-type')), findsOneWidget);
    expect(find.byKey(const Key('inspection-cargo-notes')), findsNothing);
    expect(find.byKey(const Key('inspection-cargo-photos')), findsNothing);
    expect(find.textContaining('null'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
