// Run in a Flutter Web host with post_video.html. Use ?manual=1 for the real toolbar.
// ignore_for_file: avoid_web_libraries_in_flutter

import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:js_util' as js;

import 'package:flutter/material.dart';
import 'package:quill_html_editor/quill_html_editor.dart';
import 'package:quill_html_editor/src/widgets/link_dialog.dart';

html.Element get _frame => html.document.querySelector('iframe[srcdoc]')!;
html.Document get _document => js.getProperty(_frame, 'contentDocument');
Object get _window => js.getProperty(_frame, 'contentWindow');

Map? _begin() {
  final data = js.callMethod<String?>(_window, 'beginLinkEdit', []);
  return data == null ? null : jsonDecode(data);
}

void _finish(String? text, String? url) {
  js.callMethod(_window, 'finishLinkEdit', [text, url]);
}

void _check(bool condition, String reason) {
  if (!condition) throw StateError(reason);
}

Future<void> _settle() async {
  await html.window.animationFrame;
  await html.window.animationFrame;
}

Future<QuillEditorController> _mount({bool editor = true, String text = ''}) async {
  final controller = QuillEditorController();
  final ready = Completer<void>();
  runApp(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: Column(children: [
          ToolBar(controller: controller, toolBarConfig: const [ToolBarStyle.link]),
          QuillHtmlEditor(
            isEditor: editor,
            controller: controller,
            minHeight: 200,
            text: text,
            onEditorCreated: () {
              if (!ready.isCompleted) ready.complete();
            },
          ),
        ]),
      ),
    ),
  ));
  await ready.future.timeout(const Duration(seconds: 20));
  await _settle();
  return controller;
}

Future<void> _run() async {
  final controller = await _mount();
  if (Uri.base.queryParameters['manual'] == '1') return;

  const url = 'https://예시.한국/자료?항목=값&순서=1';
  const label = '한글 <b> & "자료" 😀';
  _check(normalizeLinkUrl('  예시.한국/자료?항목=값&순서=1  ') == url, 'URL normalization');
  _check(normalizeLinkUrl('http://example.com') == 'http://example.com', 'HTTP');
  for (final invalid in ['', ' ', 'not valid', 'https://', 'javascript:void(0)', 'data:text/plain,a', 'file:///a']) {
    _check(normalizeLinkUrl(invalid) == null, 'Accepted invalid URL');
  }

  await controller.setText('<p>AB</p>');
  await controller.setSelectionRange(1, 0);
  final insert = _begin()!;
  _check(insert['text'] == '' && insert['url'] == null, 'Expected insertion');
  controller.unFocus();
  _finish(label, url);
  final cursor = await controller.getSelectionRange();
  _check(cursor.index == 1 + label.length && cursor.length == 0, 'Cursor after insert');
  final saved = await controller.getText();
  _check(!saved.contains('ql-cursor') && !saved.contains('\uFEFF'), 'Cursor leaked into saved HTML');
  final delta = await controller.getDelta();

  Future<void> verifyLink() async {
    final anchor = _document.querySelectorAll('.ql-editor a').single;
    _check(anchor.text == label && anchor.attributes['href'] == url, 'Incorrect anchor');
    _check(await controller.getPlainText() == 'A${label}B\n', 'Incorrect surrounding text');
    final op = (await controller.getDelta())['ops'][1];
    _check(op['insert'] == label && op['attributes']['link'] == url, 'Incorrect link Delta');
  }

  await verifyLink();
  js.callMethod(_document, 'execCommand', ['insertText', false, '!']);
  await _settle();
  _check(await controller.getPlainText() == 'A$label!B\n', 'Typing after link');
  _check(_document.querySelector('.ql-editor a')?.text == label, 'Typing inherited link');
  controller.undo();
  await _settle();
  await verifyLink();
  controller.undo();
  await _settle();
  _check(await controller.getPlainText() == 'AB\n', 'Undo insert');
  controller.redo();
  await _settle();
  await verifyLink();

  await controller.setText(saved);
  await verifyLink();
  await controller.setDelta(delta);
  await verifyLink();
  await controller.setSelectionRange(1, label.length);
  final edit = _begin()!;
  _check(edit['text'] == label && edit['url'] == url, 'Selected existing link');
  const otherUrl = 'https://example.com';
  _finish('교체', otherUrl);
  _check(await controller.getPlainText() == 'A교체B\n', 'Selected replacement');
  controller.undo();
  await _settle();
  await verifyLink();
  controller.redo();
  await _settle();
  _check(_document.querySelector('.ql-editor a')?.attributes['href'] == otherUrl, 'Redo edit');

  await controller.setDelta({
    'ops': [
      {
        'insert': 'A',
        'attributes': {'italic': true}
      },
      {
        'insert': '자료',
        'attributes': {'bold': true}
      },
      {
        'insert': '보기',
        'attributes': {'color': '#123456', 'size': 'large'}
      },
      {'insert': 'B\n'},
    ],
  });
  await controller.setSelectionRange(1, 4);
  _check(_begin()!['text'] == '자료보기', 'Selected text');
  controller.unFocus();
  _finish(null, null);
  final selection = await controller.getSelectionRange();
  _check(selection.index == 1 && selection.length == 4, 'Restore selection on cancellation');
  _check(_begin()!['url'] == null, 'Cancel modified document');
  _finish('자료보기', url);
  final ops = (await controller.getDelta())['ops'];
  _check(ops[0]['attributes']['italic'] == true && ops[0]['attributes']['link'] == null, 'Changed prefix');
  _check(ops[1]['attributes']['bold'] == true && ops[1]['attributes']['link'] == url, 'Lost bold');
  _check(ops[2]['attributes']['color'] == '#123456' && ops[2]['attributes']['size'] == 'large', 'Lost style');
  _check(ops[2]['attributes']['link'] == url && ops[3]['attributes']?['link'] == null, 'Incorrect link range');

  await controller.setSelectionRange(2, 0);
  final existing = _begin()!;
  _check(existing['text'] == '자료보기' && existing['url'] == url, 'Link split across formatting runs');
  _finish('자료보기', otherUrl);
  final updatedOps = (await controller.getDelta())['ops'];
  _check(updatedOps[1]['attributes']['link'] == otherUrl && updatedOps[2]['attributes']['link'] == otherUrl,
      'Editing a link at the caret missed part of its range');
  _check(updatedOps[1]['attributes']['bold'] == true && updatedOps[2]['attributes']['size'] == 'large',
      'URL-only edit lost formatting');
  await controller.setSelectionRange(3, 0);
  _check(_begin()!['url'] == otherUrl, 'Edited link URL');
  _finish('자료보기', null);
  _check(_document.querySelector('.ql-editor a') == null, 'Incomplete unlink');
  _check(await controller.getPlainText() == 'A자료보기B\n', 'Unlink deleted text');
  _check((await controller.getDelta())['ops'][1]['attributes']['bold'] == true, 'Unlink lost formatting');

  controller.undo();
  await _settle();
  await controller.setSelectionRange(2, 2);
  _check(_begin()!['text'] == '료보', 'Expanded a partial selection');
  _finish('교체', url);
  _check(await controller.getPlainText() == 'A자교체기B\n', 'Replaced text outside selection');
  final partial = (await controller.getDelta())['ops'];
  _check(partial[1]['attributes']['link'] == otherUrl && partial[3]['attributes']['link'] == otherUrl,
      'Partial selection changed surrounding links');

  const image = 'data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw==';
  final video = Uri.base.resolve('post_video.html');
  await controller.setText('<p><img alt="test" src="$image">자료</p><iframe class="ql-video" src="$video"></iframe>');
  await controller.insertAttachment(attachmentId: 'sample', fileName: '자료.pdf', index: 1);
  final card = _document.querySelector('.ql-editor .ql-attachment')!;
  final player = _document.querySelector('.ql-editor iframe.ql-video')!;
  final picture = _document.querySelector('.ql-editor img')!;
  await controller.setSelectionRange(2, 2);
  _check(_begin()!['text'] == '자료', 'Selection after embeds');
  _finish('링크', url);
  _check(identical(_document.querySelector('.ql-editor .ql-attachment'), card), 'Replaced attachment');
  _check(identical(_document.querySelector('.ql-editor img'), picture), 'Replaced image');
  _check(identical(_document.querySelector('.ql-editor iframe.ql-video'), player), 'Replaced player');

  _check(_document.querySelector('.ql-editor a')?.text == '링크', 'Link missing from mixed document');
  controller.enableEditor(false);
  await _settle();
  _check(_begin() == null, 'Disabled editor opened dialog');
  final viewer = await _mount(editor: false, text: saved);
  controller.dispose();
  _check(_begin() == null, 'Viewer opened dialog');
  _check(_document.querySelector('.ql-editor a')?.attributes['href'] == url, 'Viewer lost link');
  await viewer.setText('<p><a href="javascript:void(0)">unsafe</a></p>');
  _check(!(await viewer.getText()).contains('javascript:'), 'Unsafe HTML link');
  await viewer.setDelta({
    'ops': [
      {
        'insert': 'unsafe',
        'attributes': {'link': 'data:text/plain,a'}
      },
    ],
  });
  _check(!(await viewer.getText()).contains('data:text/plain'), 'Unsafe Delta link');
}

/// Exposes the outcome to headless Chrome without logging editor content.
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
