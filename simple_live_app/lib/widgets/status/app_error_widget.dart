import 'package:flutter/widgets.dart';
import 'package:simple_live_app/widgets/status/app_status_view.dart';

class AppErrorWidget extends StatelessWidget {
  final VoidCallback? onRefresh;
  final String errorMsg;
  const AppErrorWidget({this.errorMsg = '', this.onRefresh, super.key});

  @override
  Widget build(BuildContext context) => AppStatusView(
        asset: 'assets/lotties/error.json',
        message: errorMsg.isEmpty ? '加载失败' : errorMsg,
        onRefresh: onRefresh,
      );
}
