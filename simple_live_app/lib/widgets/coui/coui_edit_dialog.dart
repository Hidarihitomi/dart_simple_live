import 'package:simple_live_app/widgets/coui/coui_dialog.dart';
import 'package:material_ui/material_ui.dart';

typedef TextValidate = bool Function(String text);

class TextEditItem {
  final String key;
  final String value;
  final String? label;
  final String? hintText;
  final TextValidate? validate;
  final bool obscureText;
  final TextInputType? keyboardType;

  const TextEditItem({
    required this.key,
    this.value = '',
    this.label,
    this.hintText,
    this.validate,
    this.obscureText = false,
    this.keyboardType,
  });
}

/// The dialog owns its fields until the route finishes its closing transition.
class CouiEditDialog extends StatefulWidget {
  const CouiEditDialog(
      {super.key,
      required this.items,
      required this.title,
      required this.cancel,
      required this.confirm,
      this.actions,
      this.textController})
      : assert(textController == null || items.length == 1);

  final List<TextEditItem> items;
  final String title;
  final String cancel;
  final String confirm;
  final List<Widget>? actions;
  final TextEditingController? textController;

  @override
  State<CouiEditDialog> createState() => _CouiEditDialogState();
}

class _CouiEditDialogState extends State<CouiEditDialog> {
  final _form = GlobalKey<FormState>();
  late final _fields = [
    for (final item in widget.items) widget.textController ?? TextEditingController(text: item.value)
  ];

  @override
  void dispose() {
    for (final field in _fields) {
      if (field != widget.textController) field.dispose();
    }
    super.dispose();
  }

  void _submit() {
    // The IME can still deliver Done during the route's closing transition.
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (!_form.currentState!.validate()) return;
    Navigator.of(context)
        .pop(<String, String>{for (int i = 0; i < _fields.length; i++) widget.items[i].key: _fields[i].text});
  }

  Widget _field(int index) {
    final item = widget.items[index];
    final last = index == widget.items.length - 1;
    return TextFormField(
      controller: _fields[index],
      autofocus: index == 0,
      keyboardType: item.keyboardType,
      obscureText: item.obscureText,
      enableSuggestions: !item.obscureText,
      autocorrect: !item.obscureText,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onFieldSubmitted: last ? (_) => _submit() : null,
      decoration:
          InputDecoration(labelText: item.label, hintText: item.hintText, contentPadding: const EdgeInsets.all(14)),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (value) => (item.validate?.call(value ?? '') ?? true) ? null : '内容格式不正确',
    );
  }

  @override
  Widget build(BuildContext context) {
    return CouiDialog(
      title: widget.title.isEmpty ? null : Text(widget.title),
      actions: widget.actions,
      cancel: widget.cancel,
      confirm: widget.confirm,
      onCancel: () => Navigator.of(context).pop(),
      onConfirm: _submit,
      child: Form(
        key: _form,
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              for (int i = 0; i < _fields.length; i++) _field(i),
            ]),
      ),
    );
  }
}
