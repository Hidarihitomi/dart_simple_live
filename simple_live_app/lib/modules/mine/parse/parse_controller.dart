import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils/url_parse.dart';
import 'package:simple_live_app/routes/app_navigation.dart';

import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_core/simple_live_core.dart';

class ParseController extends GetxController {
  ParseController({UrlParse? parser}) : _parser = parser ?? UrlParse.instance;
  final UrlParse _parser;
  final input = TextEditingController();
  final error = ''.obs;
  final busy = false.obs;
  bool _pasting = false;

  @override
  void onClose() {
    input.dispose();
    super.onClose();
  }

  Future<void> paste() async {
    if (busy.value || _pasting) return;
    _pasting = true;
    final before = input.text;
    try {
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
      if (isClosed || busy.value || input.text != before) return;
      if (text.isEmpty) {
        error.value = '剪贴板里没有可粘贴的文字';
        return;
      }
      input.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
      error.value = '';
    } catch (_) {
      if (!isClosed && !busy.value && input.text == before) error.value = '无法访问剪贴板，请手动输入';
    } finally {
      _pasting = false;
    }
  }

  Future<void> submit({bool direct = false}) async {
    if (busy.value) return;
    final text = input.text.trim();
    if (text.isEmpty) {
      error.value = '请先输入直播间链接';
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    busy.value = true;
    error.value = '';
    try {
      final result = await _parser.parse(text);
      if (isClosed) return;
      if (result case [final String roomId, final Site site] when roomId.isNotEmpty) {
        if (direct) {
          await _getPlayUrl(site, roomId);
        } else {
          AppNavigator.toLiveRoomDetail(site: site, roomId: roomId);
        }
      } else {
        error.value = '未识别到直播间，请检查链接是否完整';
      }
    } catch (_) {
      if (!isClosed) error.value = direct ? '获取直链失败，请稍后重试' : '链接解析失败，请稍后重试';
    } finally {
      if (!isClosed) busy.value = false;
    }
  }

  Future<void> _getPlayUrl(Site site, String roomId) async {
    final detail = await site.liveSite.getRoomDetail(roomId: roomId);
    if (isClosed) return;
    final qualities = await site.liveSite.getPlayQualities(detail: detail);
    if (isClosed) return;
    if (qualities.isEmpty) {
      error.value = '暂无可用清晰度，请确认直播间已开播';
      return;
    }
    final quality = await Utils.showBottomSheet<LivePlayQuality>(
      title: '选择清晰度',
      wrapContent: true,
      child: Column(children: [
        for (final item in qualities)
          ListTile(
              title: Text(item.quality),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Get.back(result: item)),
      ]),
    );
    if (isClosed || quality == null) return;
    final play = await site.liveSite.getPlayUrls(detail: detail, quality: quality);
    if (isClosed) return;
    final urls = play.urls.where((url) => url.trim().isNotEmpty).toList();
    if (urls.isEmpty) {
      error.value = '该清晰度暂无可用线路，请选择其他清晰度';
      return;
    }
    final url = await Utils.showBottomSheet<String>(
      title: '选择线路并复制',
      wrapContent: true,
      child: Column(children: [
        for (final (i, link) in urls.indexed)
          ListTile(
            title: Text('线路 ${i + 1}'),
            subtitle: Text(link, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.copy_rounded, size: 20),
            onTap: () => Get.back(result: link),
          ),
      ]),
    );
    if (isClosed || url == null) return;
    try {
      await Clipboard.setData(ClipboardData(text: url));
      if (!isClosed) SmartDialog.showToast('已复制直链');
    } catch (_) {
      if (!isClosed) error.value = '复制直链失败，请检查剪贴板权限';
    }
  }
}
