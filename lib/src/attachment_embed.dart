/// Styles injected into the Web editor, outside the saved document.
const attachmentStyles = r'''
.ql-editor span.ql-attachment {
  display: inline-flex;
  box-sizing: border-box;
  width: 420px;
  max-width: 100%;
  vertical-align: middle;
  white-space: normal;
  direction: ltr;
  text-align: left;
  text-indent: 0;
  font: 400 14px/1.4 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
  letter-spacing: normal;
  color: #24292f;
  background: #fff;
  border: 1px solid #dfe3e8;
  border-radius: 8px;
  cursor: default;
}
.ql-attachment > span[contenteditable="false"] {
  box-sizing: border-box;
  display: flex;
  min-width: 0;
  flex: 1;
  gap: 14px;
  align-items: center;
  min-height: 72px;
  padding: 14px 19px;
  pointer-events: none;
  user-select: none;
  -webkit-user-select: none;
}
.ql-attachment svg { flex: none; color: #64748b; }
.ql-attachment .attachment-info { flex: 1; min-width: 0; }
.ql-attachment .attachment-name {
  display: flex;
  font-size: 15px;
  font-weight: 500;
  white-space: nowrap;
}
.attachment-name > span { overflow: hidden; text-overflow: ellipsis; }
.attachment-name .attachment-extension { flex: none; max-width: 40%; }
.ql-attachment .attachment-size {
  display: block;
  margin-top: 3px;
  font-size: 12px;
  color: #747d89;
}
.ql-attachment .attachment-progress {
  display: block;
  height: 4px;
  margin: 9px 0 6px;
  overflow: hidden;
  border-radius: 2px;
  background: #E2E8F0;
}
.ql-attachment .attachment-progress::before {
  content: '';
  display: block;
  height: 100%;
  width: 33.333%;
  border-radius: inherit;
  background: #4361EE;
  animation: attachment-slide 1.4s linear infinite;
}
@keyframes attachment-slide {
  from { transform: translateX(-100%); }
  to { transform: translateX(300%); }
}
.ql-attachment .attachment-cancel {
  flex: none;
  pointer-events: auto;
  cursor: pointer;
  white-space: nowrap;
  padding: 0 11px;
  min-height: 32px;
  border: 1px solid #cbd5e1;
  border-radius: 7px;
  background: #fff;
  color: #334155;
  font: inherit;
  font-size: 13px;
}
.ql-attachment .attachment-cancel:hover { background: #f1f5f9; border-color: #94a3b8; }
.ql-attachment .attachment-cancel:focus-visible { outline: 2px solid #4361EE; outline-offset: 2px; }
.ql-editor span.ql-attachment[role="button"] { cursor: pointer; }
.ql-editor span.ql-attachment[role="button"]:hover {
  background: #f7f9fc;
  border-color: #b9c4d4;
}
.ql-editor span.ql-attachment[data-selected],
.ql-editor span.ql-attachment:focus-visible {
  border-color: #79afff;
  outline: 2px solid #d7e9ff;
}
#attachment-delete { position: fixed; z-index: 1060; color: #b42318; }
#attachment-delete:hover { background: #fff2f0; }
@media (max-width: 320px) {
  .ql-attachment > span[contenteditable="false"] { gap: 8px; padding-inline: 10px; }
}
''';

/// Web-only Quill inline embed. Quill supplies a non-editable span and two
/// cursor guards, which are excluded from the serialized HTML.
const attachmentScript = r'''
const attachmentSelector = 'span.ql-attachment';
let verifiedAttachments = new Map();
let downloadingAttachmentId = null;
let uploadingAttachmentId = null;
let canCancelDownload = false;

function isDownloadingAttachment(id) {
  return !editorMode && id === downloadingAttachmentId && verifiedAttachments.has(id);
}

function isUploadingAttachment(id) {
  return editorMode && id === uploadingAttachmentId;
}

function setUploadingAttachmentId(id) {
  const previous = uploadingAttachmentId;
  uploadingAttachmentId = id;
  for (const node of quilleditor.root.querySelectorAll(attachmentSelector)) {
    const current = node.dataset.attachmentId;
    if (current === previous || current === id) {
      renderAttachment(node, Quill.find(node).contentNode);
    }
  }
}

function attachmentValue(input) {
  if (!input || typeof input.id !== 'string' || typeof input.name !== 'string') return null;
  const { id, name, size } = input;
  // IDs are opaque. Never turn legacy URLs, tokens in a query or paths into links.
  if (!id || /[\s\x00-\x1f:/\\?#]/.test(id) || !name.trim() ||
      /[\x00-\x1f/\\]/.test(name) || /^(data|javascript):/i.test(name.trim())) return null;
  const value = { id, name };
  if (Number.isSafeInteger(size) && size >= 0) value.size = size;
  return value;
}

function writeAttachment(node, value) {
  node.className = 'ql-attachment';
  node.dataset.attachmentId = value.id;
  node.dataset.fileName = value.name;
  if (value.size != null) node.dataset.fileSize = String(value.size);
  return node;
}

function storedAttachment(node) {
  const { attachmentId, fileName, fileSize } = node.dataset;
  return attachmentValue({
    id: attachmentId, name: fileName,
    size: /^\d+$/.test(fileSize) ? Number(fileSize) : null
  });
}

function cleanAttachment(node) {
  const value = storedAttachment(node);
  return value ? writeAttachment(document.createElement('span'), value) : null;
}

function attachmentHtml(root) {
  if (!root.querySelector(attachmentSelector)) return root.innerHTML;
  const copy = root.cloneNode(true);
  for (const card of copy.querySelectorAll(attachmentSelector)) {
    card.replaceWith(cleanAttachment(card) || '');
  }
  return copy.innerHTML;
}

function attachmentIcon(path, size) {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  svg.setAttribute('viewBox', '0 0 24 24');
  svg.setAttribute('width', size);
  svg.setAttribute('height', size);
  svg.setAttribute('fill', 'none');
  svg.setAttribute('stroke', 'currentColor');
  svg.setAttribute('stroke-width', '1.6');
  svg.setAttribute('stroke-linejoin', 'round');
  svg.setAttribute('stroke-linecap', 'round');
  svg.setAttribute('aria-hidden', 'true');
  const line = document.createElementNS(svg.namespaceURI, 'path');
  line.setAttribute('d', path);
  svg.append(line);
  return svg;
}

function attachmentSize(bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
  let unit = 0;
  while (bytes >= 1024 && unit < units.length - 1) {
    bytes /= 1024;
    unit++;
  }
  return bytes.toFixed(unit ? 2 : 0) + ' ' + units[unit];
}

function renderAttachment(node, content) {
  const stored = storedAttachment(node);
  const { name, size } = verifiedAttachments.get(stored.id) || stored;
  const downloading = isDownloadingAttachment(stored.id);
  const uploading = isUploadingAttachment(stored.id);
  const hadFocus = node.contains(document.activeElement);
  const info = document.createElement('span');
  info.className = 'attachment-info';
  const label = document.createElement('span');
  label.className = 'attachment-name';
  const base = document.createElement('span');
  const dot = name.lastIndexOf('.');
  base.textContent = dot > 0 ? name.slice(0, dot) : name;
  label.append(base);
  if (dot > 0) {
    const extension = document.createElement('span');
    extension.className = 'attachment-extension';
    extension.textContent = name.slice(dot);
    label.append(extension);
  }
  info.append(label);
  if (downloading || uploading) {
    const progress = document.createElement('span');
    progress.className = 'attachment-progress';
    progress.setAttribute('role', 'progressbar');
    progress.setAttribute('aria-label', name + (uploading ? ' 업로드 및 검사' : ' 다운로드'));
    info.append(progress);
  } else if (size != null) {
    const caption = document.createElement('span');
    caption.className = 'attachment-size';
    caption.textContent = attachmentSize(size);
    info.append(caption);
  }
  node.title = name;
  content.replaceChildren(
    attachmentIcon('M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z M14 2v6h6 M8 13h8 M8 17h5', 26),
    info
  );
  if (!downloading) {
    content.append(attachmentIcon('M12 3v12 M7 10l5 5 5-5 M4 16v4h16v-4', 22));
  } else if (canCancelDownload) {
    const cancel = document.createElement('button');
    cancel.type = 'button';
    cancel.className = 'attachment-cancel';
    cancel.textContent = '취소';
    cancel.setAttribute('aria-label', name + ' 다운로드 취소');
    content.append(cancel);
  }
  updateAttachmentRole(node);
  if (hadFocus && !canEditMedia()) {
    const target = downloading ? content.querySelector('.attachment-cancel') : node;
    target?.focus({ preventScroll: true });
  }
}

function setDownloadingAttachmentId(id, canCancel) {
  const previous = downloadingAttachmentId;
  downloadingAttachmentId = id;
  canCancelDownload = canCancel;
  for (const node of quilleditor.root.querySelectorAll(attachmentSelector)) {
    const current = node.dataset.attachmentId;
    if ((current === previous || current === id) && verifiedAttachments.has(current)) {
      renderAttachment(node, Quill.find(node).contentNode);
    }
  }
}

function setAttachmentMetadata(json) {
  const previous = verifiedAttachments;
  verifiedAttachments = new Map();
  for (const [id, metadata] of Object.entries(JSON.parse(json))) {
    const value = attachmentValue({ ...metadata, id });
    if (value) verifiedAttachments.set(id, value);
  }
  for (const node of quilleditor.root.querySelectorAll(attachmentSelector)) {
    const id = node.dataset.attachmentId;
    const before = previous.get(id);
    const after = verifiedAttachments.get(id);
    if (before?.name !== after?.name || before?.size !== after?.size) {
      renderAttachment(node, Quill.find(node).contentNode);
    }
  }
}

class AttachmentBlot extends Embed {
  static blotName = 'attachment';
  static tagName = 'SPAN';
  static className = 'ql-attachment';

  static create(value) {
    return writeAttachment(super.create(), value);
  }

  static value(node) {
    return storedAttachment(node);
  }

  constructor(scroll, node) {
    super(scroll, node);
    renderAttachment(node, this.contentNode);
  }

  // Ignore character formats. Alignment belongs to the paragraph.
  format() {}

  optimize(context) {
    super.optimize(context);
    // Inserting inside bold text or a link can leave an enclosing inline blot.
    // Isolate just the embed so both sides retain their original formatting.
    while (this.parent instanceof Inline) {
      this.parent.isolate(this.offset(), this.length()).unwrap();
    }
  }

  // Quill's copy/cut path calls html() instead of the editor's getText().
  html() {
    return cleanAttachment(this.domNode).outerHTML;
  }
}
Quill.register(AttachmentBlot, true);

function attachmentDelta(delta) {
  if (!delta.ops?.some(op => op.insert?.attachment !== undefined)) return delta;
  const result = new Delta();
  for (const op of delta.ops) {
    if (op.insert && typeof op.insert === 'object' && 'attachment' in op.insert) {
      const value = attachmentValue(op.insert.attachment);
      if (value) result.insert({ attachment: value });
    } else {
      result.push(op);
    }
  }
  return result;
}

let selectedAttachment = null;
let attachmentDelete = null;
let lastCaret = 0;

function updateAttachmentRole(node) {
  if (canEditMedia() || isDownloadingAttachment(node.dataset.attachmentId)) {
    node.removeAttribute('role');
    node.removeAttribute('tabindex');
  } else {
    node.setAttribute('role', 'button');
    node.tabIndex = 0;
  }
}

function clearAttachmentSelection() {
  if (!selectedAttachment) return;
  selectedAttachment.removeAttribute('data-selected');
  selectedAttachment = null;
  attachmentDelete.remove();
  attachmentDelete = null;
  if (window.frameElement) window.parent.document.removeEventListener('pointerdown', clearAttachmentSelection, true);
}

function positionAttachmentDelete() {
  if (!selectedAttachment) return;
  if (!selectedAttachment.isConnected || !canEditMedia()) return clearAttachmentSelection();
  const rect = selectedAttachment.getBoundingClientRect();
  attachmentDelete.style.left = Math.max(0, rect.right - attachmentDelete.offsetWidth - 6) + 'px';
  attachmentDelete.style.top = (rect.top + 6) + 'px';
}

function deleteAttachment() {
  if (!canEditMedia() || !quilleditor.root.contains(selectedAttachment)) return;
  const index = quilleditor.getIndex(Quill.find(selectedAttachment));
  clearAttachmentSelection();
  quilleditor.history.cutoff();
  quilleditor.deleteText(index, 1, Quill.sources.USER);
  quilleditor.setSelection(index, 0, Quill.sources.SILENT);
  quilleditor.history.cutoff();
}

function selectAttachment(node) {
  closePanel();
  const index = quilleditor.getIndex(Quill.find(node));
  quilleditor.setSelection(index, 1, Quill.sources.USER);
  selectedAttachment = node;
  node.setAttribute('data-selected', '');
  attachmentDelete = document.createElement('button');
  attachmentDelete.id = 'attachment-delete';
  attachmentDelete.className = 'floating-panel-btn';
  attachmentDelete.type = 'button';
  attachmentDelete.textContent = '삭제';
  attachmentDelete.setAttribute('aria-label', '첨부파일 삭제');
  attachmentDelete.onmousedown = event => event.preventDefault();
  attachmentDelete.onclick = deleteAttachment;
  document.body.append(attachmentDelete);
  positionAttachmentDelete();
  if (window.frameElement) window.parent.document.addEventListener('pointerdown', clearAttachmentSelection, true);
}

function insertAttachment(id, name, size, index) {
  const value = attachmentValue({ id, name, size });
  if (!canEditMedia() || !value || (size != null && value.size == null)) return false;
  const selection = quilleditor.hasFocus() ? quilleditor.getSelection() : null;
  const caret = index ?? selection?.index ?? lastCaret;
  const at = Math.min(Math.max(0, caret), quilleditor.getLength() - 1);
  closePanel();
  quilleditor.history.cutoff();
  quilleditor.updateContents(new Delta().retain(at).insert({ attachment: value }), Quill.sources.USER);
  quilleditor.setSelection(at + 1, 0, Quill.sources.SILENT);
  quilleditor.history.cutoff();
  return true;
}

function getAttachmentIds() {
  const ids = [];
  for (const op of quilleditor.getContents().ops) {
    if (op.insert?.attachment) ids.push(op.insert.attachment.id);
  }
  return JSON.stringify(ids);
}

function installAttachments() {
  const root = quilleditor.root;
  // Return only the canonical embed even if pasted markup includes child nodes.
  quilleditor.clipboard.addMatcher('.ql-attachment', node => {
    const value = node.matches(attachmentSelector) && storedAttachment(node);
    return value ? new Delta().insert({ attachment: value }) : new Delta();
  });

  let previousIds = '[]';
  quilleditor.on('editor-change', (event, change) => {
    if (event === 'selection-change') {
      if (change) lastCaret = change.index;
      if (selectedAttachment && (!selectedAttachment.isConnected || !change || change.length !== 1 || change.index !==
          quilleditor.getIndex(Quill.find(selectedAttachment)))) clearAttachmentSelection();
      return;
    }
    if (selectedAttachment && !root.contains(selectedAttachment)) clearAttachmentSelection();
    if (!change.ops.some(op => op.delete || op.insert?.attachment)) return;
    const ids = getAttachmentIds();
    if (ids === previousIds) return;
    previousIds = ids;
    OnAttachmentsChanged(ids);
  });

  root.addEventListener('mousedown', event => {
    if (canEditMedia() && event.target.closest(attachmentSelector)) event.preventDefault();
  });
  root.addEventListener('click', event => {
    const node = event.target.closest(attachmentSelector);
    if (!node) return;
    event.preventDefault();
    event.stopPropagation();
    const id = node.dataset.attachmentId;
    if (canEditMedia()) {
      selectAttachment(node);
    } else if (isDownloadingAttachment(id)) {
      if (canCancelDownload && event.target.closest('.attachment-cancel')) OnAttachmentCancel(id);
    } else {
      OnAttachmentTap(id);
    }
  }, true);
  root.addEventListener('keydown', event => {
    if (canEditMedia() || (event.key !== 'Enter' && event.key !== ' ')) return;
    const node = event.target.closest(attachmentSelector);
    if (!node) return;
    event.stopPropagation();
    // Let the native button generate exactly one click, without Quill handling the key.
    if (!event.repeat && event.target.matches('.attachment-cancel')) return;
    event.preventDefault();
    const id = node.dataset.attachmentId;
    if (!event.repeat && !isDownloadingAttachment(id)) OnAttachmentTap(id);
  }, true);
}
''';
