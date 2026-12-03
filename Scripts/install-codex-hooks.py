#!/usr/bin/env python3
"""Register the installed app's approval and blocking-question helper with Codex."""
import argparse
import json
import os
from pathlib import Path
import shlex
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('app', type=Path, help='path to the installed Trackpad Notify.app')
args = parser.parse_args()
helper = args.app.resolve() / 'Contents/Helpers/CodexHook'
if not os.access(helper, os.X_OK):
    parser.error(f'Missing installed hook helper: {helper}')

config = Path(os.environ.get('CODEX_HOME') or Path.home() / '.codex') / 'hooks.json'
config.parent.mkdir(parents=True, exist_ok=True)
data = json.loads(config.read_text()) if config.exists() else {}
hooks = data.setdefault('hooks', {})
command = {'type': 'command', 'command': shlex.quote(str(helper))}
for event in ('PermissionRequest', 'PreToolUse', 'PostToolUse'):
    group = {'hooks': [command]}
    if event != 'PermissionRequest':
        group['matcher'] = '^(functions\\.)?request_user_input$'
    entries = hooks.setdefault(event, [])
    if group not in entries:
        entries.append(group)
with tempfile.NamedTemporaryFile(mode='w', dir=config.parent, delete=False) as output:
    json.dump(data, output, indent=2)
    output.write('\n')
os.replace(output.name, config)
print('Review the Trackpad Notify hooks in ChatGPT Settings → Hooks.')
