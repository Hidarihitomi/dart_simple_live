import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';

/// 宽高一起校验，通过后才更新播放设置。
class RoomAspectRatioInput extends StatefulWidget {
  const RoomAspectRatioInput({super.key, required this.width, required this.height, required this.onApply});

  final int width;
  final int height;
  final void Function(int width, int height) onApply;

  @override
  State<RoomAspectRatioInput> createState() => _RoomAspectRatioInputState();
}

class _RoomAspectRatioInputState extends State<RoomAspectRatioInput> {
  final _form = GlobalKey<FormState>();
  late final _width = TextEditingController(text: widget.width.toString());
  late final _height = TextEditingController(text: widget.height.toString());

  @override
  void dispose() {
    _width.dispose();
    _height.dispose();
    super.dispose();
  }

  void _apply() {
    if (!_form.currentState!.validate()) return;
    widget.onApply(int.parse(_width.text, radix: 10), int.parse(_height.text, radix: 10));
  }

  Widget _field(String label, TextEditingController controller, {bool last = false}) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onFieldSubmitted: last ? (_) => _apply() : null,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (text) => (int.tryParse(text ?? '', radix: 10) ?? 0) > 0 ? null : '请输入正整数',
      decoration: InputDecoration(labelText: label, errorMaxLines: 2),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: AppStyle.edgeInsetsA16,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _field('宽', _width)),
                const SizedBox(width: 32, height: 56, child: Center(child: Text(':', style: TextStyle(fontSize: 18)))),
                Expanded(child: _field('高', _height, last: true)),
              ],
            ),
            AppStyle.vGap12,
            FilledButton(onPressed: _apply, child: const Text('确定')),
          ],
        ),
      ),
    );
  }
}
