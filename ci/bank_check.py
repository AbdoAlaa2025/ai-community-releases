#!/usr/bin/env python3
"""بيفحص قاعدة البيانات بعد إشعارات البنك ويطبع بالظبط إيه اللي اتخزن.

الشرط الأساسي: المبلغ · الاتجاه · اسم التاجر · آخر ٤ أرقام. مفيش نص إشعار كامل.
"""
import sqlite3, sys

path = sys.argv[1]
c = sqlite3.connect(path)
fail = 0

def ok(m):
    print("PASS ", m)

def bad(m):
    global fail
    print("::error::" + m)
    print("FAIL ", m)
    fail = 1

ver = c.execute("PRAGMA user_version").fetchone()[0]
print("user_version", ver)
ok("إصدار القاعدة ٩ (الاقتراحات + قروش المصروفات)") if ver >= 9 else bad("إصدار القاعدة %s مش ٩" % ver)

names = {r[0] for r in c.execute("SELECT name FROM sqlite_master WHERE type='table'")}
if "expense_suggestions" not in names:
    bad("جدول expense_suggestions مش موجود")
    print("BANK_DB_RESULT FAIL")
    sys.exit(1)

cols = [r[1] for r in c.execute("PRAGMA table_info(expense_suggestions)")]
print("columns", cols)
rows = c.execute(
    "SELECT id,amount_cents,kind,merchant,last4,source,at,status,fp FROM expense_suggestions ORDER BY id"
).fetchall()
print("rows", len(rows))
for r in rows:
    print("row", " | ".join("%s=%s" % (k, v) for k, v in zip(
        ["id", "amount_cents", "kind", "merchant", "last4", "source", "at", "status", "fp"], r)))

if len(rows) != 3:
    bad("عدد الصفوف %d، والمتوقع ٣ (مصروف إنجليزي + مصروف عربي + دخل، والتكرار والفولس اتجاهلوا)" % len(rows))

amounts = sorted(int(r[1]) for r in rows)
if amounts == [18550, 25000, 320000]:
    ok("المبالغ بالقروش صح: ٢٥٠٠٠ · ١٨٥٥٠ · ٣٢٠٠٠٠ (مفيش float، والأرقام العربي-هندي اتحولت)")
else:
    bad("المبالغ غلط (بالقروش): %s" % amounts)

kinds = sorted(r[2] for r in rows)
if kinds == ["expense", "expense", "income"]:
    ok("الاتجاه: صفين مصروف وصف دخل")
else:
    bad("الاتجاهات غلط: %s" % kinds)

last4 = sorted(r[4] for r in rows)
ok("آخر ٤ أرقام: %s" % last4) if last4 == ["1122", "4567", "9876"] else bad("آخر ٤ أرقام غلط: %s" % last4)

merch = [r[3] for r in rows]
print("merchants", merch)
if any("CARREFOUR" in (m or "") for m in merch):
    ok("اسم التاجر CARREFOUR اتقري")
else:
    bad("اسم التاجر ملقاش: %s" % merch)

if all(r[5] == "com.cib.eg.android" for r in rows):
    ok("المصدر حزمة البنك")
else:
    bad("المصدر غلط: %s" % [r[5] for r in rows])

if all(r[7] == "new" for r in rows):
    ok("الحالة new — مستنية مراجعة المستخدم")
else:
    bad("الحالة مش new: %s" % [r[7] for r in rows])

if any(int(r[1]) == 99900 for r in rows):
    bad("إشعار من حزمة مش بنك اتسجل — الفلتر مش شغال")
else:
    ok("إشعار الحزمة الغريبة (٩٩٩) ماتسجلش")

# مفيش نص إشعار كامل: مفيش خانة فيها جملة من الإشعار، وأطول خانة نصية قصيرة
leaks = []
for r in rows:
    for k, v in zip(["id", "amount_cents", "kind", "merchant", "last4", "source", "at", "status", "fp"], r):
        s = "" if v is None else str(v)
        if len(s) > 40:
            leaks.append((k, s[:60]))
        for frag in ("Purchase of", "using card", "بطاقة تنتهي", "EGP 250"):
            if frag in s:
                leaks.append((k, frag))
if leaks:
    bad("فيه نص إشعار متخزن: %s" % leaks)
else:
    ok("مفيش نص إشعار كامل متخزن — أطول خانة ٤٠ حرف أو أقل")

print("BANK_DB_RESULT", "PASS" if fail == 0 else "FAIL")
c.close()
sys.exit(fail)
