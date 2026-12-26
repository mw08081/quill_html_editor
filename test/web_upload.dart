// ignore_for_file: avoid_web_libraries_in_flutter

import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:js_util' as js;

import 'package:flutter/material.dart';
import 'package:quill_html_editor/quill_html_editor.dart';

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

Future<void> settle() async {
  for (var i = 0; i < 4; i++) {
    await html.window.animationFrame;
  }
}

Object get frame => js.getProperty(html.document.querySelector('iframe[srcdoc]')!, 'contentWindow');
dynamic evaluate(String code) => js.callMethod(frame, 'eval', [code]);
html.Document get editorDocument => js.getProperty(frame, 'document');

String cardLayout() => jsonEncode([
      for (final card in editorDocument.querySelectorAll('.ql-attachment'))
        [card.offsetWidth, card.offsetHeight, card.offsetTop],
    ]);

Future<void> run() async {
  const id = '@draft_AbCdEf1234567890';
  final controller = QuillEditorController();
  final scroll = ScrollController();
  final ready = Completer<void>();
  final events = <String>[];

  Future<void> show(
    String? upload, {
    bool editor = true,
    double width = 420,
    Map<String, AttachmentMetadata> verified = const {},
  }) async {
    runApp(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          controller: scroll,
          child: SizedBox(
            width: width,
            child: QuillHtmlEditor(
              controller: controller,
              isEditor: editor,
              minHeight: 100,
              uploadingAttachmentId: upload,
              downloadingAttachmentId: id,
              verifiedAttachments: verified,
              onTextChanged: (_) => events.add('text'),
              onAttachmentsChanged: (_) => events.add('ids'),
              onEditorCreated: () {
                if (!ready.isCompleted) ready.complete();
              },
            ),
          ),
        ),
      ),
    ));
    await ready.future.timeout(const Duration(seconds: 20));
    await settle();
  }

  await show(id); // State arrives before cards, without verified metadata.
  await controller.setText('<p>앞뒤</p>');
  await controller.insertAttachment(
      attachmentId: id, fileName: '매우 긴 한글 파일 이름과 확장자입니다.longextension', fileSize: 128788, index: 1);
  await controller.insertAttachment(attachmentId: 'server_b', fileName: '용량 미상.pdf', index: 2);
  await controller.insertAttachment(attachmentId: id, fileName: '반복.xlsx', index: 3);
  await settle();
  final progressBars = editorDocument.querySelectorAll('.attachment-progress');
  check(progressBars.length == 2, 'Draft and duplicate progress');
  check(progressBars.first.attributes['aria-label']!.contains('업로드'), 'Upload accessibility');
  await controller.setSelectionRange(0, 1);
  await settle();
  final saved = await controller.getText();
  final delta = jsonEncode(await controller.getDelta());
  final history = evaluate('JSON.stringify(quilleditor.history.stack)');
  events.clear();
  for (final width in [420.0, 270.0]) {
    await show(null, width: width);
    final layout = cardLayout();
    final cards = editorDocument.querySelectorAll('.ql-attachment');
    check(cards.first.offsetWidth == width && cards.first.offsetHeight == 74, 'Unexpected dimensions');
    check(cards.first.scrollWidth <= cards.first.clientWidth, 'Long file name overflow');
    check(cards.first.querySelector('.attachment-extension')!.text == '.longextension', 'Lost extension');
    for (final upload in [id, 'server_b', 'missing', null, id]) {
      await show(upload, width: width);
      check(cardLayout() == layout, 'Card geometry');
      for (final card in cards) {
        final active = card.dataset['attachmentId'] == upload;
        final progress = card.querySelector('.attachment-progress');
        final size = card.querySelector('.attachment-size');
        check((progress != null) == active, 'Wrong progress for $upload');
        final expectedSize = card == cards.first && !active ? '125.77 KB' : null;
        check(size?.text == expectedSize, 'Size after switching to $upload');
        check(card.querySelectorAll('svg').length == 2 && card.querySelector('button') == null, 'Upload icons');
      }
      check(await controller.getText() == saved && jsonEncode(await controller.getDelta()) == delta, 'Stored data');
      check(evaluate('JSON.stringify(quilleditor.history.stack)') == history, 'History');
      final range = await controller.getSelectionRange();
      check(range.index == 0 && range.length == 1, 'Selection');
    }
    debugPrint('Upload layout $width $layout');
  }
  check(events.isEmpty, 'UI emitted document events');
  await show(id, verified: const {id: AttachmentMetadata(fileName: '서버 확인.xlsx', fileSize: 42)});
  check(editorDocument.querySelectorAll('.attachment-progress').length == 2, 'Metadata lost progress');
  await show(id, editor: false);
  check(editorDocument.querySelector('.attachment-progress') == null, 'Viewer accepted unverified ID');
  await show(id, editor: false, verified: const {id: AttachmentMetadata(fileName: '서버 확인.xlsx')});
  final download = editorDocument.querySelector('.attachment-progress')!;
  check(download.attributes['aria-label']!.contains('다운로드'), 'Viewer mode');
  await show(id);
  editorDocument.querySelector('.ql-attachment')!.click();
  await settle();
  editorDocument.querySelector('#attachment-delete')!.click();
  await settle();
  check((await controller.getAttachmentIds()).length == 2, 'Delete while uploading');
  controller.undo();
  await settle();
  check(editorDocument.querySelectorAll('.attachment-progress').length == 2, 'Undo progress');
  controller.redo();
  await settle();
  check((await controller.getAttachmentIds()).length == 2, 'Redo deletion');
  controller.undo();
  await settle();

  // Exercise the actual clipboard event and Quill paste conversion.
  check(evaluate("""(()=>{
    const cards=document.querySelectorAll('.ql-attachment'), r=document.createRange();
    r.setStartBefore(cards[0]);r.setEndAfter(cards[2]);
    const s=document.getSelection();s.removeAllRanges();s.addRange(r);
    const data=new DataTransfer();
    quilleditor.root.dispatchEvent(new ClipboardEvent('copy',{clipboardData:data,bubbles:true,cancelable:true}));
    const html=data.getData('text/html');
    const copied=quilleditor.clipboard.convert({html,text:data.getData('text/plain')});
    return !/progress|업로드|button/.test(html) && copied.ops.filter(o=>o.insert?.attachment).length===3;
  })()"""), 'Clipboard UI leak');
  await controller.setText('${'<p>줄</p>' * 20}$saved${'<p>줄</p>' * 30}');
  await settle();
  scroll.jumpTo(280);
  await settle();
  final editor = editorDocument.querySelector('.ql-editor')!;
  final height = editor.scrollHeight;
  for (final upload in [null, id, 'server_b', null]) {
    await show(upload, width: 270);
    check(scroll.offset == 280 && editor.scrollHeight == height, 'Scroll and document height');
  }
  debugPrint('Upload scroll ${scroll.offset}, body height $height');

  // Leave an uploading editor ready for browser keyboard and IME checks.
  await show(id, width: 270);
  await controller.setText('<p>앞뒤</p>');
  await controller.insertAttachment(attachmentId: id, fileName: '실습.xlsx', index: 1);
  await controller.setSelectionRange(0, 0);
  await settle();
}

Future<void> main() async {
  try {
    await run();
    html.document.documentElement!.dataset['result'] = 'PASS';
    debugPrint('UPLOAD PASS');
  } catch (e, s) {
    html.document.documentElement!.dataset['result'] = 'FAIL';
    debugPrint('$e\n$s');
    rethrow;
  }
}
