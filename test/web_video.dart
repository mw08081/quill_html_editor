// Flutter Web smoke test. Run as the target of a Flutter web host with a
// same-origin post_video.html. Add ?manual=1 to stop after inserting the video.
// ignore_for_file: avoid_web_libraries_in_flutter

import 'dart:async';
import 'dart:html' as html;
import 'dart:js_util' as js;

import 'package:flutter/material.dart';
import 'package:quill_html_editor/quill_html_editor.dart';

final _url = Uri.base.resolve('post_video.html#0123456789abcdef0123456789abcdef').toString();

// Only inspect the editor document, never the embedded player's contents.
html.Document get _editor =>
    js.getProperty<html.Document>(html.document.querySelector('iframe[srcdoc]')!, 'contentDocument');

html.Element? get _video => _editor.querySelector('.ql-editor iframe.ql-video');

void _check(bool condition, String reason) {
  if (!condition) throw StateError(reason);
}

Future<void> _settle() async {
  await html.window.animationFrame;
  await html.window.animationFrame;
}

Future<QuillEditorController> _mount(
  String text, {
  bool editor = true,
  ValueChanged<String>? onChange,
  ValueChanged<String>? onImage,
  ScrollController? scroll,
}) async {
  final controller = QuillEditorController();
  final ready = Completer<void>();
  runApp(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        controller: scroll,
        child: QuillHtmlEditor(
          onTextChanged: onChange,
          onClickImageInViewer: onImage,
          controller: controller,
          isEditor: editor,
          minHeight: 100,
          text: text,
          onEditorCreated: () {
            if (!ready.isCompleted) ready.complete();
          },
        ),
      ),
    ),
  ));
  await ready.future.timeout(const Duration(seconds: 20));
  await _settle();
  return controller;
}

Future<String> _verify(QuillEditorController controller, int percent) async {
  await _settle();
  final saved = await controller.getText();
  final delta = await controller.getDelta();
  final op = (delta['ops'] as List).singleWhere((op) => op['insert'] is Map && op['insert']['video'] == _url);
  _check(op['attributes']?['width'] == '$percent%', 'Incorrect Delta: $delta');
  _check(saved.contains('width="$percent%"') && saved.contains('src="$_url"'), 'Incorrect HTML: $saved');
  _check(!saved.contains('video-edit-button') && !saved.contains('floating-panel'), 'UI in HTML: $saved');
  final video = _video!;
  _check(video.attributes['frameborder'] == '0' && video.attributes['allowfullscreen'] == 'true', saved);
  _check(!video.attributes.containsKey('height') && !video.attributes.containsKey('style'), saved);
  final rect = video.getBoundingClientRect();
  final width = _editor.querySelector('.ql-editor')!.clientWidth * percent / 100;
  _check(width > 0 && (rect.width - width).abs() <= 1, 'Expected $width px, got $rect');
  _check((rect.height - rect.width * 9 / 16).abs() <= 1, 'Expected 16:9, got $rect');
  debugPrint('$percent% ${rect.width} x ${rect.height} $saved');
  return saved;
}

void _choose(String label) {
  final panel = _editor.querySelector('.floating-panel')!;
  if (panel.offsetWidth == 0) _editor.querySelectorAll('.video-edit-button').single.click();
  final buttons = panel.querySelectorAll('button').where((button) => button.offsetWidth > 0);
  final labels = buttons.map((button) => button.text!.trim()).join(' ');
  _check(labels == '100% 75% 50% 25% 삭제', 'Unexpected menu: $labels');
  buttons.singleWhere((button) => button.text!.trim() == label).click();
}

Future<void> _run() async {
  final scroll = ScrollController();
  var changed = '';
  final controller = await _mount(
    '<p><strong>before</strong>after</p>',
    onChange: (html) => changed = html,
    scroll: scroll,
  );
  await controller.setSelectionRange(6, 0);
  await _settle();
  await controller.embedVideo(_url);
  final initial = await _verify(controller, 100);
  _check(
      initial.contains('before') &&
          initial.indexOf('before') < initial.indexOf('<iframe') &&
          initial.indexOf('<iframe') < initial.indexOf('after'),
      'Insertion order: $initial');
  if (Uri.base.queryParameters['manual'] == '1') return;

  final cursor = await controller.getSelectionRange();
  _check(cursor.index == 8 && cursor.length == 0, 'Expected cursor at start of after');
  final video = _video;
  final saved = <int, String>{};
  for (final width in [75, 50, 25, 100]) {
    _choose('$width%');
    saved[width] = await _verify(controller, width);
    _check(identical(video, _video), 'Resize replaced the player');
  }
  controller.undo();
  await _verify(controller, 25);
  controller.redo();
  await _verify(controller, 100);

  _choose('삭제');
  await _settle();
  final remaining = await controller.getText();
  _check(_video == null && _editor.querySelector('.video-edit-button') == null, 'Stale video or button');
  _check(remaining.contains('<strong>before</strong>') && remaining.contains('after'), 'Deletion: $remaining');
  final cursorAfterDelete = await controller.getSelectionRange();
  _check(cursorAfterDelete.index == 7 && cursorAfterDelete.length == 0, 'Incorrect cursor after delete');
  controller.undo();
  await _verify(controller, 100);
  controller.redo();
  await _settle();
  _check(_video == null, 'Redo did not delete the video');

  for (final entry in saved.entries) {
    await controller.setText(entry.value);
    await _verify(controller, entry.key);
    _check(_editor.querySelectorAll('.video-edit-button').length == 1, 'Duplicate or missing edit button');
  }
  for (final width in ['', 'width="320"', 'width="40%"', 'width="90%" height="500" style="width: 10px"']) {
    await controller.setText(initial.replaceFirst('width="100%"', width));
    await _verify(controller, 100);
  }

  await controller.setText(_video!.outerHtml!);
  await _settle();
  _choose('50%');
  _check(await _verify(controller, 50) == changed, 'Video-only onTextChanged lost HTML');

  // Flutter scrolls the outer WebView, with the controls inside the editor document.
  await controller.setText('${'<p>line</p>' * 20}${saved[50]}${'<p>line</p>' * 80}');
  await _settle();
  await _settle();
  if (scroll.position.maxScrollExtent > 120) {
    scroll.jumpTo(120);
    await _settle();
    final button = _editor.querySelector('.video-edit-button')!;
    button.click();
    final videoRect = _video!.getBoundingClientRect();
    final buttonRect = button.getBoundingClientRect();
    _check((buttonRect.top - videoRect.top - 6).abs() < 1, 'Edit button drifted after scroll');
    final panel = _editor.querySelector('.floating-panel')!.getBoundingClientRect();
    _check(panel.left >= 0 && panel.right <= _editor.documentElement!.clientWidth, 'Clipped menu');
  }

  final restored = await _mount(saved[50]!);
  controller.dispose();
  scroll.dispose();
  await _verify(restored, 50);
  _check(_editor.querySelector('.video-edit-button') != null, 'Missing edit button after initial load');
  _editor.querySelector('.video-edit-button')!.click();
  restored.enableEditor(false);
  await _verify(restored, 50);
  _check(_editor.querySelector('.video-edit-button') == null, 'Edit button in read-only mode');

  _check(_editor.querySelector('.floating-panel')!.offsetWidth == 0, 'Open menu after disable');
  await restored.setText(saved[25]!);
  await _verify(restored, 25);
  _check(_editor.querySelector('.video-edit-button') == null, 'setText enabled editing');

  final clicks = <String>[];
  final viewer = await _mount(saved[50]!, editor: false, onImage: clicks.add);
  restored.dispose();
  await _verify(viewer, 50);
  for (final entry in saved.entries) {
    await viewer.setText(entry.value);
    await _verify(viewer, entry.key);
    _check(_editor.querySelector('.video-edit-button') == null, 'Edit button in viewer');
    _check(_editor.querySelector('.ql-editor')!.attributes['contenteditable'] == 'false', 'Editable viewer');
  }

  const image = 'data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw==';
  await viewer.setText('<p><img alt="test" src="$image"></p>${saved[50]}');
  await _settle();
  _editor.querySelector('.ql-editor img')!.click();
  _check(clicks.length == 1 && clicks.single == image, 'Viewer image callback: $clicks');
}

/// Runs the browser checks and exposes the result for headless Chrome.
Future<void> main() async {
  final page = html.document.documentElement!;
  try {
    await _run();
    page.dataset['result'] = 'PASS';
    debugPrint('PASS');
  } catch (error, stack) {
    page.dataset['result'] = 'FAIL';
    debugPrint('FAIL: $error\n$stack');
    rethrow;
  }
}
