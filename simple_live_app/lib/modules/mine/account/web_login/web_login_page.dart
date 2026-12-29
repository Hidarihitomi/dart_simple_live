import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'web_login_controller.dart';

class AccountWebLoginPage extends GetView<AccountWebLoginController> {
  const AccountWebLoginPage({super.key, this.browser});

  @visibleForTesting
  final Widget? browser;

  @override
  Widget build(BuildContext context) {
    final login = controller;
    final theme = Theme.of(context);
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) login.leave();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: Obx(() => FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${login.siteName}${login.qrMode.value ? '扫码登录' : '网页登录'}'),
                  Text(login.host.value, style: theme.textTheme.bodySmall),
                ]),
              )),
          actions: [
            Obx(() => IconButton(
                  tooltip: '刷新',
                  onPressed: login.checking.value ? null : login.reload,
                  icon: const Icon(Icons.refresh_rounded),
                )),
            Obx(() {
              final expand = login.qrMode.value;
              final disabled = login.checking.value || (login.spec.isDouyin && login.fatal.value);
              return IconButton(
                tooltip: expand ? '展开网页' : '扫码登录',
                onPressed: disabled ? null : login.toggleQr,
                icon: Icon(expand ? Icons.open_in_full_rounded : Icons.qr_code_rounded),
              );
            }),
          ],
        ),
        body: SafeArea(
          child: LayoutBuilder(builder: (context, size) {
            final compact = size.maxHeight < 200;
            return Column(children: [
              Expanded(
                  child: Stack(fit: StackFit.expand, children: [
                browser ?? _browser(login),
                Obx(() {
                  if (login.fatal.value) {
                    return ColoredBox(
                      color: theme.scaffoldBackgroundColor,
                      child: Center(
                          child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(login.problem.value, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          if (login.unsupported.value && !login.spec.isDouyin)
                            FilledButton(onPressed: login.toggleQr, child: const Text('改用扫码登录'))
                          else
                            OutlinedButton(onPressed: login.reload, child: const Text('重新加载')),
                        ]),
                      )),
                    );
                  }
                  if (!login.loading.value && !login.checking.value) return const SizedBox.shrink();
                  return const Align(alignment: Alignment.topCenter, child: LinearProgressIndicator(minHeight: 2));
                }),
              ])),
              if (size.maxHeight >= 110)
                Obx(() => login.fatal.value ? const SizedBox.shrink() : _footer(context, login, compact)),
            ]);
          }),
        ),
      ),
    );
  }

  Widget _browser(AccountWebLoginController login) {
    if (defaultTargetPlatform == TargetPlatform.iOS) return _BiliWebView(login);
    return AndroidView(
      viewType: 'slive/login',
      creationParams: login.spec.viewOptions,
      creationParamsCodec: const StandardMessageCodec(),
      gestureRecognizers: {Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new)},
      onPlatformViewCreated: login.connect,
    );
  }

  Widget _footer(BuildContext context, AccountWebLoginController login, bool compact) {
    final theme = Theme.of(context);
    final checking = login.checking.value;
    final error = login.problem.value;
    final showZoom = defaultTargetPlatform == TargetPlatform.android &&
        MediaQuery.sizeOf(context).width >= 230 + MediaQuery.textScalerOf(context).scale(90);
    final hint = login.qrMode.value
        ? '请用抖音扫码。如需身份验证，点右上角展开网页。'
        : login.spec.isDouyin
            ? '可在官网选择验证码登录，完成后自动核验。'
            : '请在官网完成登录。核验通过后，登录信息会保存在本机。';
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: compact ? 56 : 112),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
        child: Row(children: [
          if (showZoom && (!compact || error.isEmpty)) ...[
            IconButton(tooltip: '缩小', onPressed: () => login.action('zoomOut'), icon: const Icon(Icons.remove_rounded)),
            IconButton(tooltip: '放大', onPressed: () => login.action('zoomIn'), icon: const Icon(Icons.add_rounded)),
          ],
          Expanded(
              child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(error.isEmpty ? hint : error,
                maxLines: compact ? 2 : 4,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: error.isEmpty ? theme.colorScheme.onSurfaceVariant : theme.colorScheme.error)),
          )),
          FilledButton(
            onPressed: checking || login.loading.value ? null : () => login.check(),
            child: Text(checking ? '核验中' : '完成登录'),
          ),
        ]),
      ),
    );
  }
}

// Keep the existing iOS Bilibili entry. Limit cleanup to the login fields for
// this site in the app's own WKWebView store.
class _BiliWebView extends StatefulWidget {
  const _BiliWebView(this.login);
  final AccountWebLoginController login;

  @override
  State<_BiliWebView> createState() => _BiliWebViewState();
}

class _BiliWebViewState extends State<_BiliWebView> {
  final manager = CookieManager.instance();
  late final login = widget.login;
  final site = WebUri('https://www.bilibili.com/');

  Future<void> _clear() async {
    for (final name in login.spec.fields) {
      await manager.deleteCookie(url: site, name: name, domain: '.bilibili.com');
    }
  }

  Future<void> _create(InAppWebViewController view) async {
    login.attach(read: () async {
      if (!login.spec.allows(await view.getUrl())) return {};
      return {
        for (final cookie in await manager.getCookies(url: site))
          if (login.spec.fields.contains(cookie.name) && cookie.value != null) cookie.name: cookie.value.toString(),
      };
    }, perform: (name) async {
      if (name == 'open' || name == 'reload') {
        await _clear();
        if (mounted) await view.loadUrl(urlRequest: URLRequest(url: WebUri(login.spec.url)));
      }
    });
    await login.action('open');
  }

  @override
  Widget build(BuildContext context) => InAppWebView(
        initialSettings: InAppWebViewSettings(
          javaScriptBridgeEnabled: false,
          useShouldOverrideUrlLoading: true,
          allowFileAccess: false,
          thirdPartyCookiesEnabled: false,
          allowsLinkPreview: false,
        ),
        onWebViewCreated: _create,
        shouldOverrideUrlLoading: (view, action) async {
          if (!action.isForMainFrame || login.spec.allows(action.request.url)) return NavigationActionPolicy.ALLOW;
          login.event('blocked');
          return NavigationActionPolicy.CANCEL;
        },
        onLoadStart: (view, uri) {
          if (!login.spec.allows(uri)) {
            unawaited(view.stopLoading());
            login.event('blocked');
            return;
          }
          login.event('loading', uri!.host);
        },
        onLoadStop: (view, uri) {
          if (login.spec.allows(uri)) login.event('loaded');
        },
        onReceivedError: (view, request, error) {
          if (request.isForMainFrame == true && error.type != WebResourceErrorType.CANCELLED) login.event('failed');
        },
      );

  @override
  void dispose() {
    unawaited(_clear().catchError((_) {}));
    super.dispose();
  }
}
