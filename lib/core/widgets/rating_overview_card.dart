import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'app_widgets.dart';

/// Thẻ tổng quan đánh giá: điểm trung bình, số đánh giá và phân bố 5..1 sao.
/// Dùng chung cho tài xế (số liệu BE) và khách (app tự tính, xem `ratingOverview`).
class RatingOverviewCard extends StatelessWidget {
  const RatingOverviewCard({
    super.key,
    required this.average,
    required this.total,
    required this.distribution,
  });

  /// null khi chưa có đánh giá nào (hiện "—").
  final double? average;
  final int total;

  /// distribution[0] = số 5★ … distribution[4] = số 1★.
  final List<int> distribution;

  @override
  Widget build(BuildContext context) => AppCard(
      child: Row(
        children: [
          Column(
            children: [
              Text(
                average == null
                    ? '—'
                    : average!
                          .toStringAsFixed(1)
                          .replaceAll('.', ','),
                style: appText(
                  size: 34,
                  weight: FontWeight.w800,
                  color: AppColors.orange,
                ),
              ),
              Text(
                '$total đánh giá',
                style: appText(size: 11, color: AppColors.secondary),
              ),
            ],
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              children: [
                for (var i = 0; i < 5; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 26,
                          child: Text(
                            '${5 - i}★',
                            style: appText(size: 11),
                          ),
                        ),
                        Expanded(
                          child: LinearProgressIndicator(
                            value: total == 0
                                ? 0
                                : distribution[i] /
                                      total,
                            minHeight: 6,
                            color: AppColors.orange,
                            backgroundColor: AppColors.pale,
                          ),
                        ),
                        SizedBox(
                          width: 26,
                          child: Text(
                            '${distribution[i]}',
                            textAlign: TextAlign.right,
                            style: appText(size: 11),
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
    );
}
