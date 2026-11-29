const PREFIX = 'planerharmony://schedule/preview?text=';
const LIMIT = 1024;

export function taskPreviewLink(text: string): string {
  if (!text.trim() || text.length > LIMIT) return '';
  return PREFIX + encodeURIComponent(text);
}

export function taskPreviewText(uri: string): string {
  if (!uri.startsWith(PREFIX) || uri.length > PREFIX.length + LIMIT * 12) return '';
  try {
    const text = decodeURIComponent(uri.slice(PREFIX.length));
    return text.trim() && text.length <= LIMIT ? text : '';
  } catch (_) { return ''; }
}
