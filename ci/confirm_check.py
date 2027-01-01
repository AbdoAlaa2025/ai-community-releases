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
if rows:
    t, a, k, d = rows[0]
    if abs(float(a) - 185.5) < 0.001: ok("المبلغ في المصروفات ١٨٥٫٥٠")
    else: bad("المبلغ في المصروفات %s" % a)
    if k == "expense": ok("النوع مصروف")
    else: bad("النوع %s" % k)
    if t == "TALABAT": ok("اسم التاجر اتنقل للمصروف")
    else: bad("العنوان في المصروفات %s" % t)

st = c.execute("SELECT status FROM expense_suggestions WHERE merchant='TALABAT'").fetchone()
print("suggestion_status", st[0] if st else None)
if st and st[0] == "done": ok("الاقتراح اتقفل (done)")
else: bad("الاقتراح لسه مش متقفل: %s" % (st[0] if st else "مش موجود"))
new = c.execute("SELECT count(*) FROM expense_suggestions WHERE status='new'").fetchone()[0]
print("still_new", new)
if new == 1: ok("اقتراح واحد لسه مستني مراجعة")
else: bad("عدد الاقتراحات المستنية %d" % new)
print("CONFIRM_RESULT", "PASS" if fail == 0 else "FAIL")
sys.exit(fail)
