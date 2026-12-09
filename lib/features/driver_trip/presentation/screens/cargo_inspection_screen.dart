import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../customer/presentation/widgets/customer_widgets.dart'
    show PhotoStrip;
import '../../domain/entities/trip_models.dart';
import '../bloc/active_trip_bloc.dart';
import '../bloc/evidence_cubit.dart';
import '../widgets/cargo_photo_tile.dart';
import '../widgets/trip_components.dart';
import '../widgets/trip_contact_actions.dart';
import 'driver_simulation_sheet.dart';
import '../../../../core/config/platform_config.dart';

class CargoInspectionScreen extends StatelessWidget {
  const CargoInspectionScreen({super.key, required this.tripState});
  final ActiveTripState tripState;
  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<EvidenceCubit, EvidenceState>(
    builder: (context, state) {
      final trip = tripState.session.trip!;
      final job = trip.job;
      // Đã thu rồi (VD tài xế trước thu trước khi đổi tài xế, 7.2) thì không bắt thu lại; repository cũng bỏ qua khi đã Paid.
      final needsCash = job.payment == PaymentMethod.cashSender && !job.paid;
      // GB-11, DECISIONS 6.5: khách chọn lúc đặt đơn có duyệt ảnh lấy hàng hay không.
      final requiredPhotos = job.requiredPickupPhotos;
      final maxPhotos = AppRules.rules.maxPickupPhotos;
      // Luôn hiện đủ ô bắt buộc, thêm 1 ô trống sau ảnh cuối cùng cho tới khi đủ tối đa.
      final lastSlot = state.items.keys.fold(-1, (a, b) => a > b ? a : b);
      final slots = (lastSlot + 2).clamp(requiredPhotos, maxPhotos < requiredPhotos ? requiredPhotos : maxPhotos);
      return Scaffold(
        appBar: AppHeader(
          'Kiểm tra hàng',
          onHelp: tripSimulationAction(context),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: PrimaryButton(
              'Xác nhận đã lấy hàng',
              key: const Key('submit-inspection'),
              busy: state.busy,
              onPressed: state.ready && (!needsCash || state.cashCollected) && !tripState.paused
                      && state.uploadedCount >= requiredPhotos
                  ? context.read<EvidenceCubit>().submit
                  : null,
            ),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          children: [
            const PickupStepper(1),
            IncidentBanner(trip),
            if (job.handover)
              Notice(
                'Nhận bàn giao từ tài xế trước: kiểm tra đủ hàng, tình trạng hàng'
                '${requiredPhotos > 0 ? ' và chụp lại ảnh hàng để khách duyệt' : ''}. Ghi rõ chênh lệch (nếu có) vào ghi chú.'
                '${job.cash && job.paid ? ' Nhận lại tiền mặt tài xế trước đã thu.' : ''}',
                key: const Key('handover-inspection'),
                icon: 'truck',
              ),
            if (trip.review == EvidenceReview.rejected)
              TripError(
                '${trip.reason}\nLần gửi ${trip.attempts}/${AppRules.rules.maxPickupSubmissions}. Chụp lại ít nhất $requiredPhotos ảnh trước khi gửi.',
              ),
            if (state.error != null) TripError(state.error!),
            if (tripState.error != null) TripError(tripState.error!),
            if (tripState.receipt != null)
              Notice(
                tripState.receipt!,
                icon: 'check',
              ),
            AppCard(
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: const BoxDecoration(
                      color: AppColors.peach,
                      shape: BoxShape.circle,
                    ),
                    child: const AppIcon('box', color: AppColors.orange),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${job.boxes} kiện hàng · ${job.weightKg} kg',
                          style: appText(size: 15, weight: FontWeight.w700),
                        ),
                        Text(
                          job.cargoName,
                          key: const Key('inspection-cargo-type'),
                          style: appText(size: 12, color: AppColors.secondary),
                        ),
                        if (job.cargoNotes != null)
                          Text(
                            job.cargoNotes!,
                            key: const Key('inspection-cargo-notes'),
                            style: appText(size: 12, color: AppColors.secondary),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const SectionTitle('Danh sách kiểm tra', size: 15),
            const SizedBox(height: 8),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Column(
                children: List.generate(
                  4,
                  (i) => Column(
                    children: [
                      if (i > 0) const Divider(height: 1, indent: 36),
                      InkWell(
                        key: Key('cargo-check-$i'),
                        onTap: state.busy
                            ? null
                            : () => context.read<EvidenceCubit>().check(
                                i,
                                !state.checklist[i],
                              ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Semantics(
                                checked: state.checklist[i],
                                label: _labels[i],
                                child: Container(
                                  width: 25,
                                  height: 25,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: state.checklist[i]
                                        ? AppColors.green
                                        : Colors.white,
                                    border: Border.all(
                                      color: state.checklist[i]
                                          ? AppColors.green
                                          : AppColors.line,
                                    ),
                                  ),
                                  child: state.checklist[i]
                                      ? const AppIcon(
                                          'check',
                                          color: Colors.white,
                                          size: 17,
                                        )
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _labels[i],
                                      style: appText(
                                        size: 12.5,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      // Số liệu khách khai khi đặt đơn, để tài xế đối chiếu với hàng thật.
                                      [
                                        '${job.cargoName} theo đơn hàng',
                                        '${job.boxes} / ${job.boxes} kiện hàng',
                                        [
                                          'Tổng ${job.weightKg} kg',
                                          if (job.cargoSize != null) job.cargoSize!,
                                          if (job.vehicle.isNotEmpty) 'Phù hợp ${job.vehicle}',
                                        ].join(' · '),
                                        'Không móp méo, không hư hỏng',
                                      ][i],
                                      style: appText(
                                        size: 11,
                                        color: AppColors.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const AppIcon('chevron-right', size: 16),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            // GB-06: ảnh khách chụp lúc đặt đơn, để tài xế đối chiếu trước khi chụp ảnh lấy hàng.
            if (job.cargoPhotoUrls.isNotEmpty) ...[
              const SectionTitle('Ảnh hàng khách chụp', size: 15),
              const SizedBox(height: 8),
              PhotoStrip(
                job.cargoPhotoUrls,
                size: 64,
                key: const Key('inspection-cargo-photos'),
              ),
              const SizedBox(height: 14),
            ],
            if (requiredPhotos > 0) ...[
              SectionTitle('Ảnh bằng chứng ${state.uploadedCount}/$maxPhotos (ít nhất $requiredPhotos)', size: 15),
              Text(
                'Khách yêu cầu kiểm tra hàng: chụp $requiredPhotos–$maxPhotos ảnh, khách duyệt ảnh thì xe mới chạy.',
                key: const Key('pickup-photos-required'),
                style: appText(size: 12, color: AppColors.secondary),
              ),
              const SizedBox(height: 8),
              for (var row = 0; row < slots; row += 2)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: CargoPhotoTile(slot: row, state: state)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: row + 1 < slots
                            ? CargoPhotoTile(slot: row + 1, state: state)
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
            ] else
              const Notice(
                'Khách không yêu cầu ảnh lấy hàng: kiểm tra xong bấm "Xác nhận đã lấy hàng" là bắt đầu giao.',
                key: Key('pickup-photos-skipped'),
                icon: 'info',
              ),
            const SizedBox(height: 12),
            if (needsCash) ...[
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  'Xác nhận đã thu ${vnd(job.fare)} từ người gửi',
                  style: appText(size: 13, weight: FontWeight.w600),
                ),
                value: state.cashCollected,
                // Người gửi trả tiền thì chỉ thu được khi đang ở điểm lấy hàng; phải xác nhận trước khi ghi nhận.
                onChanged: state.busy || !tripState.atPickup
                    ? null
                    : (v) async {
                        final cubit = context.read<EvidenceCubit>();
                        if (v == true && !await confirmCashCollected(context, vnd(job.fare), 'người gửi')) return;
                        cubit.setCashCollected(v!);
                      },
              ),
              const SizedBox(height: 8),
            ],
            const SectionTitle('Ghi chú chênh lệch', size: 13),
            const SizedBox(height: 6),
            TextFormField(
              key: ValueKey('note-${job.id}'),
              initialValue: state.note,
              enabled: !state.busy,
              maxLength: 500,
              maxLines: 2,
              minLines: 1,
              onChanged: context.read<EvidenceCubit>().setNote,
              decoration: const InputDecoration(
                counterText: '',
              ),
            ),
            const SizedBox(height: 9),
            AppCard(
              color: AppColors.pale,
              onTap: state.busy ? null : () => showTripIncident(context),
              padding: const EdgeInsets.all(9),
              child: Row(
                children: [
                  const AppIcon(
                    'warning',
                    size: 20,
                    color: AppColors.secondary,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Hàng không khớp? Báo sự cố',
                      style: appText(size: 12),
                    ),
                  ),
                  const AppIcon('chevron-right', size: 17),
                ],
              ),
            ),
            const SizedBox(height: 5),
          ],
        ),
      );
    },
  );
  static const _labels = [
    'Đúng loại hàng',
    'Đủ số lượng',
    'Đúng tải trọng & kích thước',
    'Bao bì nguyên vẹn',
  ];
}
