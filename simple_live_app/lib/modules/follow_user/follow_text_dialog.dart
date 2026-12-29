import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/widgets/coui/coui_dialog.dart';

class FollowTextDialog extends StatefulWidget {
  const FollowTextDialog.exportText(this.content, {super.key}) : onImport = null;
  const FollowTextDialog.importText({required Future<void> Function(String) this.onImport, super.key}) : content = '';

  final String content;
  final Future<void> Function(String)? onImport;

  @override
  State<FollowTextDialog> createState() => _FollowTextDialogState();
}

class _FollowTextDialogState extends State<FollowTextDialog> {
  late final _text = TextEditingController(text: widget.content);
  bool _busy = false;
  bool _pasting = false;
  String? _error;

  bool get _active => mounted && ModalRoute.of(context)?.isCurrent == true;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    if (!_active || _busy || _pasting) return;
    final previous = _text.text;
    setState(() => _pasting = true);
    try {
      final value = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (!_active || _text.text != previous) return;
      if (value == null || value.trim().isEmpty) {
        _error = '剪贴板没有可用文本';
        return;
      }
      _error = null;
      _text.value = TextEditingValue(text: value, selection: TextSelection.collapsed(offset: value.length));
    } catch (_) {
      if (_active) _error = '无法读取剪贴板，请手动输入';
    } finally {
      if (_active) setState(() => _pasting = false);
    }
  }

  Future<void> _submit() async {
    if (!_active || _busy || _pasting) return;
    final onImport = widget.onImport;
    final value = _text.text;
    if (value.trim().isEmpty) {
      setState(() => _error = '内容为空');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      if (onImport == null) {
        await Clipboard.setData(ClipboardData(text: widget.content));
      } else {
        await onImport(value);
      }
      if (mounted && _active) Navigator.of(context).pop(true);
    } catch (_) {
      if (!_active) return;
      setState(() {
        _busy = false;
        _error = onImport == null ? '复制失败，请重试' : '导入失败，请检查内容是否正确';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final importing = widget.onImport != null;
    final compact = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom < 400;
    return PopScope(
      canPop: !_busy,
      child: CouiDialog(
        title: Text(importing ? '从文本导入' : '导出为文本'),
        cancel: '关闭',
        confirm: importing ? '导入' : '复制',
        onCancel: _busy ? null : () => Navigator.of(context).pop(),
        onConfirm: _busy || _pasting ? null : _submit,
        actions: _busy ? [Text(importing ? '正在导入…' : '正在复制…')] : null,
        child: TextField(
          controller: _text,
          readOnly: !importing || _busy,
          enableSuggestions: false,
          autocorrect: false,
          minLines: compact ? 2 : 5,
          maxLines: compact ? 3 : 8,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          decoration: InputDecoration(
            hintText: importing ? '请输入内容' : null,
            errorText: _error,
            errorMaxLines: 3,
            suffixIcon: importing
                ? IconButton(
                    tooltip: '粘贴',
                    onPressed: _busy || _pasting ? null : _paste,
                    icon: const Icon(Icons.content_paste_rounded))
                : null,
          ),
        ),
      ),
    );
  }
}
