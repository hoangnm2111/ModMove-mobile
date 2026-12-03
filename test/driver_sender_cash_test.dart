import 'package:flutter_test/flutter_test.dart';
import 'package:modmove_mobile/features/driver_trip/domain/entities/trip_models.dart';
import 'package:modmove_mobile/features/driver_trip/presentation/screens/delivery_screen.dart';

// Người gửi trả tiền mặt mà chưa thu tới điểm giao: khoá "Hoàn tất giao hàng", trừ đơn 0 đ (không có gì để thu).
void main() {
  DeliveryJob job({required int fare, PaymentMethod payment = PaymentMethod.cashSender}) => DeliveryJob(
    id: '9',
    pickup: 'A',
    dropoff: 'B',
    pickupPoint: const GeoPoint(10.76, 106.69),
    dropoffPoint: const GeoPoint(10.80, 106.71),
    createdAt: DateTime(2026, 12, 3),
    fare: fare,
    payment: payment,
  );
  ActiveTrip trip(DeliveryJob j, {bool cash = false}) =>
      ActiveTrip(job: j, stage: TripStage.inTransit, cashCollected: cash);

  test('đơn có phí, người gửi chưa trả: chặn hoàn tất', () {
    final j = job(fare: 150000);
    expect(senderCashMissing(j, trip(j)), isTrue);
  });

  test('đơn 0 đ (mã giảm giá trừ hết): không chặn', () {
    final j = job(fare: 0);
    expect(senderCashMissing(j, trip(j)), isFalse);
  });

  test('đã thu tiền người gửi, hoặc không phải người gửi trả tiền mặt: không chặn', () {
    final j = job(fare: 150000);
    expect(senderCashMissing(j, trip(j, cash: true)), isFalse);
    final receiver = job(fare: 150000, payment: PaymentMethod.cashReceiver);
    expect(senderCashMissing(receiver, trip(receiver)), isFalse);
    final payos = job(fare: 150000, payment: PaymentMethod.payos);
    expect(senderCashMissing(payos, trip(payos)), isFalse);
  });
}
