import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../domain/entities/trip_models.dart';

String vnd(int amount) =>
    '${amount.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.')}đ';
String km(double meters) =>
    '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

class TripBadge extends StatelessWidget {
  const TripBadge(
    this.text, {
    super.key,
    this.color = AppColors.orange,
    this.background = AppColors.peach,
    this.icon,
  });
  final String text;
  final Color color, background;
  final String? icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          AppIcon(icon!, size: 16, color: color),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            text,
            style: appText(size: 11, weight: FontWeight.w600, color: color),
          ),
        ),
      ],
    ),
  );
}

class RouteCard extends StatelessWidget {
  const RouteCard(this.job, {super.key, this.distance, this.compact = false});
  final DeliveryJob job;
  final String? distance;
  final bool compact;
  @override
  Widget build(BuildContext context) => AppCard(
    padding: EdgeInsets.all(compact ? 10 : 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            const SizedBox(height: 4),
            Container(
              width: 13,
              height: 13,
              decoration: const BoxDecoration(
                color: AppColors.green,
                shape: BoxShape.circle,
              ),
            ),
            ...List.generate(
              compact ? 3 : 6,
              (_) => Container(
                width: 2,
                height: 3,
                color: AppColors.secondary,
                margin: const EdgeInsets.only(top: 3),
              ),
            ),
            const AppIcon('map-pin', size: 23, color: AppColors.orange),
          ],
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                // 7.2: hàng đang trên xe tài xế trước, điểm đến là chỗ xe đó; địa chỉ gốc chỉ để đối chiếu
                job.handover ? 'Nhận bàn giao tại xe tài xế trước' : job.pickup,
                style: appText(
                  size: compact ? 12 : 15,
                  weight: FontWeight.w600,
                ),
              ),
              if (job.handover)
                Text(
                  'Địa chỉ lấy gốc: ${job.pickup}',
                  style: appText(size: 12, color: AppColors.secondary),
                ),
              if (distance != null) ...[
                const SizedBox(height: 5),
                Text(
                  'Cách bạn $distance',
                  style: appText(size: 12, color: AppColors.secondary),
                ),
              ],
              if (job.pickupNote != null) _note(job.pickupNote!),
              SizedBox(height: compact ? 10 : 24),
              Text(
                job.dropoff,
                style: appText(
                  size: compact ? 12 : 15,
                  weight: FontWeight.w600,
                ),
              ),
              if (job.dropoffNote != null) _note(job.dropoffNote!),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.only(top: 5),
    child: Text('Ghi chú: $text', style: appText(size: 12, color: AppColors.secondary)),
  );
}

class TripMetrics extends StatelessWidget {
  const TripMetrics(this.job, {super.key, this.vehicle = true});
  final DeliveryJob job;
  final bool vehicle;
  @override
  Widget build(BuildContext context) => AppCard(
    child: IntrinsicHeight(
      child: Row(
        children: [
          Expanded(
            child: _metric(
              'map-pin',
              '${job.distanceKm.toString().replaceAll('.', ',')} km',
              'Tổng quãng đường',
            ),
          ),
          const VerticalDivider(width: 14),
          Expanded(
            child: _metric(
              'clock',
              '${job.minutes} phút',
              'Thời gian ước tính',
            ),
          ),
          if (vehicle) ...[
            const VerticalDivider(width: 14),
            Expanded(child: _metric('truck', job.vehicle, 'Loại xe')),
          ],
        ],
      ),
    ),
  );
  Widget _metric(String icon, String value, String label) => Column(
    children: [
      AppIcon(icon, size: 25),
      const SizedBox(height: 8),
      Text(
        value,
        textAlign: TextAlign.center,
        style: appText(size: 13, weight: FontWeight.w700),
      ),
      const SizedBox(height: 3),
      Text(
        label,
        textAlign: TextAlign.center,
        style: appText(size: 10, color: AppColors.secondary),
      ),
    ],
  );
}

class TripError extends StatelessWidget {
  const TripError(this.message, {super.key, this.retry});
  final String message;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: AppCard(
      color: AppColors.redBg,
      borderColor: AppColors.red.withValues(alpha: .2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message, style: appText(size: 13, color: AppColors.red)),
          if (retry != null)
            TextButton(onPressed: retry, child: const Text('Thử lại')),
        ],
      ),
    ),
  );
}

/// Tiến trình cả chuyến: lấy hàng (0–1), đang giao (2), đã đến điểm giao (3), hoàn tất (4).
/// [step] là bước hiện tại (0-based): các bước trước đó hiện dấu tích.
class PickupStepper extends StatelessWidget {
  const PickupStepper(this.step, {super.key});
  final int step;

  static const labels = ['Đến điểm lấy', 'Kiểm tra hàng', 'Đang giao', 'Đến điểm giao', 'Hoàn tất'];

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(
        labels.length,
        (i) => Expanded(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Divider(color: i == 0 ? Colors.transparent : (i <= step ? AppColors.green : AppColors.line)),
                  ),
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < step
                          ? AppColors.green
                          : i == step
                          ? AppColors.orange
                          : AppColors.pale,
                      border: Border.all(color: i <= step ? Colors.transparent : AppColors.line),
                    ),
                    child: i < step
                        ? const AppIcon('check', color: Colors.white, size: 16)
                        : Text(
                            '${i + 1}',
                            style: appText(weight: FontWeight.w600, color: i == step ? Colors.white : AppColors.secondary),
                          ),
                  ),
                  Expanded(
                    child: Divider(color: i == labels.length - 1 ? Colors.transparent : (i < step ? AppColors.green : AppColors.line)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                labels[i],
                textAlign: TextAlign.center,
                maxLines: 2,
                style: appText(
                  size: 9.5,
                  weight: i == step ? FontWeight.w700 : FontWeight.w400,
                  color: i == step ? AppColors.orange : AppColors.secondary,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Banner sự cố trên màn chuyến. Sự cố do tài xế báo còn mở: chuyến tạm dừng (banner đỏ/xanh, bấm xem chi tiết).
/// Sự cố do khách báo: chỉ nhắc, không khóa nút.
class IncidentBanner extends StatelessWidget {
  const IncidentBanner(this.trip, {super.key});
  final ActiveTrip trip;

  @override
  Widget build(BuildContext context) {
    final blocking = trip.blockingIncident;
    final customer = trip.customerOpenIncident;
    if (blocking == null && customer == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (blocking != null)
          _banner(
            context,
            key: const Key('incident-banner-blocking'),
            incident: blocking,
            text: blocking.status == IncidentStatus.inProgress
                ? 'Điều phối viên đang xử lý sự cố #${blocking.id}'
                : 'Đã gửi sự cố #${blocking.id} · Đang chờ điều phối viên',
            sub: 'Chuyến tạm dừng: các bước đến nơi, lấy hàng, giao hàng bị khóa.',
            color: blocking.status == IncidentStatus.inProgress ? AppColors.peach : AppColors.redBg,
            border: blocking.status == IncidentStatus.inProgress ? AppColors.orange : AppColors.red,
          ),
        if (customer != null)
          _banner(
            context,
            key: const Key('incident-banner-customer'),
            incident: customer,
            text: switch (customer.reportedByRole) {
              'Dispatcher' => 'Điều phối viên đã ghi nhận sự cố, đang xử lý',
              'Driver' => 'Sự cố từ tài xế trước, điều phối viên đang xử lý',
              _ => 'Khách đã báo sự cố, điều phối viên đang xử lý',
            },
            sub: 'Bạn vẫn tiếp tục chuyến bình thường.',
            color: AppColors.pale,
            border: AppColors.line,
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _banner(
    BuildContext context, {
    required Key key,
    required TripIncident incident,
    required String text,
    required String sub,
    required Color color,
    required Color border,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: AppCard(
      key: key,
      color: color,
      borderColor: border,
      onTap: () => Navigator.pushNamed(context, '/driver-incident', arguments: incident.id),
      child: Row(
        children: [
          const AppIcon('warning', size: 22, color: AppColors.orange),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: appText(size: 13, weight: FontWeight.w700)),
                Text(sub, style: appText(size: 11.5, color: AppColors.secondary)),
              ],
            ),
          ),
          const AppIcon('chevron-right', size: 16),
        ],
      ),
    ),
  );
}

/// Hộp xác nhận trước khi ghi nhận đã thu tiền mặt. Trả về true khi tài xế đồng ý.
Future<bool> confirmCashCollected(BuildContext context, String amount, String payer) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Xác nhận thu tiền'),
      content: Text('Bạn đã nhận đủ $amount tiền mặt từ $payer?'),
      actions: [
        TextButton(key: const Key('cash-confirm-no'), onPressed: () => Navigator.pop(dialog, false), child: const Text('Chưa')),
        FilledButton(key: const Key('cash-confirm-yes'), onPressed: () => Navigator.pop(dialog, true), child: const Text('Đã nhận')),
      ],
    ),
  );
  return ok == true;
}
