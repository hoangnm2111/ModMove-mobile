import 'package:flutter_test/flutter_test.dart';
import 'package:modmove_mobile/features/driver_account/driver_account_models.dart';

void main() {
  Map<String, dynamic> trip([Map<String, dynamic> extra = const {}]) => {
    'id': 98,
    'orderCode': 'MM20261201005',
    'orderStatus': 'InTransit',
    'pickupAddress': 'A',
    'dropoffAddress': 'B',
    'totalFee': 300000,
    'commissionAmount': 30000,
    'driverEarning': 270000,
    'paymentMethod': 'Cash',
    'customerName': 'Khách',
    'createdAt': '2026-12-01T04:00:00Z',
    ...extra,
  };

  group('DriverTripSummary – chuyến đã chuyển cho tài xế khác (DECISIONS 7.2)', () {
    test('hiện "Đã có tài xế thay thế" và lấy mốc thời gian lúc chuyển', () {
      final s = DriverTripSummary.fromJson(trip({
        'commissionAmount': 0,
        'driverEarning': 0,
        'reassignedAway': true,
        'reassignedAt': '2026-12-01T04:58:22Z',
      }));

      expect(s.reassigned, isTrue);
      expect(s.statusLabel, 'Đã có tài xế thay thế');
      expect(s.earning, 0);
      expect(s.at!.toUtc(), DateTime.parse('2026-12-01T04:58:22Z'));
    });

    test('chuyến của chính tài xế giữ nhãn trạng thái thường', () {
      final s = DriverTripSummary.fromJson(trip());

      expect(s.reassigned, isFalse);
      expect(s.statusLabel, 'Đang giao');
      expect(s.earning, 270000);
    });
  });
}
