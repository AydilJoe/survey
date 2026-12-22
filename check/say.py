# Prints small pictures into the job log as base64.
import base64, os, sys
d = sys.argv[1]
for f in sorted(os.listdir(d)):
    b = base64.b64encode(open(os.path.join(d, f), 'rb').read()).decode()
    print(f'@@BEGIN {f} {len(b)}')
    for i in range(0, len(b), 3000): print('@@' + b[i:i+3000])
    print(f'@@END {f}')
# suite 2
