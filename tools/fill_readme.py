"""Puts the current results table into README.md (between the results markers)."""
import subprocess, re
t = subprocess.run(['python3', 'tools/results_table.py'], capture_output=True, text=True).stdout.strip()
s = open('README.md').read()
if 'RESULTS_TABLE' in s:
    s = s.replace('RESULTS_TABLE', '<!-- results:start -->\n<!-- results:end -->')
s = re.sub(r'<!-- results:start -->.*?<!-- results:end -->', '<!-- results:start -->\n' + t + '\n<!-- results:end -->', s, flags=re.S)
open('README.md', 'w').write(s)
print(t)
