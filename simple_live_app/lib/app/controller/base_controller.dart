import 'dart:async';
import 'package:easy_refresh/easy_refresh.dart';
import 'package:flutter/widgets.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

class BaseController extends GetxController {
  /// 加载中，更新页面
  var pageLoadding = false.obs;

  /// 加载中,不会更新页面
  var loadding = false;

  /// 空白页面
  var pageEmpty = false.obs;

  /// 页面错误
  var pageError = false.obs;

  /// 未登录
  var notLogin = false.obs;

  /// 错误信息
  var errorMsg = "".obs;

  /// 显示错误
  /// * [msg] 错误信息
  /// * [showPageError] 显示页面错误
  /// * 只在第一页加载错误时showPageError=true，后续页加载错误时使用Toast弹出通知
  void handleError(Object exception, {bool showPageError = false}) {
    Log.e(exception.toString(), StackTrace.current);
    var msg = exceptionToString(exception);

    if (showPageError) {
      pageError.value = true;
      errorMsg.value = msg;
    } else {
      SmartDialog.showToast(exceptionToString(msg));
    }
  }

  String exceptionToString(Object exception) {
    return exception.toString().replaceAll("Exception:", "");
  }

  void onLogin() {}
  void onLogout() {}
}

/// Apply the items and the end-of-list flag together after checking the request generation.
class PageData<T> {
  const PageData(this.items, {this.hasMore = false});

  final List<T> items;
  final bool hasMore;
}

enum NextPageState { idle, loading, failed, noNewItems }

class BasePageController<T> extends BaseController {
  final ScrollController scrollController = ScrollController();
  final EasyRefreshController easyRefreshController = EasyRefreshController();
  int currentPage = 1;
  int count = 0;
  int maxPage = 0;
  int pageSize = 24;
  var canLoadMore = false.obs;
  var list = <T>[].obs;

  final nextPageState = NextPageState.idle.obs;

  /// Only rotating feeds may contain an entire page of already displayed items.
  int get duplicatePageRetries => 0;

  int _generation = 0;

  /// A new query invalidates pending pages on every platform, including hidden tabs.
  void resetPages() {
    _generation++;
    nextPageState.value = NextPageState.idle;
    currentPage = 1;
    loadding = false;
    pageLoadding.value = false;
    canLoadMore.value = false;
    pageEmpty.value = false;
    pageError.value = false;
    errorMsg.value = '';
    notLogin.value = false;
    list.clear();
  }

  Future refreshData() async {
    resetPages();
    await loadData();
  }

  Future loadData() async {
    if (loadding || isClosed || pageEmpty.value || (currentPage > 1 && !canLoadMore.value)) return;
    final generation = _generation;
    final firstPage = currentPage;
    loadding = true;
    try {
      pageError.value = false;
      pageEmpty.value = false;
      notLogin.value = false;
      pageLoadding.value = firstPage == 1;
      if (firstPage > 1) nextPageState.value = NextPageState.loading;
      while (true) {
        final page = currentPage;
        final result = await getData(page, pageSize);
        if (_generation != generation || isClosed) return;
        final items = filterPage(result.items);
        if (page > 1 && items.isEmpty && result.items.isNotEmpty && result.hasMore && duplicatePageRetries > 0) {
          currentPage = page + 1;
          if (page - firstPage < duplicatePageRetries) continue;
          nextPageState.value = NextPageState.noNewItems;
          return;
        }
        canLoadMore.value = result.hasMore && items.isNotEmpty;
        pageEmpty.value = page == 1 && items.isEmpty;
        if (page == 1) {
          list.assignAll(items);
        } else {
          list.addAll(items);
        }
        if (items.isNotEmpty) currentPage = page + 1;
        nextPageState.value = NextPageState.idle;
        break;
      }
    } catch (e) {
      if (_generation == generation && !isClosed) {
        if (firstPage > 1) nextPageState.value = NextPageState.failed;
        handleError(e, showPageError: firstPage == 1);
      }
    } finally {
      if (_generation == generation && !isClosed) {
        loadding = false;
        pageLoadding.value = false;
      }
    }
  }

  @override
  void onClose() {
    scrollController.dispose();
    easyRefreshController.dispose();
    super.onClose();
  }

  /// Only called for a response that still belongs to the active query.
  List<T> filterPage(List<T> items) => items;

  Future<PageData<T>> getData(int page, int pageSize) async {
    return PageData(<T>[]);
  }

  void scrollToTopOrRefresh() {
    if (!scrollController.hasClients) return;
    if (scrollController.offset > 0) {
      scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.linear,
      );
    } else {
      easyRefreshController.callRefresh();
    }
  }
}
