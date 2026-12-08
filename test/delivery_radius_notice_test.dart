import 'package:flutter_test/flutter_test.dart';
import 'package:modmove_mobile/features/driver_trip/presentation/screens/delivery_screen.dart';

/// Câu giới hạn khoảng cách ở màn giao hàng phải đúng với việc còn lại ở bước này (K-19, DECISIONS 5.4).
void main() {
  test('người nhận còn phải trả tiền mặt thì nhắc thu tiền và hoàn tất', () {
    expect(deliveryRadiusNotice(true, 90), 'Chỉ thu tiền và hoàn tất khi cách điểm giao không quá 90 m.');
  });

  test('tiền đã thu ở điểm lấy (người gửi trả) hoặc đã thanh toán PayOS thì chỉ nhắc hoàn tất, không nói thu tiền', () {
    final text = deliveryRadiusNotice(false, 90);
    expect(text, 'Chỉ hoàn tất giao hàng khi cách điểm giao không quá 90 m.');
    expect(text, isNot(contains('thu tiền')));
  });

  test('con số lấy từ cấu hình bán kính', () {
    expect(deliveryRadiusNotice(false, 500), contains('500 m'));
  });
}
