import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'platform_config_cubit.dart';

/// Màn dựng riêng (test) có thể không có [PlatformConfigCubit]: khi đó trả null, không lỗi.
PlatformConfigCubit? maybePlatformConfig(BuildContext context) {
  try {
    return context.read<PlatformConfigCubit>();
  } catch (_) {
    return null;
  }
}

/// Dựng lại màn khi số liệu BE đổi (vd. Admin đổi bán kính xác nhận đến nơi, GB-52). Không có cubit thì bỏ qua.
void watchPlatformConfig(BuildContext context) {
  try {
    context.watch<PlatformConfigCubit>();
  } catch (_) {
    // màn dựng riêng (test) không có PlatformConfigCubit
  }
}

/// Giữ số liệu `public/config` mới khi tài xế đang ở màn chuyến đi: tải lại ngay khi mở màn, mỗi [every]
/// và khi app quay lại từ nền. Nhờ vậy Admin đổi bán kính xác nhận đến nơi (0 = ở đâu cũng xác nhận được)
/// thì app áp dụng sau vài giây, không cần chạy lại BE hay build lại app.
class PlatformConfigRefresher extends StatefulWidget {
  const PlatformConfigRefresher({
    super.key,
    required this.child,
    this.every = defaultInterval,
  });

  static const defaultInterval = Duration(seconds: 15);

  final Widget child;
  final Duration every;

  @override
  State<PlatformConfigRefresher> createState() =>
      _PlatformConfigRefresherState();
}

class _PlatformConfigRefresherState extends State<PlatformConfigRefresher>
    with WidgetsBindingObserver {
  Timer? _timer;

  void _reload() => unawaited(maybePlatformConfig(context)?.load());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Không có cubit (màn dựng riêng) thì không hẹn giờ.
    if (maybePlatformConfig(context) == null) return;
    _reload();
    _timer = Timer.periodic(widget.every, (_) => _reload());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
