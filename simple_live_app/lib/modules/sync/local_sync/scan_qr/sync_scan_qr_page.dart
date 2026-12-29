import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:qr_code_scanner_plus/qr_code_scanner_plus.dart';
import 'package:simple_live_app/modules/sync/local_sync/scan_qr/sync_scan_qr_controller.dart';

class SyncScanQRPage extends GetView<SyncScanQRControlelr> {
  const SyncScanQRPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('扫描二维码'),
        actions: [
          IconButton(
            tooltip: '开关闪光灯',
            onPressed: () {
              controller.qrController?.toggleFlash();
            },
            icon: const Icon(Icons.flash_on),
          ),
          IconButton(
            tooltip: '切换摄像头',
            onPressed: () {
              controller.qrController?.flipCamera();
            },
            icon: const Icon(Icons.flip_camera_android),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          QRView(
            key: controller.qrKey,
            onQRViewCreated: controller.onQRViewCreated,
          ),
          const Positioned.fill(child: IgnorePointer(child: ScanRectangle())),
        ],
      ),
    );
  }
}

class ScanRectangle extends StatefulWidget {
  const ScanRectangle({super.key});

  @override
  State<ScanRectangle> createState() => _ScanRectangleState();
}

class _ScanRectangleState extends State<ScanRectangle> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(duration: const Duration(seconds: 2), vsync: this);
  late final _position = AlignmentTween(begin: Alignment.topCenter, end: Alignment.bottomCenter)
      .chain(CurveTween(curve: Curves.easeInOut))
      .animate(_controller);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = .5;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return SafeArea(child: LayoutBuilder(builder: (context, constraints) {
      final side = (constraints.biggest.shortestSide * .74).clamp(0.0, 280.0);
      return Center(
        child: Container(
          width: side,
          height: side,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white70, width: 2),
            borderRadius: BorderRadius.circular(24),
          ),
          child: AlignTransition(
            alignment: _position,
            child: Container(
              height: 3,
              decoration: BoxDecoration(
                color: accent,
                boxShadow: [BoxShadow(color: accent.withValues(alpha: .65), blurRadius: 8)],
              ),
            ),
          ),
        ),
      );
    }));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
