/// Web-only link editing. Keep the original Quill range in the iframe while
/// Flutter owns focus, separate from the range expanded for editing a link.
const linkEditorScript = r'''
// Quill's video format calls the built-in Link.sanitize too. Give anchors
// their own policy so relative video sources still resolve as before.
class WebLink extends Quill.import('formats/link') {
  static sanitize(value) {
    // Also enforce the protocol on imported HTML, Delta and direct format calls.
    if (typeof value !== 'string') return this.SANITIZED_URL;
    let url = value.trim();
    if (!url || /[\s\x00-\x1f\x7f\\<>"]/.test(url)) return this.SANITIZED_URL;
    if (!/^https?:\/\//i.test(url)) {
      if (/^[^/?#]*:/.test(url)) return this.SANITIZED_URL;
      url = 'https://' + url.replace(/^\/\//, '');
    }
    try {
      const parsed = new URL(url);
      if (/^https?:\/\/[^/]/i.test(url) && !parsed.username && !parsed.password &&
          (parsed.protocol === 'http:' || parsed.protocol === 'https:')) return url;
    } catch (_) {}
    return this.SANITIZED_URL;
  }
}
Quill.register(WebLink, true);

let pendingLink = null;

// A single link can span several Delta operations (bold, size, color, ...).
// Only expand a caret. A non-empty selection always bounds the user's edit.
function linkAtCaret(index) {
  const [line, offset] = quilleditor.getLine(index);
  if (!line) return null;
  let start = index - offset;
  let link = null;
  for (const op of quilleditor.getContents(start, line.length()).ops) {
    const text = typeof op.insert === 'string';
    const length = text ? op.insert.length : 1;
    const url = text && op.attributes?.link;
    if (link && link.url !== url && start > index) return link;
    if (!url) link = null;
    else if (link?.url === url) link.length += length;
    else link = { index: start, length, url };
    start += length;
    if (start > index && !link) return null;
  }
  return link;
}

function beginLinkEdit() {
  if (!editorMode || !quilleditor.isEnabled() || pendingLink) return null;
  // Quill restores its last saved range if the toolbar took browser focus.
  const original = quilleditor.getSelection(true);
  if (!original) return null;
  const range = original.length ? original : linkAtCaret(original.index) || original;
  const { index, length } = range;
  const text = quilleditor.getText(index, length);
  const link = length && quilleditor.getFormat(index, length).link;
  const url = typeof link === 'string' ? link : null;
  pendingLink = { original, index, length, text };
  return JSON.stringify({ text, url });
}

function finishLinkEdit(text, url) {
  const edit = pendingLink;
  pendingLink = null;
  if (!edit || !editorMode || !quilleditor.isEnabled()) return;
  const { original, index, length } = edit;
  if (text == null || (url != null && WebLink.sanitize(url) === WebLink.SANITIZED_URL)) {
    quilleditor.setSelection(original.index, original.length, Quill.sources.SILENT);
    return;
  }

  const change = new Delta().retain(index);
  const keepText = url == null || text === edit.text;
  if (keepText) {
    // Preserve every other inline attribute. Leave media and line breaks alone.
    for (const op of quilleditor.getContents(index, length).ops) {
      if (typeof op.insert !== 'string') change.retain(1);
      else change.retain(op.insert.length, { link: url });
    }
  } else {
    change.delete(length).insert(text, { link: url });
  }

  quilleditor.history.cutoff();
  quilleditor.updateContents(change, Quill.sources.USER);
  quilleditor.history.cutoff();
  quilleditor.setSelection(index + (keepText ? length : text.length), 0, Quill.sources.SILENT);
  if (url) quilleditor.format('link', false, Quill.sources.SILENT);
}
''';
