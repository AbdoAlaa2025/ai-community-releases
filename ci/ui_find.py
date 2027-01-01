#!/usr/bin/env python3
"""بيلاقي مكان نص في شجرة uiautomator، أو بيطلع كود الإقران من الشاشة."""
import re, sys

xml = open(sys.argv[1], encoding="utf-8", errors="ignore").read()
want = sys.argv[2] if len(sys.argv) > 2 else ""
mode = sys.argv[3] if len(sys.argv) > 3 else "tap"

if mode == "code":
    m = re.search(r'text="(\d{3} \d{3})"', xml)
    print(m.group(1) if m else "")
    sys.exit(0 if m else 1)

for tag in re.finditer(r'<node\b[^>]*>', xml):
    t = re.search(r'text="([^"]*)"', tag.group(0))
    b = re.search(r'bounds="\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]"', tag.group(0))
    if not t or not b:
        continue
    if want and want in t.group(1):
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        sys.exit(0)
sys.exit(1)
