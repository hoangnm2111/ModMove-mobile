import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/config/platform_config_refresher.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../domain/entities/trip_models.dart';
import '../bloc/active_trip_bloc.dart';
import 'pickup_navigation_screen.dart';
import 'cargo_inspection_screen.dart';
import 'delivery_screen.dart';
import 'pickup_approval_screen.dart';

class ActiveTripScreen extends StatelessWidget {
  const ActiveTripScreen({super.key});
  @override
  /// GB-52: bán kính xác nhận đến nơi do Admin chỉnh; [PlatformConfigRefresher] đọc lại `public/config` định kỳ
  /// và [watchPlatformConfig] dựng lại các bước khi số đổi, không cần mở lại app.
  Widget build(BuildContext context) => PlatformConfigRefresher(
    child: BlocBuilder<ActiveTripBloc, ActiveTripState>(
      builder: (context, state) {
        watchPlatformConfig(context);
        final trip = state.session.trip;
        if (trip == null || !trip.ongoing) {
          return Scaffold(
            appBar: const AppHeader('Chuyến giao hàng'),
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const Notice(
                    'Chuyến đã hủy hoặc không còn hoạt động.',
                    icon: 'warning',
                  ),
                  const SizedBox(height: 16),
                  PrimaryButton(
                    'Về trang chủ',
                    onPressed: () =>
                        Navigator.popUntil(context, (route) => route.isFirst),
                  ),
                ],
              ),
            ),
          );
        }
        if (trip.stage == TripStage.accepted) {
          return PickupNavigationScreen(state: state);
        }
        if (trip.editable) return CargoInspectionScreen(tripState: state);
        if (trip.stage == TripStage.pickedUp) {
          return PickupApprovalScreen(state: state);
        }
        return DeliveryScreen(state: state);
      },
    ),
  );
}
