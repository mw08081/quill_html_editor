import 'package:flutter/material.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

/// The requested change to the saved editor range.
class LinkDialogResult {
  /// Use a null URL to remove only the link formatting.
  const LinkDialogResult(this.text, this.url);

  /// Display text, including any original leading and trailing spaces.
  final String text;

  /// A validated HTTP(S) URL, or null when unlinking.
  final String? url;
}

/// Shows the link editor. Dismissing it without a change returns null.
Future<LinkDialogResult?> showLinkDialog(
  BuildContext context, {
  required String text,
  required String? url,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<LinkDialogResult>(
    context: context,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    builder: (_) => _LinkDialog(text: text, url: url),
  );
  final result = await navigator.push(route);
  // Let Flutter remove its Web text input before Quill restores iframe focus.
  await route.completed;
  return result;
}

/// Adds HTTPS to bare addresses, retaining the original Unicode text.
String? normalizeLinkUrl(String input) {
  final value = input.trim();
  if (value.isEmpty || RegExp(r'[\s\x00-\x1f\x7f\\<>"]').hasMatch(value)) {
    return null;
  }
  final url = value.startsWith(RegExp(r'https?://', caseSensitive: false))
      ? value
      : 'https://${value.replaceFirst(RegExp(r'^//'), '')}';
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty || uri.port < 1 || uri.port > 65535) {
    return null;
  }

  // Uri accepts credentials, empty ports and invalid DNS labels. Inspect the
  // original authority because Uri percent-encodes international host names.
  final authority = url.substring(url.indexOf('://') + 3).split(RegExp(r'[/?#]')).first;
  if (authority.contains('@') || authority.endsWith(':')) return null;
  if (uri.host.contains(':')) {
    // Uri already checked the IPv6 literal.
    return url;
  }
  final host = authority.split(':').first;
  if (host.toLowerCase() == 'localhost') return url;
  final labels = host.split('.');
  final label = RegExp(
    r'^[\p{L}\p{N}](?:[\p{L}\p{N}\p{M}-]{0,61}[\p{L}\p{N}\p{M}])?$',
    unicode: true,
  );
  if (labels.length < 2 || !labels.every(label.hasMatch)) return null;
  if (int.tryParse(labels.last) != null &&
      (labels.length != 4 || labels.any((part) => (int.tryParse(part) ?? 256) > 255))) {
    return null;
  }
  return url;
}

class _LinkDialog extends StatefulWidget {
  const _LinkDialog({required this.text, required this.url});

  final String text;
  final String? url;

  @override
  State<_LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<_LinkDialog> {
  static const _blue = Color(0xFF4361EE);
  static final _primary = FilledButton.styleFrom(
    backgroundColor: _blue,
    foregroundColor: Colors.white,
    textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.4),
    minimumSize: const Size(72, 44),
    visualDensity: VisualDensity.standard,
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  );
  static final _secondary = _primary.copyWith(
    backgroundColor: const WidgetStatePropertyAll(Color(0xFFF1F5F9)),
    foregroundColor: const WidgetStatePropertyAll(Color(0xFF475569)),
  );

  late final _text = TextEditingController(text: widget.text);
  late final _url = TextEditingController(text: widget.url);
  final _urlFocus = FocusNode();
  bool get _editing => widget.url != null;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    _url.dispose();
    _urlFocus.dispose();
    super.dispose();
  }

  void _close([LinkDialogResult? result]) {
    // Ignore a second tap or Enter while the route is animating out.
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(result);
    }
  }

  void _submit() {
    final url = normalizeLinkUrl(_url.text);
    if (url == null) {
      setState(() {
        _error = _url.text.trim().isEmpty ? 'URL을 입력하세요.' : '올바른 HTTP 또는 HTTPS 주소를 입력하세요.';
      });
      _urlFocus.requestFocus();
      return;
    }
    _close(LinkDialogResult(_text.text.trim().isEmpty ? url : _text.text, url));
  }

  Widget _field(String label, String hint, TextEditingController controller) {
    final isUrl = controller == _url;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(9),
      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          focusNode: isUrl ? _urlFocus : null,
          autofocus: isUrl == (widget.text.isNotEmpty || _editing),
          keyboardType: isUrl ? TextInputType.url : TextInputType.text,
          textInputAction: TextInputAction.done,
          // onSubmitted runs after the default handler clears IME composition.
          onEditingComplete: () {
            if (controller.value.composing.isCollapsed) _submit();
          },
          onChanged: isUrl && _error != null ? (_) => setState(() => _error = null) : null,
          style: const TextStyle(fontSize: 14),
          cursorColor: _blue,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 14, color: Color(0xFF94A3B8)),
            errorText: isUrl ? _error : null,
            errorMaxLines: 3,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            border: border,
            enabledBorder: border,
            focusedBorder: border.copyWith(borderSide: const BorderSide(color: _blue, width: 2)),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PointerInterceptor(
      child: AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        scrollable: true,
        title: Row(
          children: [
            const Icon(Icons.link, color: _blue),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                _editing ? '링크 수정' : '링크 삽입',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _field('표시할 텍스트', '표시할 텍스트를 입력하세요', _text),
              const SizedBox(height: 16),
              _field('URL', 'https://example.com', _url),
            ],
          ),
        ),
        actionsAlignment: MainAxisAlignment.end,
        actionsOverflowButtonSpacing: 8,
        actions: [
          if (_editing)
            TextButton(
              style: _secondary,
              onPressed: () => _close(LinkDialogResult(widget.text, null)),
              child: const Text('링크 해제'),
            ),
          TextButton(style: _secondary, onPressed: _close, child: const Text('취소')),
          FilledButton.icon(
            style: _primary,
            onPressed: _submit,
            icon: const Icon(Icons.link, size: 20),
            label: Text(_editing ? '수정 완료' : '링크 삽입'),
          ),
        ],
      ),
    );
  }
}
