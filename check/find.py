# find.py u.xml LABEL -> "x y" of the lowest thing on screen whose words start
# with LABEL; find.py u.xml --texts -> every word on screen, one line.
import re, sys
xml = open(sys.argv[1], encoding='utf-8', errors='replace').read()
nodes = []
for m in re.finditer(r'<node [^>]*>', xml):
    n = m.group(0)
    def a(k):
        r = re.search(k + r'="([^"]*)"', n)
        return r.group(1) if r else ''
    words = a('content-desc') or a('text')
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    if words and b:
        nodes.append((words.replace('&#10;', ' / '), [int(x) for x in b.groups()]))
if sys.argv[2] == '--texts':
    print(' | '.join(w for w, _ in nodes)[:3000])
else:
    hit = [(w, b) for w, b in nodes if w.startswith(sys.argv[2])]
    if hit:
        w, b = max(hit, key=lambda x: x[1][1])
        print((b[0] + b[2]) // 2, (b[1] + b[3]) // 2)
