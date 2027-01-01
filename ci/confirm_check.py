#!/usr/bin/env python3
"""بعد الضغط على «سجّله مصروف»: صف واحد في المصروفات، والاقتراح اتقفل، ومفيش تكرار."""
import sqlite3, sys
c = sqlite3.connect(sys.argv[1]); fail = 0
def ok(m): print("PASS ", m)
def bad(m):
    global fail; fail = 1; print("::error::" + m); print("FAIL ", m)

rows = c.execute("SELECT title,amount,kind,day FROM expenses ORDER BY id").fetchall()
print("expenses_rows", len(rows))
for r in rows: print("expense", " | ".join(str(x) for x in r))
# ضغطتين على نفس الاقتراح = صف واحد بس
if len(rows) == 1: ok("صف واحد في المصروفات (الضغط المزدوج ماعملش صفين)")
else: bad("عدد صفوف المصروفات %d، والمتوقع ١" % len(rows))
done = c.execute(
    "SELECT merchant,amount_cents,kind FROM expense_suggestions WHERE status='done'").fetchall()
print("done_suggestions", done)
if len(done) == 1:
    ok("اقتراح واحد اتقفل")
else:
    bad("عدد الاقتراحات المتقفلة %d، والمتوقع ١" % len(done))
if rows and len(done) == 1:
    t, a, k, d = rows[0]
    m, cents, kind = done[0]
    if abs(float(a) - cents / 100.0) < 0.001: ok("المبلغ في المصروفات مطابق للاقتراح (%.2f)" % (cents / 100.0))
    else: bad("المبلغ في المصروفات %s والاقتراح %s" % (a, cents))
    if k == kind: ok("النوع اتنقل زي ما هو (%s)" % k)
    else: bad("النوع في المصروفات %s والاقتراح %s" % (k, kind))
    if t == m: ok("اسم التاجر اتنقل للمصروف (%s)" % t)
    else: bad("العنوان في المصروفات %s والاقتراح %s" % (t, m))

new = c.execute("SELECT count(*) FROM expense_suggestions WHERE status='new'").fetchone()[0]
print("still_new", new)
if new == 2: ok("اقتراحين لسه مستنيين مراجعة")
else: bad("عدد الاقتراحات المستنية %d" % new)
print("CONFIRM_RESULT", "PASS" if fail == 0 else "FAIL")
sys.exit(fail)
