import 'package:get/get.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/modules/mine/account/web_login/login_spec.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/sync_client_info_model.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/sync_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

/// APP页面跳转封装
/// * 需要参数的页面都应使用此类
/// * 如不需要参数，可以使用Get.toNamed
class AppNavigator {
  /// 跳转至分类详情
  static void toCategoryDetail({required Site site, required LiveSubCategory category}) {
    Get.toNamed(RoutePath.kCategoryDetail, arguments: [site, category]);
  }

  /// 跳转至直播间
  static void toLiveRoomDetail({required Site site, required String roomId}) async {
    // 不再提示
    Get.toNamed(RoutePath.kLiveRoomDetail, arguments: site, parameters: {
      "roomId": roomId,
    });
  }

  static Future<bool> toQRCoreLogin({required Account account}) async {
    if (account.siteId == Constant.kDouyin) {
      return toAccountWebLogin(account: account, qrMode: true);
    }
    if (!LoginSpec.platforms.containsKey(account.siteId)) return false;
    return await Get.toNamed(RoutePath.kAccountQRLogin, arguments: account.copyWith(credential: '')) == true;
  }

  static Future<bool> toAccountWebLogin({required Account account, bool qrMode = false}) async {
    final site = LoginSpec.platforms[account.siteId];
    if (site == null) return false;
    final request = WebLoginRequest(account.copyWith(credential: ''), qrMode: qrMode && site.isDouyin);
    return await Get.toNamed(RoutePath.kAccountWebLogin, arguments: request) == true;
  }

  /// 跳转至同步设备
  static Future toSyncDevice(SyncClinet client, SyncClientInfoModel info) async {
    await Get.toNamed(
      RoutePath.kLocalSyncDevice,
      arguments: {
        "client": client,
        "info": info,
      },
    );
  }

  /// 跳转至关注用户信息详情
  static void toFollowInfo(FollowUser follow) {
    Get.toNamed(RoutePath.kFollowInfo, arguments: follow);
  }
}
