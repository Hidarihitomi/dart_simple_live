import 'dart:async';
import 'dart:io';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:hive_ce_flutter/adapters.dart';
import 'package:logger/logger.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_app/widgets/coui/coui_toast.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/utils/listen_fourth_button.dart';
import 'package:simple_live_app/firebase_options.dart';
import 'package:simple_live_app/hive_registrar.g.dart';
import 'package:simple_live_app/modules/live_room/player/fullscreen_rotation.dart';
import 'package:simple_live_app/modules/other/debug_log_page.dart';
import 'package:simple_live_app/modules/settings/appstyle_settings/appstyle_setting_contorller.dart';
import 'package:simple_live_app/routes/app_analytics_observer.dart';
import 'package:simple_live_app/routes/app_pages.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/firebase_service.dart' as app;
import 'package:simple_live_app/services/follow_block_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/migration_service.dart';
import 'package:simple_live_app/services/platform_service.dart';
import 'package:simple_live_app/services/safe_service.dart';
import 'package:simple_live_app/services/secure_store_service.dart';
import 'package:simple_live_app/services/sync_service.dart';
import 'package:simple_live_app/services/window_service.dart';
import 'package:simple_live_app/rust/frb_generated.dart';
import 'package:simple_live_app/widgets/status/app_loadding_widget.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:window_manager/window_manager.dart';

void main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) unawaited(FullscreenRotation.restoreUserOrientation());
  final action = arguments.isEmpty ? null : arguments.first.toLowerCase();
  var path = (await getApplicationSupportDirectory()).path;
  if (!Platform.isAndroid && !Platform.isIOS) {
    var pathPortable = p.join(p.dirname(Platform.resolvedExecutable), 'data_hive_ce');
    bool dirPortableExist = await Directory(pathPortable).exists();
    if (action == "-p" || action == "--portable" || dirPortableExist) {
      path = pathPortable;
    } else if (action == "-h" || action == "--help") {
      printHelp();
      return;
    } else if (action != null) {
      stderr.writeln("未知指令: $action");
      printHelp();
      return;
    }
  }
  // init-queue:
  // window(first)->migration->media_kit->Hive->services->start
  // window(second)->open
  await RustLib.init();
  // await MigrationService.migrateData();
  MediaKit.ensureInitialized();
  await Hive.initFlutter(
    (!Platform.isAndroid && !Platform.isIOS) ? path : null,
  );
  //初始化服务
  await initServices();
  await initWindow();

  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  //设置状态栏为透明
  SystemUiOverlayStyle systemUiOverlayStyle = const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
  );
  SystemChrome.setSystemUIOverlayStyle(systemUiOverlayStyle);
  runApp(const MyApp());
}

void printHelp() {
  stdout.writeln("-p ：便携版启动");
  stdout.writeln("--portable：便携版启动");
  stdout.writeln("-h：帮助");
}

Future initWindow() async {
  if (!(Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
    return;
  }
  await windowManager.ensureInitialized();
  WindowService.instance.init();
}

Future initServices() async {
  Hive.registerAdapters();

  //包信息
  Utils.packageInfo = await PackageInfo.fromPlatform();
  //本地存储
  Log.d("Init LocalStorage Service");
  Get.put(SecureStoreService());
  await Get.put(LocalStorageService()).init();
  await Get.put(DBService()).init();
  //初始化设置控制器
  await Get.put(AppSettingsController()).onInit();

  await Get.put(SafeService()).onInit();

  await Get.put(AppStyleSettingController()).init();

  Get.put(FollowService());

  // platformService need migrate
  await MigrationService.migrateDataByVersion();

  await Get.put(PlatformService()).ready;

  Get.put(SyncService());

  Get.put(HistoryService());

  Get.put(FollowBlockService());

  // 移动平台不使用 windowManager
  if (!Platform.isAndroid && !Platform.isIOS) {
    Get.put(WindowService());
  }

  // only android use firebase
  if (Platform.isAndroid) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    Get.put(app.FirebaseService());
  }

  initCoreLog();
}

void initCoreLog() {
  //日志信息
  CoreLog.enableLog = !kReleaseMode || AppSettingsController.instance.logEnable.value;
  CoreLog.requestLogType = RequestLogType.short;
  CoreLog.onPrintLog = (level, msg) {
    switch (level) {
      case Level.debug:
        Log.d(msg);
        break;
      case Level.error:
        Log.e(msg, StackTrace.current);
        break;
      case Level.info:
        Log.i(msg);
        break;
      case Level.warning:
        Log.w(msg);
        break;
      default:
        Log.logPrint(msg);
    }
  };
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final style = AppStyleSettingController.instance;
    return DynamicColorBuilder(builder: (lightDynamic, darkDynamic) {
      return Obx(() {
        final useDynamic = style.isDynamic.value && lightDynamic != null && darkDynamic != null;
        final seed = Color(style.styleColor.value);
        final font = style.curFontName.value;
        return GetMaterialApp(
          title: "Slive",
          theme: CouiTheme.build(
            brightness: Brightness.light,
            seed: seed,
            fontFamily: font,
            dynamicColors: useDynamic ? lightDynamic : null,
          ),
          darkTheme: CouiTheme.build(
            brightness: Brightness.dark,
            seed: seed,
            fontFamily: font,
            dynamicColors: useDynamic ? darkDynamic : null,
          ),
          themeMode: ThemeMode.values[style.themeMode.value],
          initialRoute: RoutePath.kIndex,
          getPages: AppPages.routes,
          //国际化
          locale: const Locale("zh", "CN"),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale("zh", "CN")],
          logWriterCallback: (text, {bool? isError}) {
            Log.addDebugLog(text, (isError ?? false) ? Colors.red : Colors.grey);
            Log.writeLog(text, (isError ?? false) ? Level.error : Level.info);
          },
          //debugShowCheckedModeBanner: false,
          navigatorObservers: [FlutterSmartDialog.observer, if (Platform.isAndroid) AppAnalyticsObserver.observer],
          builder: FlutterSmartDialog.init(
            loadingBuilder: (msg) => AppLoaddingWidget(message: msg),
            toastBuilder: CouiToast.new,
            builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
              value: Theme.of(context).appBarTheme.systemOverlayStyle ?? SystemUiOverlayStyle.dark,
              // Preserve the system text scaler for accessibility.
              child: Stack(
                children: [
                  //侧键返回
                  RawGestureDetector(
                    excludeFromSemantics: true,
                    gestures: <Type, GestureRecognizerFactory>{
                      FourthButtonTapGestureRecognizer:
                          GestureRecognizerFactoryWithHandlers<FourthButtonTapGestureRecognizer>(
                        () => FourthButtonTapGestureRecognizer(),
                        (FourthButtonTapGestureRecognizer instance) {
                          instance.onTapDown = (TapDownDetails details) async {
                            //如果处于全屏状态，退出全屏
                            if (!Platform.isAndroid && !Platform.isIOS) {
                              if (await windowManager.isFullScreen()) {
                                await windowManager.setFullScreen(false);
                                return;
                              }
                            }
                            Get.back();
                          };
                        },
                      ),
                    },
                    child: _KeyboardEscapeHandler(child: child!),
                  ),

                  //查看DEBUG日志按钮
                  //只在Debug、Profile模式显示
                  Visibility(
                    visible: !kReleaseMode,
                    child: Positioned(
                      right: 12,
                      bottom: 100 + context.mediaQueryViewPadding.bottom,
                      child: Opacity(
                        opacity: 0.4,
                        child: ElevatedButton(
                          child: const Text("DEBUG LOG"),
                          onPressed: () {
                            Get.bottomSheet(
                              const DebugLogPage(),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      });
    });
  }
}

class _KeyboardEscapeHandler extends StatefulWidget {
  const _KeyboardEscapeHandler({required this.child});

  final Widget child;

  @override
  State<_KeyboardEscapeHandler> createState() => _KeyboardEscapeHandlerState();
}

class _KeyboardEscapeHandlerState extends State<_KeyboardEscapeHandler> {
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardListener(
      focusNode: _focusNode,
      onKeyEvent: (event) async {
        if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.escape) return;
        if (!Platform.isAndroid && !Platform.isIOS && await windowManager.isFullScreen()) {
          await windowManager.setFullScreen(false);
          EventBus.instance.emit(EventBus.kEscapePressed, 0);
        }
      },
      child: widget.child,
    );
  }
}
