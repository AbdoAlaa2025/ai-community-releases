#!/usr/bin/env python3
"""حارس التوقيع: يقرا خرج apksigner ويتأكد من v2 وv3 والبصمة. أي حاجة غايبة = فشل.

fail-closed: لو الصيغة مش مفهومة أو البصمة مش مقروءة، بنرفض — مش بنعدّي بتحذير.
"""
import re, sys

text = sys.stdin.read()
want = sys.argv[1].strip().lower() if len(sys.argv) > 1 else ""

def scheme(n):
    m = re.search(r"Verified using v%d scheme[^:]*:\s*(true|false)" % n, text, re.I)
    return None if not m else (m.group(1).lower() == "true")

def digest():
    m = re.search(r"certificate SHA-256 digest:\s*([0-9a-fA-F]{64})", text)
    return m.group(1).lower() if m else ""

v2, v3, dg = scheme(2), scheme(3), digest()
print("SIG-v2:", {True: "true", False: "false", None: "غير مقروء"}[v2])
print("SIG-v3:", {True: "true", False: "false", None: "غير مقروء"}[v3])
print("SIG-SHA256:", dg or "غير مقروء")
print("SIG-EXPECTED:", want or "غير محدد")

bad = []
if v2 is not True:
    bad.append("v2 مش متأكد")
if v3 is not True:
    bad.append("v3 مش متأكد")
if not dg:
    bad.append("البصمة مش مقروءة")
elif not want:
    bad.append("البصمة المتوقعة مش محددة")
elif dg != want:
    bad.append("البصمة مختلفة")

if bad:
    print("SIG-RESULT: FAIL — " + " · ".join(bad))
    sys.exit(1)
print("SIG-RESULT: PASS")
