"""Where the screen tests find Chromium. On the Linux test machines that's the system
Chrome at /usr/bin/google-chrome; anywhere else (Tim's Mac) Playwright's own Chromium,
from `python3 -m playwright install chromium`. Usage: p.chromium.launch(**CHROME)"""
import os
CHROME = {'executable_path': '/usr/bin/google-chrome'} if os.path.exists('/usr/bin/google-chrome') else {}
