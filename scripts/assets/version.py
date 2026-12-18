#!/usr/bin/env python3
"""Cache-busting for the static site (docs/).

Every local reference to a file under css/, js/ or img/ gets ?v=<first 8 hex of its content hash>,
in the HTML pages and inside the JS/CSS files themselves (a JS file that loads another JS file, a CSS file
that points at an image). The version only changes when the file's bytes change, so browsers and Cloudflare
can keep these files for a long time and still pick up every edit at once.

Run: python3 scripts/assets/version.py        (rewrites in place, prints what changed)
     python3 scripts/assets/version.py --check (exit 1 if anything would change)
Only references written as a literal path (css/…, ./css/…, /css/…, ../img/… from a CSS file) are touched; paths built at runtime (img/courses/${slug}.webp) are left alone.
"""
import hashlib
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2] / 'docs'
EXTS = r'css|js|png|jpe?g|webp|svg|gif|ico|woff2?|json'
# (quote or paren or start) [optional ../ or ./ or /] (css|js|img)/ path.ext [?v=...]   — not preceded by a letter/slash (so not part of an external URL)
# ../ covers CSS url(../img/x.png) and pages one folder down (privacy-policy/index.html); both resolve to docs/<path>.
REF = re.compile(r'''(?<![\w/.:-])(\.\./|\.?/)?((?:css|js|img)/[\w./-]+?\.(?:%s))(\?v=[\w.-]*)?(?=["'\s)\\`>,])''' % EXTS)
SKIP_DIRS = {'floorplan', 'node_modules'}


def h(p: pathlib.Path) -> str:
    return hashlib.sha1(p.read_bytes()).hexdigest()[:8]


def rewrite(text: str, base: pathlib.Path, hashes: dict) -> str:
    def sub(m):
        lead, path, _old = m.group(1) or '', m.group(2), m.group(3)
        f = ROOT / path
        if not f.is_file():
            return m.group(0)
        v = hashes.get(path)
        if v is None:
            v = hashes[path] = h(f)
        return f'{lead}{path}?v={v}'
    return REF.sub(sub, text)


def main():
    check = '--check' in sys.argv
    files = [p for p in ROOT.rglob('*') if p.is_file() and not (set(p.relative_to(ROOT).parts) & SKIP_DIRS)]
    code = [p for p in files if p.suffix in ('.js', '.css')]
    pages = [p for p in files if p.suffix == '.html']
    changed = set()
    # JS/CSS can reference each other: rewrite until hashes are stable
    for _ in range(6):
        hashes = {}
        moved = False
        for p in code:
            t = p.read_text(encoding='utf-8', errors='surrogateescape')
            n = rewrite(t, p.parent, hashes)
            if n != t:
                moved = True
                changed.add(p)
                if not check:
                    p.write_text(n, encoding='utf-8', errors='surrogateescape')
                    hashes = {}          # this file's hash changed: recompute lazily
        if not moved or check:
            break
    hashes = {}
    for p in pages:
        t = p.read_text(encoding='utf-8', errors='surrogateescape')
        n = rewrite(t, p.parent, hashes)
        if n != t:
            changed.add(p)
            if not check:
                p.write_text(n, encoding='utf-8', errors='surrogateescape')
    for p in sorted(changed):
        print('versioned', p.relative_to(ROOT))
    print(f'{len(changed)} file(s) {"would change" if check else "updated"}')
    if check and changed:
        sys.exit(1)


if __name__ == '__main__':
    main()
