"""Fails while any email's words are placeholders: a file under supabase/functions/ that says EMAIL WORDS NOT FINAL
(deploy_functions.py's NOT_FINAL, which refuses to deploy one). Run before the emails function is deployed.

  python3 tools/email_words_check.py       before a deploy: fails while any are marked
  python3 tools/email_words_check.py pr    as check.sh runs it: fails only on a pull request into main (GitHub's pr-check),
                                           and says what's marked anywhere else
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from deploy_functions import NOT_FINAL
root = os.path.join(os.path.dirname(HERE), 'supabase', 'functions')
errors = []
for folder, _, names in os.walk(root):
    for n in sorted(names):
        path = os.path.join(folder, n)
        with open(path, encoding='utf-8', errors='replace') as f:
            errors += [f'{os.path.relpath(path, root)}:{i} says {NOT_FINAL}' for i, line in enumerate(f, 1) if NOT_FINAL in line]
if errors and sys.argv[1:] == ['pr'] and os.environ.get('GITHUB_BASE_REF') != 'main':
    print('not on a pull request, so only said:', errors)
    errors = []
print('errors:', errors)
sys.exit(1 if errors else 0)
