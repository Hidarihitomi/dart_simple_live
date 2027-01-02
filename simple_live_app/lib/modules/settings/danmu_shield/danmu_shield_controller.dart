import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/utils.dart';

class DanmuShieldController extends BaseController {
  final TextEditingController textEditingController = TextEditingController();
  final AppSettingsController settingsController = Get.find<AppSettingsController>();
  final inputError = RxnString();

  void add() {
    final keyword = textEditingController.text.trim();
    if (keyword.isEmpty) {
      inputError.value = '请输入关键词';
      return;
    }
    // Hive stores the keyword as a key with a one-byte UTF-8 length prefix.
    if (keyword.length > 255 || utf8.encode(keyword).length > 255) {
      inputError.value = '最多 255 字节';
      return;
    }
    if (Utils.isRegexFormat(keyword)) {
      try {
        RegExp(Utils.removeRegexFormat(keyword));
      } on FormatException {
        inputError.value = '正则表达式格式不正确';
        return;
      }
    }
    inputError.value = null;
    settingsController.addShieldList(keyword);
    textEditingController.clear();
  }

  @override
  void onClose() {
    textEditingController.dispose();
    super.onClose();
  }

  void remove(String item) {
    settingsController.removeShieldList(item);
  }
}
