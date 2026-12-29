import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get_core/src/get_main.dart';
import 'package:get/get_instance/src/extension_instance.dart';
import 'package:get/get_rx/src/rx_types/rx_types.dart';
import 'package:get/get_state_manager/src/simple/get_controllers.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_app/models/font_model.dart';
import 'package:simple_live_app/requests/http_client.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

class AppStyleSettingController extends GetxController {
  static AppStyleSettingController get instance => Get.find<AppStyleSettingController>();

  RxInt get themeMode => AppSettingsController.instance.themeMode;
  var isDynamic = false.obs;
  var styleColor = CouiTheme.defaultBlue.obs;
  Rx<String?> curFontName = Rx<String?>(null);
  Rx<FontModel?> curFontModel = Rx<FontModel?>(null);
  final RxList<FontModel> fontList = <FontModel>[].obs;
  final RxMap<FontModel, String> fontMap = <FontModel, String>{}.obs;
  Rx<DownloadState> fontState = DownloadState.notDownloaded.obs;

  Future<void> init() async {
    styleColor.value = LocalStorageService.instance.getValue(LocalStorageService.kStyleColor, CouiTheme.defaultBlue);

    isDynamic.value = LocalStorageService.instance.getValue(LocalStorageService.kIsDynamic, false);
    await fetchFonts();
    await userFontInit();
  }

  Future<void> fontDelete() async {
    final font = curFontModel.value;
    if (font == null || fontState.value != DownloadState.downloaded) return;
    final fontDir = Directory("${AppSettingsController.instance.dbPath}/fonts/${font.id}");
    fontState.value = DownloadState.downloading;
    try {
      if (await fontDir.exists()) await fontDir.delete(recursive: true);
      if (curFontName.value == font.id) _restoreDefaultFont();
      fontState.value = DownloadState.notDownloaded;
      SmartDialog.showToast("已删除${font.name}字体");
    } catch (e, s) {
      fontState.value = DownloadState.downloaded;
      Log.e('操作失败: $e', s);
      SmartDialog.showToast('删除字体失败');
    }
  }

  void _restoreDefaultFont() {
    if (Platform.isWindows) {
      curFontName.value = "Microsoft YaHei";
      LocalStorageService.instance.setValue(LocalStorageService.kCustomFont, curFontName.value);
    } else {
      curFontName.value = null;
      LocalStorageService.instance.removeValue(LocalStorageService.kCustomFont);
    }
  }

  void fontReset() {
    _restoreDefaultFont();
    SmartDialog.showToast("已重置为默认字体！");
  }

  Future<void> changeFontFamily() async {
    final font = curFontModel.value;
    if (font == null || fontState.value != DownloadState.downloaded) return;
    fontState.value = DownloadState.downloading;
    try {
      await loadFont(font);
      await LocalStorageService.instance.setValue(LocalStorageService.kCustomFont, font.id);
      curFontName.value = font.id;
      fontState.value = DownloadState.downloaded;
      SmartDialog.showToast("已设置全局字体为${font.name}");
    } catch (e, s) {
      fontState.value = DownloadState.notDownloaded;
      Log.e('应用字体失败: $e', s);
      SmartDialog.showToast('应用字体失败，请重新下载');
    }
  }

  Future<void> onFontSelected(FontModel font) async {
    if (fontState.value == DownloadState.downloading) return;
    curFontModel.value = font;
    fontState.value = DownloadState.downloading;
    fontState.value = await fontDownloadCheck(font.id) ? DownloadState.downloaded : DownloadState.notDownloaded;
  }

  File _fontFile(FontModel font, String path) {
    final dbPath = AppSettingsController.instance.dbPath;
    return File("$dbPath/fonts/${font.id}/${path.split('/').last}");
  }

  Future<bool> _fileReady(File file) async => await file.exists() && await file.length() > 0;

  Future<void> downloadFont() async {
    final font = curFontModel.value;
    if (font == null || fontState.value != DownloadState.notDownloaded) return;
    fontState.value = DownloadState.downloading;
    const baseUrl = "https://gcore.jsdelivr.net/gh/SlotSun/fonts@master/";
    try {
      for (final path in font.files) {
        final file = _fontFile(font, path);
        if (await _fileReady(file)) continue;
        for (int attempt = 1; attempt <= 3; attempt++) {
          try {
            await HttpClient.instance.download("$baseUrl$path", file.path);
            if (!await _fileReady(file)) throw const FileSystemException('字体文件为空');
            break;
          } catch (_) {
            if (attempt == 3) rethrow;
            await Future.delayed(const Duration(seconds: 1));
          }
        }
      }
      if (!await fontDownloadCheck(font.id)) throw const FileSystemException('字体下载不完整');
      fontState.value = DownloadState.downloaded;
    } catch (e, s) {
      fontState.value = DownloadState.notDownloaded;
      Log.e('下载字体失败: $e', s);
      SmartDialog.showToast('下载失败，请检查网络后重试');
    }
  }

  Future<void> userFontInit() async {
    if (fontMap.isEmpty) return;
    final fontName = LocalStorageService.instance.getNullValue<String?>(LocalStorageService.kCustomFont, null);
    final selected = fontMap.keys.where((font) => font.id == fontName).firstOrNull;
    await onFontSelected(selected ?? fontMap.keys.first);
    if (fontName == 'Microsoft YaHei') {
      curFontName.value = fontName;
    } else if (selected != null && fontState.value == DownloadState.downloaded) {
      try {
        await loadFont(selected);
        curFontName.value = selected.id;
      } catch (e, s) {
        Log.e('加载字体失败: $e', s);
        fontState.value = DownloadState.notDownloaded;
      }
    }
  }

  final _loadedFonts = <String>{};

  Future<void> loadFont(FontModel font) async {
    if (_loadedFonts.contains(font.id)) return;
    final loader = FontLoader(font.id);
    // Use the manifest for both TTF and OTF families and ignore unfinished downloads.
    for (final path in font.files) {
      loader.addFont(_fontFile(font, path).readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
    _loadedFonts.add(font.id);
  }

  Future<bool> fontDownloadCheck(String fontName) async {
    final font = fontMap.keys.where((item) => item.id == fontName).firstOrNull;
    if (font == null || font.files.isEmpty) return false;
    try {
      for (final path in font.files) {
        if (!await _fileReady(_fontFile(font, path))) return false;
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }

  Future<void> fetchFonts() async {
    try {
      final jsonStr = await rootBundle.loadString('assets/fonts/fonts-manifest.json');
      final List<dynamic> list = json.decode(jsonStr);
      // 集合推导构造fontMap
      fontMap.assignAll(
        {
          for (final e in list) FontModel.fromJson(e): (e['name'] as String? ?? ''),
        },
      );
    } catch (e, s) {
      Log.e("Failed to fetch fonts manifest: $e", s);
    }
  }

  void setIsDynamic(bool e) {
    isDynamic.value = e;
    LocalStorageService.instance.setValue(LocalStorageService.kIsDynamic, e);
  }

  Future<void> changeTheme() async {
    final mode =
        await Utils.showMapOptionDialog(const {0: '跟随系统', 1: '浅色模式', 2: '深色模式'}, themeMode.value, title: '设置主题');
    if (mode != null) setTheme(mode);
  }

  void setTheme(int i) {
    AppSettingsController.instance.setThemeMode(i);
  }

  void setStyleColor(int e) {
    styleColor.value = e;
    LocalStorageService.instance.setValue(LocalStorageService.kStyleColor, e);
  }
}
