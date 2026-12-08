import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../data/driver_api.dart';
import '../bloc/active_trip_bloc.dart';
import '../widgets/driver_map.dart';
import '../widgets/trip_components.dart';
import '../widgets/trip_contact_actions.dart';
import 'driver_simulation_sheet.dart';
import '../../../../core/config/platform_config.dart';

class PickupNavigationScreen extends StatelessWidget {
  const PickupNavigationScreen({super.key, required this.state});
  final ActiveTripState state;
  @override
  Widget build(BuildContext context) {
    final trip = state.session.trip!;
    // DECISIONS 7.2: được chuyển đơn khi hàng đã lên xe tài xế trước → tới chỗ xe cũ nhận bàn giao, không về điểm lấy gốc.
    final handover = trip.job.handover;
    final place = handover ? 'chỗ nhận bàn giao' : 'điểm lấy';
    return Scaffold(
      appBar: AppHeader(
        handover ? 'Đến chỗ nhận bàn giao' : 'Đến điểm lấy hàng',
        onHelp: tripSimulationAction(context),
      ),
      body: LayoutBuilder(
        builder: (context, size) => SingleChildScrollView(
          child: Column(
            children: [
              SizedBox(
                height: (size.maxHeight - 260).clamp(240, 650).toDouble(),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: DriverMap(
                        route: true,
                        available: state.session.mapAvailable,
                        position: state.session.fix?.point,
                        destination: trip.job.pickupPoint,
                        loadRoute: (from, to) =>
                            context.read<DriverApi>().route(from, to),
                      ),
                    ),
                    Positioned(
                      top: 12,
                      left: 16,
                      right: 70,
                      child: Column(
                        children: [
                          AppCard(
                            shadow: true,
                            onTap: () => context.read<ActiveTripBloc>().add(
                              ExternalNavigationOpened(),
                            ),
                            child: Row(
                              children: [
                                const AppIcon('truck', size: 21),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    state.fresh
                                        ? 'Còn ${km(state.distance)} · ${(state.distance / 260).ceil().clamp(1, 60)} phút'
                                        : 'Đang chờ vị trí GPS',
                                    style: appText(
                                      size: 14,
                                      weight: FontWeight.w700,
                                      color: AppColors.green,
                                    ),
                                  ),
                                ),
                                const AppIcon('chevron-right', size: 16),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          AppCard(
                            shadow: true,
                            child: Row(
                              children: [
                                AppIcon(
                                  state.distance <= 500
                                      ? 'map-pin'
                                      : 'turn-right',
                                  size: 36,
                                  color: AppColors.orange,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        state.distance <= 500
                                            ? 'Bạn đã ở gần $place'
                                            : state.distance > 900
                                            ? 'Rẽ phải sau 300 m'
                                            : 'Đi thẳng đến $place',
                                        style: appText(
                                          size: 15,
                                          weight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        state.distance <= 500
                                            ? (handover ? 'Tìm xe của tài xế trước' : 'Kiểm tra địa chỉ trước khi dừng')
                                            : handover
                                            ? 'Theo bản đồ tới vị trí xe trước'
                                            : 'Vào đường ${trip.job.pickup.replaceFirst(RegExp(r'^\d+\s+'), '').split(',').first}',
                                        style: appText(
                                          size: 12,
                                          color: AppColors.secondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                ),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  children: [
                    Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFCED2DA),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 18),
                    IncidentBanner(trip),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.peach,
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: const AppIcon(
                            'map-pin',
                            color: AppColors.orange,
                            size: 27,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (handover) ...[
                                Text(
                                  'Điểm nhận bàn giao (xe tài xế trước)',
                                  key: const Key('handover-title'),
                                  style: appText(
                                    size: 15,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Địa chỉ lấy hàng gốc: ${trip.job.pickup}',
                                  style: appText(size: 12, color: AppColors.secondary),
                                ),
                              ] else
                                Text(
                                  trip.job.pickup,
                                  style: appText(
                                    size: 15,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                              const SizedBox(height: 5),
                              Text(
                                trip.job.customerPhone.isEmpty
                                    ? trip.job.customerName
                                    : '${trip.job.customerName} · ${trip.job.customerPhone}',
                                style: appText(size: 12),
                              ),
                              if (trip.job.pickupNote != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Ghi chú: ${trip.job.pickupNote}',
                                  style: appText(size: 12, color: AppColors.secondary),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Gọi khách',
                          onPressed: state.busy
                              ? null
                              : () => context.read<ActiveTripBloc>().add(
                                  CustomerCalled(),
                                ),
                          icon: const AppIcon('phone', color: AppColors.orange),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (handover) ...[
                      const Notice(
                        'Đơn được chuyển cho bạn khi hàng đã lên xe tài xế trước. Tới chỗ xe trước, nhận hàng, '
                        'kiểm tra và chụp lại ảnh lấy hàng. Không thấy xe thì gọi Điều phối viên.',
                        icon: 'truck',
                      ),
                      if (trip.job.cash && trip.job.paid)
                        const Notice(
                          'Tiền mặt đã được tài xế trước thu. Nhận lại tiền khi bàn giao hàng (hệ thống không ghi nhận khoản này).',
                          icon: 'warning',
                          peach: true,
                        ),
                      const SizedBox(height: 8),
                    ],
                    // GB-52: bán kính 0 (Admin tắt) thì không cần GPS mới, không hiện giới hạn khoảng cách.
                    if (!ActiveTripState.radiusCheckOff && !state.fresh)
                      const TripError(
                        'Chưa có vị trí GPS mới. Bật lại GPS để xác nhận đến điểm.',
                      ),
                    if (state.error != null) TripError(state.error!),
                    if (state.receipt != null)
                      Notice(
                        state.receipt!,
                        icon: 'check',
                      ),
                    if (!ActiveTripState.radiusCheckOff)
                      Notice(
                        'Chỉ xác nhận khi cách ${handover ? 'chỗ nhận bàn giao' : 'điểm lấy hàng'} không quá ${AppRules.rules.arrivalRadiusMeters} m.',
                        icon: 'warning',
                        peach: true,
                      ),
                    const SizedBox(height: 12),
                    PrimaryButton(
                      handover ? 'Đã đến chỗ nhận bàn giao' : 'Đã đến điểm lấy hàng',
                      key: const Key('arrive-pickup'),
                      busy: state.busy,
                      onPressed: state.canArrive
                          ? () => context.read<ActiveTripBloc>().add(
                              ArrivalRequested(),
                            )
                          : null,
                    ),
                    TextButton(
                      onPressed: state.busy
                          ? null
                          : () => showTripIncident(context),
                      child: const Text('Báo sự cố'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
