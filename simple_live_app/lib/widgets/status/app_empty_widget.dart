import 'package:flutter/widgets.dart';
import 'package:simple_live_app/widgets/status/app_status_view.dart';

class AppEmptyWidget extends StatelessWidget {
  final VoidCallback? onRefresh;
  const AppEmptyWidget({this.onRefresh, super.key});

  @override
  Widget build(BuildContext context) => AppStatusView(
        asset: 'assets/lotties/empty.json',
        message: '暂无内容',
        onRefresh: onRefresh,
      );
}
