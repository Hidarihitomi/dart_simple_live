import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/utils.dart';

String? roomKeywordError(String keyword) {
  if (!Utils.isRegexFormat(keyword)) return null;
  try {
    RegExp(Utils.removeRegexFormat(keyword));
    return null;
  } on FormatException {
    return '正则表达式格式不正确';
  }
}

class RoomBlockInput extends StatefulWidget {
  const RoomBlockInput({
    super.key,
    required this.blockWords,
    required this.onAddWord,
    required this.onAddAccount,
  });

  final bool blockWords;
  final ValueChanged<String> onAddWord;
  final ValueChanged<String> onAddAccount;

  @override
  State<RoomBlockInput> createState() => _RoomBlockInputState();
}

class _RoomBlockInputState extends State<RoomBlockInput> {
  final _input = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    final error = widget.blockWords ? roomKeywordError(text) : null;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final add = widget.blockWords ? widget.onAddWord : widget.onAddAccount;
    add(text);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _input,
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      onSubmitted: (_) => _submit(),
      decoration: InputDecoration(
        errorText: _error,
        errorMaxLines: 2,
        hintText: widget.blockWords ? '请输入关键词' : '请输入用户名',
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _input,
          builder: (context, value, child) => IconButton(
            tooltip: widget.blockWords ? '添加关键词' : '添加用户',
            onPressed: value.text.trim().isEmpty ? null : _submit,
            icon: const Icon(Icons.add_rounded),
          ),
        ),
      ),
    );
  }
}
