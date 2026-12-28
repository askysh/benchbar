// What the next release brings, for the front page: the changelog
// fragments in changelog.d/ (changelog.d/README.md says how they are
// written) and anything under "## Unreleased" in CHANGELOG.md, read at
// build time from the branch the site is built from (next-release).
// A release folds the fragments into CHANGELOG.md, so right after a
// release the list is empty and the front page leaves the section out.
//
// "For contributors" is left out: the front page is for people who use
// BenchBar. A bullet keeps its inline code and its issue numbers, which
// become links.
import { readdirSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';

// the build runs in site/ (as the docs loader's '../docs' assumes);
// import.meta.url would point into dist/ once the page is bundled
const ROOT = `${resolve(process.cwd(), '..')}/`;
const ISSUES = 'https://github.com/askysh/benchbar/issues/';
const SKIP = new Set(['For contributors']);
// the order of the release notes; a section not named here goes last
const ORDER = ['Mac app', 'Windows', 'Windows tray', 'benchbar.exe', 'Windows installer', 'Command line', 'Install', 'Linux and WSL', 'Sharing', 'Docs'];

// "### Section" then "- bullet" lines; a bullet continues on lines that
// start with a space
function parse(text, into) {
  let section = null;
  let bullet = null;
  const flush = () => {
    if (section && bullet) (into.get(section) ?? into.set(section, []).get(section)).push(bullet.trim());
    bullet = null;
  };
  for (const line of text.split('\n')) {
    const h = /^###\s+(.+?)\s*$/.exec(line);
    if (h) { flush(); section = h[1]; continue; }
    if (/^##?\s/.test(line)) { flush(); section = null; continue; }
    const b = /^-\s+(.*)$/.exec(line);
    if (b) { flush(); bullet = b[1]; continue; }
    if (bullet !== null && /^\s+\S/.test(line)) { bullet += ` ${line.trim()}`; continue; }
    flush();
  }
  flush();
}

// the markdown a bullet uses: `code`, [text](url) and (#123)
const escape = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
function toHtml(md) {
  return md
    .split(/(`[^`]+`)/)
    .map((part) => {
      if (part.startsWith('`') && part.endsWith('`') && part.length > 1) return `<code>${escape(part.slice(1, -1))}</code>`;
      return escape(part)
        .replace(/\[([^\]]+)\]\((https?:\/\/[^)\s]+)\)/g, '<a href="$2">$1</a>')
        .replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>')
        .replace(/#(\d+)\b/g, `<a href="${ISSUES}$1">#$1</a>`);
    })
    .join('');
}

export function upcoming() {
  const sections = new Map();
  const changelog = readFileSync(`${ROOT}CHANGELOG.md`, 'utf8');
  const unreleased = /^## Unreleased\s*$([\s\S]*?)(?=^## )/m.exec(changelog);
  if (unreleased) parse(unreleased[1], sections);
  let names = [];
  try {
    names = readdirSync(`${ROOT}changelog.d`).filter((n) => n.endsWith('.md') && n !== 'README.md').sort();
  } catch {
    // no folder: nothing waits for a release
  }
  for (const n of names) parse(readFileSync(`${ROOT}changelog.d/${n}`, 'utf8'), sections);
  const rank = (s) => (ORDER.includes(s) ? ORDER.indexOf(s) : ORDER.length);
  return [...sections]
    .filter(([name]) => !SKIP.has(name))
    .sort(([a], [b]) => rank(a) - rank(b))
    .map(([name, items]) => ({ name, items: items.map(toHtml) }));
}
