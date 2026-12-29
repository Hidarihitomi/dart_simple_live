import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_controller.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';

class RemoteSyncWebDAVConfigPage extends StatefulWidget {
  const RemoteSyncWebDAVConfigPage({super.key});

  @override
  State<RemoteSyncWebDAVConfigPage> createState() => _RemoteSyncWebDAVConfigPageState();
}

class _RemoteSyncWebDAVConfigPageState extends State<RemoteSyncWebDAVConfigPage> {
  late TextEditingController _urlController;
  late TextEditingController _userNameController;
  late TextEditingController _passwordController;

  @override
  void initState() {
    _urlController = TextEditingController();
    _userNameController = TextEditingController();
    _passwordController = TextEditingController();
    super.initState();
  }

  @override
  void dispose() {
    _urlController.dispose();
    _userNameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final usableWidth = MediaQuery.sizeOf(context).width - MediaQuery.paddingOf(context).horizontal;
    final compact = usableWidth < 252 + MediaQuery.textScalerOf(context).scale(16) * 5;
    final fieldPadding = compact ? const EdgeInsetsDirectional.fromSTEB(8, 16, 0, 12) : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(compact ? 'WebDAV' : 'WebDAV 账号配置'),
        actions: [
          IconButton(
            tooltip: '配置帮助',
            icon: const Icon(Icons.help_outline),
            onPressed: () {
              Utils.showInformationHelpDialog(
                content: [
                  const Text("此功能可以将您的数据备份到 WebDAV 服务器中或者进行数据恢复.\n"),
                  const Text("WebDAV 服务器地址请以 http:// 或 https:// 开头，如坚果云(点击复制)："),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: InkWell(
                      onTap: () {
                        Clipboard.setData(const ClipboardData(text: "https://dav.jianguoyun.com/dav/"));
                        SmartDialog.showToast("复制成功");
                      },
                      child: const Text("https://dav.jianguoyun.com/dav/"),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
      body: GetX<RemoteSyncWebDAVController>(
        builder: (controller) {
          return SettingsListView(
            children: [
              SettingsCard(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 16, vertical: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _urlController,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.next,
                        keyboardType: TextInputType.url,
                        decoration: InputDecoration(
                          contentPadding: fieldPadding,
                          labelText: compact ? '服务器地址' : 'WebDAV 服务器地址',
                          hintText: '以 http:// 或 https:// 开头',
                          prefixIcon: compact ? null : const Icon(Icons.public_rounded),
                          suffixIcon: _clearButton(_urlController, '服务器地址'),
                        ),
                      ),
                      AppStyle.vGap12,
                      TextField(
                        controller: _userNameController,
                        autocorrect: false,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          contentPadding: fieldPadding,
                          labelText: '账号',
                          prefixIcon: compact ? null : const Icon(Icons.person_outline_rounded),
                          suffixIcon: _clearButton(_userNameController, '账号'),
                        ),
                      ),
                      AppStyle.vGap12,
                      TextField(
                        controller: _passwordController,
                        obscureText: controller.passwordVisible.value,
                        enableSuggestions: false,
                        autocorrect: false,
                        decoration: InputDecoration(
                          contentPadding: fieldPadding,
                          labelText: '密码',
                          prefixIcon: compact ? null : const Icon(Icons.lock_outline_rounded),
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _clearButton(_passwordController, '密码'),
                              IconButton(
                                tooltip: controller.passwordVisible.value ? '显示密码' : '隐藏密码',
                                icon: controller.passwordVisible.value
                                    ? const Icon(Icons.visibility_off_outlined)
                                    : const Icon(Icons.visibility_outlined),
                                onPressed: controller.changePasswordVisible,
                              ),
                            ],
                          ),
                        ),
                      ),
                      AppStyle.vGap24,
                      FilledButton(
                        onPressed: () {
                          controller.doWebDAVLogin(
                            _urlController.text,
                            _userNameController.text,
                            _passwordController.text,
                          );
                        },
                        child: const Text('登录'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _clearButton(TextEditingController controller, String name) => IconButton(
        tooltip: '清空$name',
        icon: const Icon(Icons.cancel_rounded, size: 18),
        onPressed: controller.clear,
      );
}
