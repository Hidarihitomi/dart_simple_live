import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/services/history_service.dart';

class HistoryController extends BasePageController<History> {
  @override
  Future<PageData<History>> getData(int page, int pageSize) async {
    return PageData(HistoryService.instance.getHistories());
  }

  Future<void> clean() async {
    if (list.isEmpty) return;
    final confirmed = await Utils.showAlertDialog('确定要清空所有观看记录吗？', title: '清空观看记录', confirm: '清空', destructive: true);
    if (!confirmed || isClosed) return;
    try {
      await HistoryService.instance.historyClear();
      if (!isClosed) await refreshData();
    } catch (error) {
      if (!isClosed) handleError(error);
    }
  }

  /// Only play the dismissal animation after the write has succeeded.
  Future<bool> confirmDelete(History item) async {
    final confirmed = await Utils.showAlertDialog('确定删除「${item.userName.isEmpty ? item.roomId : item.userName}」的观看记录吗？',
        title: '删除记录', confirm: '删除', destructive: true);
    if (!confirmed || isClosed) return false;
    try {
      await HistoryService.instance.delHistory(item.id);
      return !isClosed;
    } catch (error) {
      if (!isClosed) handleError(error);
      return false;
    }
  }

  void removeItem(History item) {
    list.removeWhere((entry) => entry.id == item.id);
    if (list.isEmpty) {
      pageEmpty.value = true;
      canLoadMore.value = false;
    }
  }
}
