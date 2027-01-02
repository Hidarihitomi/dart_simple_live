import 'dart:io';
import 'dart:math' as math;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:simple_live_app/widgets/coui/coui_bottom_sheet.dart';
import 'package:simple_live_app/widgets/coui/coui_edit_dialog.dart';
import 'package:simple_live_app/widgets/coui/coui_dialog.dart';
import 'package:simple_live_app/widgets/coui/coui_side_panel.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils/permission_handler.dart';
import 'package:simple_live_app/requests/common_request.dart';
import 'package:url_launcher/url_launcher_string.dart';

export 'package:simple_live_app/widgets/coui/coui_edit_dialog.dart' show TextEditItem, TextValidate;

class Utils {
  static late PackageInfo packageInfo;
  static DateFormat dateFormat = DateFormat("MM-dd HH:mm");
  static DateFormat dateFormatWithYear = DateFormat("yyyy-MM-dd HH:mm");
  static DateFormat timeFormat = DateFormat("HH:mm:ss");

  /// 处理时间
  static String parseTime(DateTime? dt) {
    if (dt == null) {
      return "";
    }

    var dtNow = DateTime.now();
    if (dt.year == dtNow.year && dt.month == dtNow.month && dt.day == dtNow.day) {
      return "${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}";
    }

    if (dt.year == dtNow.year) {
      return dateFormat.format(dt);
    }

    return dateFormatWithYear.format(dt);
  }

  /// 提示弹窗
  /// - `content` 内容
  /// - `title` 弹窗标题
  /// - `confirm` 确认按钮内容，留空为确定
  /// - `cancel` 取消按钮内容，留空为取消
  static Future<bool> showAlertDialog(
    String content, {
    String title = '',
    String confirm = '',
    String cancel = '',
    bool selectable = false,
    bool destructive = false,
    List<Widget>? actions,
  }) async {
    return await showCouiDialog<bool>(CouiDialog(
          title: title.isEmpty ? null : Text(title),
          actions: actions,
          destructive: destructive,
          confirm: confirm,
          cancel: cancel,
          onCancel: () => Get.back(result: false),
          onConfirm: () => Get.back(result: true),
          child: selectable ? SelectableText(content) : Text(content),
        )) ??
        false;
  }

  static Future<bool> showMessageDialog(String content,
      {String title = '', String confirm = '', bool selectable = false}) async {
    return await showCouiDialog<bool>(CouiDialog(
          title: title.isEmpty ? null : Text(title),
          confirm: confirm,
          onConfirm: () => Get.back(result: true),
          child: selectable ? SelectableText(content) : Text(content),
        )) ??
        false;
  }

  static void showRightDialog({
    required String title,
    double Function(BuildContext)? widthBuilder,
    Function()? onDismiss,
    required Widget child,
    double width = 320,
    bool useSystem = false,
  }) {
    SmartDialog.show(
      alignment: Alignment.topRight,
      animationBuilder: (controller, child, animationParam) {
        //从右到左
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(controller.drive(CurveTween(curve: Curves.easeOutCubic))),
          child: child,
        );
      },
      useSystem: useSystem,
      maskColor: Colors.transparent,
      animationTime: const Duration(milliseconds: 200),
      builder: (context) => CouiSidePanel(
        title: title,
        width: widthBuilder?.call(context) ?? width,
        onClose: () => SmartDialog.dismiss(status: SmartStatus.allCustom).then((_) => onDismiss?.call()),
        child: child,
      ),
    );
  }

  static void showScRightDialog({
    String? title,
    Function()? onDismiss,
    required Widget child,
    int? duration,
    double width = 300,
    bool useSystem = false,
  }) {
    SmartDialog.show(
      alignment: Alignment.topRight,
      animationBuilder: (controller, child, animationParam) {
        //从右到左
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(controller.drive(CurveTween(curve: Curves.easeOutCubic))),
          child: child,
        );
      },
      tag: 'sc',
      keepSingle: true,
      maskColor: Colors.transparent,
      animationTime: const Duration(milliseconds: 200),
      displayTime: duration != null ? Duration(seconds: duration) : null,
      builder: (context) => CouiSidePanel(
        title: title,
        width: width,
        transparent: duration != null,
        onClose: () => SmartDialog.dismiss(status: SmartStatus.allCustom).then((_) => onDismiss?.call()),
        child: child,
      ),
    );
  }

  static void hideRightDialog() {
    SmartDialog.dismiss(status: SmartStatus.allCustom);
  }

  static Future<T?> showBottomSheet<T>({
    required String title,
    required Widget child,
    double maxWidth = 600,
    bool wrapContent = false,
  }) {
    return showCouiBottomSheet<T>(Get.context!,
        title: title, maxWidth: maxWidth, wrapContent: wrapContent, child: child);
  }

  /// 文本编辑的弹窗
  /// - `content` 编辑框默认的内容
  /// - `title` 弹窗标题
  /// - `confirm` 确认按钮内容
  /// - `cancel` 取消按钮内容
  static Future<String?> showEditTextDialog(
    String content, {
    String title = '',
    String? hintText,
    String confirm = '',
    String cancel = '',
    TextValidate? validate,
    List<Widget>? actions,
    TextEditingController? textController,
  }) async {
    final result = await showCouiDialog<Map<String, String>>(CouiEditDialog(
      title: title,
      confirm: confirm,
      cancel: cancel,
      actions: actions,
      textController: textController,
      items: [TextEditItem(key: 'value', value: content, hintText: hintText ?? title, validate: validate)],
    ));
    return result?['value'];
  }

  static Future<Map<String, String>?> showEditTextsDialog(
    List<TextEditItem> items, {
    String title = '',
    String confirm = '',
    String cancel = '',
  }) {
    return showCouiDialog<Map<String, String>>(
      CouiEditDialog(items: items, title: title, confirm: confirm, cancel: cancel),
    );
  }

  static Future<T?> showOptionDialog<T>(List<T> contents, T value, {String title = ''}) {
    return showMapOptionDialog({for (final item in contents) item: item.toString()}, value, title: title);
  }

  static Future<T?> showMapOptionDialog<T>(Map<T, String> contents, T value, {String title = ''}) {
    return showCouiDialog<T>(CouiDialog(
      title: title.isEmpty ? null : Text(title),
      onCancel: () => Get.back(),
      child: RadioGroup<T>(
        groupValue: value,
        onChanged: (e) => Get.back(result: e),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final e in contents.entries)
            RadioListTile<T>(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.trailing,
              title: Text(e.value.tr),
              selected: e.key == value,
              value: e.key,
            ),
        ]),
      ),
    ));
  }

  static Future<T?> showInformationHelpDialog<T>({
    required List<Widget> content,
    Widget? title,
    List<Widget>? actions,
  }) {
    return showCouiDialog<T>(CouiDialog(
      title: title ?? const Text('帮助'),
      actions: actions,
      onConfirm: actions == null ? () => Get.back() : null,
      child: ListBody(children: content),
    ));
  }

  static Future<void> showStatement() async {
    final text = await rootBundle.loadString('assets/statement.txt');
    await showMessageDialog(text, title: '免责声明', selectable: true, confirm: '知道了');
  }

  static Future<bool> requestStatementConsent() async {
    final text = await rootBundle.loadString('assets/statement.txt');
    return await showCouiDialog<bool>(
            CouiDialog(
              title: const Text('免责声明'),
              confirm: '已阅读并同意',
              cancel: '退出',
              onCancel: () => Get.back(result: false),
              onConfirm: () => Get.back(result: true),
              child: SelectableText(text),
            ),
            dismissible: false) ??
        false;
  }

  static void checkUpdate({bool showMsg = false}) async {
    try {
      int currentVer = Utils.parseVersion(packageInfo.version);
      CommonRequest request = CommonRequest();
      var versionInfo = await request.checkUpdate();
      if (versionInfo.versionNum > currentVer) {
        if (await showAlertDialog(versionInfo.versionDesc, title: '发现新版本 ${versionInfo.version}', confirm: '更新')) {
          await launchUrlString(versionInfo.downloadUrl, mode: LaunchMode.externalApplication);
        }
      } else {
        if (showMsg) {
          SmartDialog.showToast("当前已经是最新版本了");
        }
      }
    } catch (e) {
      Log.logPrint(e);
      if (showMsg) {
        SmartDialog.showToast("检查更新失败");
      }
    }
  }

  static int parseVersion(String version) {
    var sp = version.split('.');
    var num = "";
    for (var item in sp) {
      num = num + item.padLeft(2, '0');
    }
    return int.parse(num);
  }

  static String onlineToString(int num) {
    if (num >= 10000) {
      return "${(num / 10000.0).toStringAsFixed(1)}万";
    }
    return num.toString();
  }

  /// 检查相册权限
  static Future<bool> checkPhotoPermission() async {
    try {
      if (!Platform.isIOS) {
        return true;
      }
      var status = await Permission.photos.status;
      if (status == PermissionStatus.granted) {
        return true;
      }
      status = await Permission.photos.request();
      if (status.isGranted) {
        return true;
      } else {
        SmartDialog.showToast(
          "请授予相册访问权限",
        );
        return false;
      }
    } catch (e) {
      return false;
    }
  }

  static final DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();

  /// 检查文件权限
  static Future<bool> checkStorgePermission() async {
    try {
      if (!Platform.isAndroid) {
        return true;
      }
      Permission permission = Permission.storage;
      var androidIndo = await deviceInfo.androidInfo;
      if (androidIndo.version.sdkInt >= 33) {
        permission = Permission.manageExternalStorage;
      }

      var status = await permission.status;
      if (status == PermissionStatus.granted) {
        return true;
      }
      status = await permission.request();
      if (status.isGranted) {
        return true;
      } else {
        SmartDialog.showToast(
          "请授予文件访问权限",
        );
        return false;
      }
    } catch (e) {
      return false;
    }
  }

  ///16进制颜色转换
  static Color convertHexColor(String hexColor) {
    hexColor = hexColor.replaceAll("#", "");
    if (hexColor.length == 4) {
      hexColor = "00$hexColor";
    }

    if (hexColor.length == 6) {
      var R = int.parse(hexColor.substring(0, 2), radix: 16);
      var G = int.parse(hexColor.substring(2, 4), radix: 16);
      var B = int.parse(hexColor.substring(4, 6), radix: 16);
      return Color.fromARGB(255, R, G, B);
    }
    if (hexColor.length == 8) {
      var A = int.parse(hexColor.substring(0, 2), radix: 16);
      var R = int.parse(hexColor.substring(2, 4), radix: 16);
      var G = int.parse(hexColor.substring(4, 6), radix: 16);
      var B = int.parse(hexColor.substring(6, 8), radix: 16);

      return Color.fromARGB(A, R, G, B);
    }

    return Colors.white;
  }

  /// 复制内容到剪贴板
  static void copyToClipboard(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      SmartDialog.showToast("已复制到剪贴板");
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("复制到剪贴板失败: $e");
    }
  }

  /// 获取剪贴板内容
  static Future<String?> getClipboard() async {
    try {
      var content = await Clipboard.getData(Clipboard.kTextPlain);
      if (content == null) {
        SmartDialog.showToast("无法读取剪贴板内容");
        return null;
      }
      return content.text;
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("读取剪切板内容失败：$e");
    }
    return null;
  }

  static bool isRegexFormat(String keyword) {
    return keyword.startsWith('/') && keyword.endsWith('/') && keyword.length > 2;
  }

  static String removeRegexFormat(String keyword) {
    return keyword.substring(1, keyword.length - 1);
  }

  static String parseFileSize(int size) {
    if (size < 1024) {
      return "$size B";
    }
    if (size < 1024 * 1024) {
      return "${(size / 1024).toStringAsFixed(2)} KB";
    }
    if (size < 1024 * 1024 * 1024) {
      return "${(size / 1024 / 1024).toStringAsFixed(2)} MB";
    }
    return "${(size / 1024 / 1024 / 1024).toStringAsFixed(2)} GB";
  }

  /// 随屏幕缩放比例调整
  static double scaleValue({
    required double value,
    required double playerH,
    required double designH,
    double upSens = 0.8,
    double downSens = 0.5,
    required double minSize,
    required double maxSize,
  }) {
    if (designH <= 0 || minSize >= maxSize) {
      return value;
    }
    // 限制
    double safeUpSens = upSens.clamp(0.0, 1.5);
    double safeDownSens = downSens.clamp(0.0, 1.0);
    var ratio = playerH / designH;
    // 双向控制放缩比率
    var adjustedRatio = ratio > 1 ? math.pow(ratio, safeUpSens).toDouble() : 1 - (1 - ratio) * safeDownSens;

    var result = value * adjustedRatio;
    var clamped = result.clamp(minSize, maxSize);
    return clamped.roundToDouble();
  }
}
