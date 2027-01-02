import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';

class RoomAspectRatioInput extends StatefulWidget {
  const RoomAspectRatioInput({super.key, required this.width, required this.height});

  final int width;
  final int height;

  @override
  State<RoomAspectRatioInput> createState() => _RoomAspectRatioInputState();
}

class _RoomAspectRatioInputState extends State<RoomAspectRatioInput> {
  final _form = GlobalKey<FormState>();
  late final _width = TextEditingController(text: widget.width.toString());
  late final _height = TextEditingController(text: widget.height.toString());
  bool _submitted = false;

  @override
  void dispose() {
    _width.dispose();
    _height.dispose();
    super.dispose();
  }

  void _apply() {
    if (!mounted || _submitted || ModalRoute.of(context)?.isCurrent != true) return;
    if (_form.currentState?.validate() != true) return;
    _submitted = true;
    Navigator.of(context).pop((int.parse(_width.text, radix: 10), int.parse(_height.text, radix: 10)));
  }

  Widget _field(String label, TextEditingController controller, {bool last = false}) {
    final theme = Theme.of(context);
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onFieldSubmitted: last ? (_) => _apply() : null,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (text) => (int.tryParse(text ?? '', radix: 10) ?? 0) > 0 ? null : '请输入正整数',
      errorBuilder: (context, error) => Text(error,
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
      textAlignVertical: TextAlignVertical.center,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsetsDirectional.fromSTEB(0, 14, 14, 14),
        prefixIcon: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 14, end: 10),
            child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
        ),
      ),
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
            LayoutBuilder(builder: (context, constraints) {
              final scaler = MediaQuery.textScalerOf(context);
              final stacked = constraints.maxWidth < 32 + 2 * (40 + scaler.scale(16) * 4);
              final width = stacked ? constraints.maxWidth : (constraints.maxWidth - 32) / 2;
              return Wrap(
                runSpacing: 12,
                children: [
                  SizedBox(width: width, child: _field('宽', _width)),
                  SizedBox(
                    width: stacked ? 0 : 32,
                    height: stacked ? 0 : 28 + scaler.scale(16) * 1.5,
                    child: stacked ? null : const Center(child: Text(':', style: TextStyle(fontSize: 18))),
                  ),
                  SizedBox(width: width, child: _field('高', _height, last: true)),
                ],
              );
            }),
            AppStyle.vGap12,
            FilledButton(onPressed: _apply, child: const Text('确定')),
          ],
        ),
      ),
    );
  }
}
