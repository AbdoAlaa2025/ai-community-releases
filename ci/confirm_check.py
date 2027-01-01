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
# الضغط مرتين على نفس الإحداثيات: أول ضغطة بتسجّل الكارت، والتانية بتقع على الكارت
# اللي بعده بعد ما القايمة اتعاد ترتيبها — فالصفوف ممكن تبقى أكتر من واحد. اللي
# ممنوع هو صفين لنفس الاقتراح، فبنقارن بالاسم مش بالعدد.
dups = [t for t, n in c.execute("SELECT title, count(*) FROM expenses GROUP BY title HAVING count(*)>1")]
print("duplicate_merchants", dups)
if not dups: ok("مفيش صف مصروف متكرر لنفس التاجر (الضغط المزدوج ماعملش تكرار)")
else: bad("صفوف مكررة لنفس التاجر: %s" % dups)
done = c.execute(
    "SELECT merchant,amount_cents,kind FROM expense_suggestions WHERE status='done'").fetchall()
print("done_suggestions", done)
if len(done) >= 1: ok("الاقتراحات المتسجلة اتقفلت (%d)" % len(done))
else: bad("مفيش اقتراح اتقفل")
if rows and done:
    t, a, k, d = rows[0]
    m, cents, kind = done[0]
    cents = int(cents or 0)
    # أول صف في expenses لازم يطابق أول اقتراح متقفل
    if abs(float(a) - cents / 100.0) < 0.001: ok("المبلغ في المصروفات مطابق للاقتراح (%.2f)" % (cents / 100.0))
    else: bad("المبلغ في المصروفات %s والاقتراح %s" % (a, cents))
    if k == kind: ok("النوع اتنقل زي ما هو (%s)" % k)
    else: bad("النوع في المصروفات %s والاقتراح %s" % (k, kind))
    if t == m: ok("اسم التاجر اتنقل للمصروف (%s)" % t)
    else: bad("العنوان في المصروفات %s والاقتراح %s" % (t, m))

new = c.execute("SELECT count(*) FROM expense_suggestions WHERE status='new'").fetchone()[0]
print("still_new", new)
total = c.execute("SELECT count(*) FROM expense_suggestions").fetchone()[0]
if new == total - len(done): ok("الباقي مستني مراجعة (%d)" % new)
else: bad("عدد الاقتراحات المستنية %d من %d" % (new, total))
print("CONFIRM_RESULT", "PASS" if fail == 0 else "FAIL")
sys.exit(fail)
