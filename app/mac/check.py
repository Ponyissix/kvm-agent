"""Stops the build for `var a: () -> Bool = { x }, b: () -> Bool = { y }`: Swift 6.4.4 gives both of them { x }, without a word. One var for each, then it is right."""
import re, sys
def parts(t, i):
    """The pieces between the commas of one declaration, from i to the end of it."""
    out, b, d, q = [], i, 0, False
    while i < len(t):
        c = t[i]
        if q:
            if c == '\\': i += 1; d += 0
            elif c == '"': q = False
        elif c == '"': q = True
        elif c in '([{': d += 1
        elif c in ')]}':
            d -= 1
            if d < 0: break
        elif d == 0 and c in ';\n': break
        elif d == 0 and c == ',': out.append(t[b:i]); b = i + 1
        i += 1
    return out + [t[b:i]]
bad = 0
for f in sys.argv[1:]:
    t = open(f, encoding='utf8').read()
    for m in re.finditer(r'\bvar |\bstatic let ', t):
        seen = {}
        for p in parts(t, m.end()):
            g = re.match(r'\s*(\w+)\s*(?::(.*?))?\s*=\s*(\{.*\})\s*$', p, re.S)
            if not g: continue
            kind = re.sub(r'\s', '', g[2] or ''); body = re.sub(r'\s', '', g[3])
            if seen.setdefault(kind, body) != body: bad += 1; print(f"{f}:{t.count(chr(10), 0, m.start()) + 1}: error: {g[1]} would get the closure of another one on this line; give it a var of its own")
sys.exit(bad > 0)
