#!/usr/bin/env python3
"""كل رقم في الواجهة لازم يكون لاتيني (1 2 3) — مش عربي-هندي (١ ٢ ٣).

قرار المستخدم (/memory/knowledge/preferences/app-design.md): سُئل «1 2 3 ولا ١ ٢ ٣؟»
ورد «1»، وأكّد بعدها «تمام — لاتيني (1 2 3) في كل التطبيقات، ومن دلوقتي قاعدة ثابتة».

الفحص بيقرا dumps شاشات uiautomator وبيعدّ الأرقام العربي-هندي في كل نص ظاهر.
أي رقم عربي-هندي = FAIL، مع اسم الشاشة والنص اللي فيه.
"""
import re, sys, glob

AR = "\u0660\u0661\u0662\u0663\u0664\u0665\u0666\u0667\u0668\u0669"
FA = "\u06F0\u06F1\u06F2\u06F3\u06F4\u06F5\u06F6\u06F7\u06F8\u06F9"

paths = sys.argv[1:]
if not paths:
    paths = sorted(glob.glob("nav_*.xml"))
bad = []
checked = 0
for p in paths:
    try:
        x = open(p, encoding="utf-8", errors="ignore").read()
    except Exception:
        continue
    checked += 1
    for m in re.finditer(r'text="([^"]*)"', x):
        t = m.group(1)
        if any(c in AR or c in FA for c in t):
            bad.append((p, t))

print("screens_checked", checked)
if not checked:
    print("DIGITS_RESULT FAIL — مفيش dumps اتقرأت، يعني الفحص ماحصلش")
    sys.exit(1)
for p, t in bad[:15]:
    print("arabic_digit", p, "|", t[:80])
if bad:
    print("DIGITS_RESULT FAIL — %d نص فيه أرقام عربي-هندي" % len(bad))
    sys.exit(1)
print("DIGITS_RESULT PASS — كل الأرقام لاتينية في %d شاشة" % checked)
