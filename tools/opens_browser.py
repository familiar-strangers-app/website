"""The one rule for "this check opens a browser or needs the server" (working-notes 16), used by tools/check.sh (quick
leaves these out) and its test, tools/check_quick_check.py.

  python3 tools/opens_browser.py <file>...   prints, one per line, the files that need the browser

A file needs the browser when its code imports chrome.py (`import chrome`, `import os, chrome`, `from chrome import x`:
that is where the server's address comes from) or names sync_playwright. Read from the code itself, not its text, so
a comment, a string, `import chromedriver` or `import chrome_helper` doesn't count. A file that is missing or can't be read
as Python is not printed: quick runs it, and it fails there, loudly. One Python start for every file."""
import ast, sys


def opens_browser(text):
    try:
        tree = ast.parse(text)
    except (SyntaxError, ValueError):
        return False
    for node in ast.walk(tree):
        if isinstance(node, ast.Import) and any(a.name == 'chrome' or a.name.startswith('chrome.') for a in node.names):
            return True
        if isinstance(node, ast.ImportFrom) and node.level == 0 and node.module == 'chrome':
            return True
        if isinstance(node, (ast.Import, ast.ImportFrom)) and any(a.name == 'sync_playwright' for a in node.names):
            return True
        if isinstance(node, ast.Name) and node.id == 'sync_playwright':
            return True
        if isinstance(node, ast.Attribute) and node.attr == 'sync_playwright':
            return True
    return False


if __name__ == '__main__':
    for f in sys.argv[1:]:
        try:
            with open(f, encoding='utf-8', errors='replace') as fh: text = fh.read()
        except OSError:
            continue   # a missing file: quick runs it, and it fails there
        if opens_browser(text): print(f)
