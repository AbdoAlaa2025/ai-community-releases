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
# كل اقتراح متقفل لازم يبقى له صف مصروف واحد بنفس الاسم والمبلغ والنوع.
# المقارنة بالاسم مش بالترتيب: الضغط المزدوج بيسجّل أكتر من اقتراح، وترتيب
# الصفوف في الجدولين مش واحد.
by_title = {r[0]: r for r in rows}
for m, cents, kind in done:
    cents = int(cents or 0)
    r = by_title.get(m)
    if r is None:
        bad("اقتراح «%s» اتقفل ومفيش له صف في المصروفات" % m)
        continue
    t, a, k, d = r
    if abs(float(a) - cents / 100.0) < 0.001: ok("مبلغ «%s» في المصروفات مطابق للاقتراح (%.2f)" % (m, cents / 100.0))
    else: bad("مبلغ «%s» في المصروفات %s والاقتراح %s" % (m, a, cents))
    if k == kind: ok("نوع «%s» اتنقل زي ما هو (%s)" % (m, k))
    else: bad("نوع «%s» في المصروفات %s والاقتراح %s" % (m, k, kind))

new = c.execute("SELECT count(*) FROM expense_suggestions WHERE status='new'").fetchone()[0]
print("still_new", new)
total = c.execute("SELECT count(*) FROM expense_suggestions").fetchone()[0]
if new == total - len(done): ok("الباقي مستني مراجعة (%d)" % new)
else: bad("عدد الاقتراحات المستنية %d من %d" % (new, total))
print("CONFIRM_RESULT", "PASS" if fail == 0 else "FAIL")
sys.exit(fail)
