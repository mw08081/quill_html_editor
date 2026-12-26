// Run as a Flutter Web app. Add ?manual=1 for an empty interactive editor.
// ignore_for_file: avoid_web_libraries_in_flutter

import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:js_util' as js;

import 'package:flutter/material.dart';
import 'package:quill_html_editor/quill_html_editor.dart';

html.Document get _editor =>
    js.getProperty<html.Document>(html.document.querySelector('iframe[srcdoc]')!, 'contentDocument');

List<html.Element> get _cards => _editor.querySelectorAll('.ql-editor span.ql-attachment');

bool get _canDelete => (_editor.querySelector('#attachment-delete')?.offsetWidth ?? 0) > 0;

void _check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

Future<void> _settle() async {
  await html.window.animationFrame;
  await html.window.animationFrame;
}

Future<QuillEditorController> _mount({
  String text = '',
  bool editor = true,
  Map<String, AttachmentMetadata> verified = const {},
  required ValueChanged<String> onTap,
  ValueChanged<List<String>>? onChange,
  ValueChanged<String>? onText,
}) async {
  final controller = QuillEditorController();
  final ready = Completer<void>();
  runApp(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: QuillHtmlEditor(
          controller: controller,
          text: text,
          minHeight: 100,
          isEditor: editor,
          verifiedAttachments: verified,
          onAttachmentTap: onTap,
          onAttachmentsChanged: onChange,
          onTextChanged: onText,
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

Future<void> _run() async {
  final taps = <String>[];
  final changes = <String>[];
  var changed = '';
  final c = await _mount(
    onTap: taps.add,
    onChange: (ids) => changes.add(ids.join(',')),
    onText: (value) => changed = value,
  );
  if (Uri.base.queryParameters['manual'] == '1') return;

  // Each operation must produce exactly one ordered list, including duplicates.
  Future<void> expectIds(String expected) async {
    await _settle();
    final ids = await c.getAttachmentIds();
    _check(ids.join(',') == expected, 'Expected "$expected", got $ids');
    _check(changes.length == 1 && changes.single == expected, 'Unexpected callbacks: $changes');
    changes.clear();
  }

  const name = '컴활 "1급" & <실습자료>.xlsx';
  await c.setText('<p>앞뒤</p>');
  await c.setSelectionRange(1, 0);
  await _settle();
  c.unFocus(); // Opening a file picker moves focus outside Quill.
  await _settle();
  await c.insertAttachment(attachmentId: 'a', fileName: name, fileSize: 128788);
  await expectIds('a');
  _check((await c.getSelectionRange()).index == 2, 'Attachment must occupy one index');
  final card = _cards.single;
  final rect = card.getBoundingClientRect();
  _check(rect.width <= 420 && rect.height >= 72 && rect.height <= 80, 'Unexpected dimensions: $rect');
  _check(card.querySelector('[contenteditable="false"]') != null, 'Editable card contents');
  _check(card.text!.contains('125.77') && card.text!.contains('KB'), 'Incorrect size: ${card.text}');
  final mixed = await c.getText();
  _check(mixed.startsWith('<p>앞<span') && mixed.endsWith('</span>뒤</p>'), mixed);
  _check(mixed.contains('data-attachment-id="a"') && mixed.contains('data-file-size="128788"'), mixed);
  _check(!mixed.contains('<svg') && !mixed.contains('<button') && !mixed.contains('contenteditable'), mixed);
  final ops = (await c.getDelta())['ops'] as List;
  final attachment = ops[1]['insert']['attachment'];
  _check(attachment['id'] == 'a' && attachment['name'] == name && attachment['size'] == 128788, '$ops');
  await c.insertAttachment(attachmentId: 'b', fileName: '옛 파일.pdf');
  await expectIds('a,b');
  _check(!_cards.last.attributes.containsKey('data-file-size'), 'Missing size became zero');
  await c.insertAttachment(attachmentId: 'a', fileName: name, fileSize: 128788);
  await expectIds('a,b,a');
  final delta = await c.getDelta();
  await c.setSelectionRange(0, 0);
  await _settle();
  await c.insertText('문장', index: 0);
  await _settle();
  final beforeSelect = await c.getText();
  _cards[1].click();
  await _settle();
  _check(_canDelete && taps.isEmpty, 'Editor click should only select the card');
  _check(await c.getText() == beforeSelect && changes.isEmpty, 'Selection or text changed attachments');
  _editor.querySelector('#attachment-delete')!.click();
  await expectIds('a,a');
  c.undo();
  await expectIds('a,b,a');
  c.redo();
  await expectIds('a,a');
  c.clear();
  await expectIds('');
  await c.setDelta(delta);
  await expectIds('a,b,a');

  await c.setText('<p><span class="ql-attachment" data-attachment-id="b" data-file-name="old.pdf" '
      'onclick="return false"><b>ignored</b></span></p>');
  await expectIds('b');
  await c.setSelectionRange(0, 0);
  await _settle();
  c.setFormat(format: 'align', value: 'center');
  await _settle();
  final centered = await c.getText();
  final alignedDelta = await c.getDelta();
  debugPrint('HTML $centered');
  debugPrint('Delta $alignedDelta');
  _check(centered == changed && centered.contains('ql-align-center'), 'onTextChanged or alignment: $changed');
  _check(centered.contains('></span>') && !centered.contains('onclick') && !centered.contains('ignored'), centered);
  _check(alignedDelta['ops'].last['attributes']['align'] == 'center', '$alignedDelta');
  await c.setText(centered);
  await _settle();
  _check(changes.isEmpty && (await c.getText()).contains('ql-align-center'), 'HTML round trip changed document');
  await c.setDelta(alignedDelta);
  await _settle();
  _check(await c.getText() == centered && changes.isEmpty, 'Delta alignment round trip failed');

  // Character formatting on either side must not leak into an attachment.
  await c.setText('<p><strong>앞뒤</strong></p>');
  await expectIds('');
  await c.insertAttachment(attachmentId: 'b', fileName: 'old.pdf', index: 1);
  await expectIds('b');
  final bold = await c.getText();
  _check(bold.contains('<strong>앞</strong><span') && bold.contains('</span><strong>뒤</strong>'), bold);
  await c.setText(centered);
  await _settle();
  _check(changes.isEmpty, 'Moving an unchanged ID should not emit another list');
  c.enableEditor(false);
  await _settle();
  _cards.single.click();
  _check(!_canDelete && taps.length == 1 && taps.single == 'b', 'Disabled editor: $taps');

  final viewer = await _mount(
    text: centered,
    editor: false,
    onTap: taps.add,
    verified: const {'b': AttachmentMetadata(fileName: '서버 확인.pdf', fileSize: 2048)},
  );
  c.dispose();
  final verified = _cards.single;
  _check(verified.text!.contains('서버 확인') && verified.text!.contains('KB'), 'Metadata: ${verified.text}');
  _check(await viewer.getText() == centered, 'Display override must not edit the stored document');
  _check(verified.attributes['role'] == 'button' && verified.tabIndex == 0, 'Inaccessible attachment');
  _check((await viewer.getAttachmentIds()).single == 'b', 'Lost initial attachment');
  verified.click();
  _check(!_canDelete && taps.join(',') == 'b,b', 'Viewer callbacks: $taps');
  await _testDownloads();
  viewer.dispose();
}

// Rebuild the same narrow viewer so updates go through didUpdateWidget.
Future<void> _testDownloads() async {
  const a =
      '<p><span class="ql-attachment" data-attachment-id="a" data-file-name="a.xlsx" data-file-size="1"></span></p>';
  const b = '<p><span class="ql-attachment" data-attachment-id="b" data-file-name="b.pdf"></span></p>';
  const body = '$a$b$a';
  const files = {
    'a': AttachmentMetadata(fileName: '아주 긴 한글 파일 이름이 들어간 실습자료.xlsx', fileSize: 2048),
    'b': AttachmentMetadata(fileName: '크기 미상.pdf'),
  };
  final controller = QuillEditorController();
  final ready = Completer<void>();
  final taps = <String>[];
  final cancels = <String>[];

  Future<void> show(
    String? id, {
    Map<String, AttachmentMetadata> verified = files,
    bool cancellable = true,
    bool editor = false,
    bool enabled = false,
  }) async {
    runApp(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 270,
            child: QuillHtmlEditor(
              controller: controller,
              text: body,
              minHeight: 100,
              isEditor: editor,
              isEnabled: enabled,
              verifiedAttachments: verified,
              downloadingAttachmentId: id,
              onAttachmentTap: taps.add,
              onAttachmentCancel: cancellable ? cancels.add : null,
              onEditorCreated: () {
                if (!ready.isCompleted) ready.complete();
              },
            ),
          ),
        ),
      ),
    ));
    await ready.future.timeout(const Duration(seconds: 20));
    await _settle();
  }

  bool active(html.Element card) => card.querySelector('.attachment-progress[role="progressbar"]') != null;
  const button = 'button.attachment-cancel';
  await show('a');
  final cards = _cards;
  final height = _editor.querySelector('.ql-editor')!.offsetHeight;
  final delta = jsonEncode(await controller.getDelta());
  _check(cards.length == 3 && active(cards.first) && !active(cards[1]) && active(cards.last), 'Initial A/B/A');
  _check(cards.first.querySelector('.attachment-size') == null && await controller.getText() == body, 'Active HTML');
  _check(cards.first.querySelector('.attachment-extension')!.text == '.xlsx', 'Missing extension');
  _check(cards.first.scrollWidth <= cards.first.clientWidth, 'Narrow card overflow');
  final cancel = cards.first.querySelector(button)!;
  final rect = cancel.getBoundingClientRect();
  final hit = js.callMethod(_editor, 'elementFromPoint', [rect.left.round() + 5, rect.top.round() + 5]);
  _check(hit == cancel && cancel.text == '취소' && cancel.tabIndex == 0, 'Inaccessible cancel button');
  cards.first.click();
  cancel.click();
  cards[1].click();
  _check(taps.join(',') == 'b' && cancels.join(',') == 'a' && active(cards.first), 'Events: $taps / $cancels');

  await show('a', cancellable: false);
  cards.last.click();
  _check(active(cards.last) && _editor.querySelector(button) == null && taps.length == 1, 'No cancel handler');
  await show('a', verified: const {});
  _check(!cards.any(active), 'Unverified progress');
  await show('a');
  _check(active(cards.last) && cards.last.querySelector(button) != null, 'Metadata refresh');
  await show('b');
  _check(!active(cards.first) && active(cards[1]) && !active(cards.last), 'Switch to file of unknown size');
  cards[1].querySelector(button)!.click();
  _check(cancels.join(',') == 'a,b' && taps.length == 1, 'Cancel after switching IDs');

  await show(null);
  _check(!cards.any(active) && _editor.querySelector(button) == null, 'Progress after reset');
  _check(cards.first.querySelector('.attachment-size')!.text == '2.00 KB', 'Size not restored');
  _check(cards[1].querySelector('.attachment-size') == null, 'Unknown size after reset');
  _check(_cards.first == cards.first && _editor.querySelector('.ql-editor')!.offsetHeight == height, 'Layout changed');
  cards.first.click();
  _check(taps.join(',') == 'b,a', 'Tap after reset');
  _check(await controller.getText() == body && jsonEncode(await controller.getDelta()) == delta, 'Document changed');

  await show('a');
  await show('a', editor: true);
  _check(!cards.any(active), 'Download UI in disabled editor');
  await show('a', editor: true, enabled: true);
  cards.first.click();
  _check(!cards.any(active) && _canDelete && taps.length == 2, 'Editor selection after download');
}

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
