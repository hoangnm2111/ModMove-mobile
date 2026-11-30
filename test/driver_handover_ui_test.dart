import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modmove_mobile/features/driver_trip/domain/entities/trip_models.dart';
import 'package:modmove_mobile/features/driver_trip/presentation/widgets/trip_components.dart' show RouteCard;

// DECISIONS 7.2: đơn được chuyển khi hàng đã lên xe tài xế trước → tài xế mới thấy "nhận bàn giao", địa chỉ gốc chỉ để đối chiếu.
DeliveryJob _job({required bool handover}) => DeliveryJob(
      id: '7',
      pickup: '12 Nguyễn Văn Linh, Quận 7',
      dropoff: '85 Điện Biên Phủ, Bình Thạnh',
      pickupPoint: const GeoPoint(10.8012, 106.7415),
      dropoffPoint: const GeoPoint(10.8015, 106.7105),
      createdAt: DateTime(2026, 11, 30),
      handover: handover,
    );

Future<void> _show(WidgetTester tester, DeliveryJob job) =>
    tester.pumpWidget(MaterialApp(home: Scaffold(body: RouteCard(job))));

void main() {
  testWidgets('bàn giao: hiện "Nhận bàn giao tại xe tài xế trước" và địa chỉ gốc để đối chiếu', (tester) async {
    await _show(tester, _job(handover: true));
    expect(find.text('Nhận bàn giao tại xe tài xế trước'), findsOneWidget);
    expect(find.text('Địa chỉ lấy gốc: 12 Nguyễn Văn Linh, Quận 7'), findsOneWidget);
  });

  testWidgets('đơn thường: hiện địa chỉ lấy hàng như cũ', (tester) async {
    await _show(tester, _job(handover: false));
    expect(find.text('12 Nguyễn Văn Linh, Quận 7'), findsOneWidget);
    expect(find.text('Nhận bàn giao tại xe tài xế trước'), findsNothing);
  });
}
