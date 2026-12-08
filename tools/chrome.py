"""Where the screen tests find Chromium. On the Linux test machines that's the system
Chrome at /usr/bin/google-chrome; anywhere else (Tim's Mac) Playwright's own Chromium,
from `python3 -m playwright install chromium`. Usage: p.chromium.launch(**CHROME)"""
import os
# The local test server's port: FS_TEST_PORT if set (so parallel worktrees each test
# their own files), else 8791. check.sh starts the server on the same port.
PORT = os.environ.get('FS_TEST_PORT') or '8791'
BASE = 'http://localhost:' + PORT
CHROME = {'executable_path': '/usr/bin/google-chrome'} if os.path.exists('/usr/bin/google-chrome') else {}
