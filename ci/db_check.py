import sqlite3, sys

path = sys.argv[1]
mode = sys.argv[2]
c = sqlite3.connect(path)

if mode == "insert":
    ver = c.execute("PRAGMA user_version").fetchone()[0]
    cols = [r[1] for r in c.execute("PRAGMA table_info(tasks)")]
    print("user_version_before", ver)
    print("cols_before", cols)
    for i in range(1, 6):
        # UpgradeTest2 بموعد بكرة — عشان مسار التكرار يبقى قابل للاختبار
        due = int((__import__("time").time() + 86400) * 1000) if i == 2 else 0
        c.execute(
            "INSERT INTO tasks (title,notes,due,priority,status,category,parent) VALUES (?,?,?,?,?,?,?)",
            ("UpgradeTest%d" % i, "", due, "medium", "new", "", ""),
        )
    # مصروفات بمبالغ فيها قروش: بعد الترقية لازم amount_cents يطابق النص صف ورا صف
    for title, amount, kind in (
        ("LegacyPlain", "250", "expense"),
        ("LegacyCents", "185.50", "expense"),
        ("LegacyOdd", "12.75", "expense"),
        ("LegacyIncome", "1500.25", "income"),
    ):
        c.execute(
            "INSERT INTO expenses (title,amount,kind,day,category,created) VALUES (?,?,?,?,?,?)",
            (title, amount, kind, "2020-01-01", "", 0),
        )
    c.commit()
    print("expenses_after_insert", c.execute("SELECT count(*) FROM expenses").fetchone()[0])
    print("tasks_after_insert", c.execute("SELECT count(*) FROM tasks").fetchone()[0])
    c.close()
    sys.exit(0)

if mode == "check":
    ver = c.execute("PRAGMA user_version").fetchone()[0]
    cols = [r[1] for r in c.execute("PRAGMA table_info(tasks)")]
    total = c.execute("SELECT count(*) FROM tasks").fetchone()[0]
    kept = c.execute("SELECT count(*) FROM tasks WHERE title LIKE 'UpgradeTest%'").fetchone()[0]
    print("user_version_after", ver)
    print("cols_after", cols)
    print("tasks_total", total)
    print("upgrade_test_rows_kept", kept)
    # فحص الـschema الجديدة (مزامنة البيت، v6): جداول إضافية وأعمدة إضافية،
    # والصفوف القديمة زي ما هي.
    names = {r[0] for r in c.execute("SELECT name FROM sqlite_master WHERE type='table'")}
    need_tables = {"sync_peers", "sync_meta", "sync_tombstones"}
    missing_tables = sorted(need_tables - names)
    need_cols = {}
    for t in ("tasks", "shopping_lists", "shopping_items", "family"):
        cs = {r[1] for r in c.execute("PRAGMA table_info(%s)" % t)}
        missing = [x for x in ("updated_ms", "updated_by", "sync_uid") if x not in cs]
        if missing:
            need_cols[t] = missing
    # ميزة ٢: جدول الاقتراحات بيتعمل فاضي وقت الترقية. v7 ماكانش فيه الجدول
    # أصلًا، فمفيش صف قديم بـfp فاضي يقدر يعطّل دمج أو يعمل تكرار.
    sug_cols = {r[1] for r in c.execute("PRAGMA table_info(expense_suggestions)")}
    sug_n = c.execute("SELECT count(*) FROM expense_suggestions").fetchone()[0]
    print("suggestions_cols", sorted(sug_cols))
    print("suggestions_rows_after_upgrade", sug_n)
    sug_ok = {"fp", "amount_cents", "status"} <= sug_cols and sug_n == 0
    print("SUGGESTIONS_SCHEMA", "PASS" if sug_ok else "FAIL")

    # v9: قروش المصروفات. المقارنة صف ورا صف — مش مجموع واحد بيخبي فروق متعاكسة.
    exp_cols = {r[1] for r in c.execute("PRAGMA table_info(expenses)")}
    print("expenses_has_amount_cents", "amount_cents" in exp_cols)
    bad_rows = []
    for rid, amount, cents in c.execute("SELECT id, amount, amount_cents FROM expenses"):
        want = round(float(amount) * 100)
        got = int(cents or 0)
        if want != got:
            bad_rows.append((rid, amount, got, want))
    total_exp = c.execute("SELECT count(*) FROM expenses").fetchone()[0]
    print("expenses_rows", total_exp, "cents_mismatch", bad_rows)
    cents_ok = ("amount_cents" in exp_cols) and not bad_rows and total_exp >= 4
    print("CENTS_BACKFILL", "PASS" if cents_ok else "FAIL")

    # صف اقتراح قديم بـfp فاضي: لازم مايمنعش اقتراح جديد ولا يتعامل معاملة مكرر
    c.execute(
        "INSERT INTO expense_suggestions (amount_cents,kind,merchant,last4,source,at,status,fp,created)"
        " VALUES (25000,'expense','LEGACY','4567','com.cib.eg.android',0,'new','',0)"
    )
    c.commit()
    legacy = c.execute("SELECT count(*) FROM expense_suggestions WHERE fp=''").fetchone()[0]
    same = c.execute(
        "SELECT count(*) FROM expense_suggestions WHERE fp=? AND at>=?",
        ("expense|250.00|4567", 0),
    ).fetchone()[0]
    print("legacy_empty_fp_rows", legacy, "dedupe_matches_for_real_fp", same)
    fp_ok = legacy == 1 and same == 0
    print("LEGACY_FP", "PASS" if fp_ok else "FAIL")

    print("schema_tables_missing", missing_tables)
    print("schema_columns_missing", need_cols)
    ok = (ver >= 9 and "repeat" in cols and "updated_ms" in cols and "updated_by" in cols
          and kept >= 5 and not missing_tables and not need_cols and sug_ok
          and cents_ok and fp_ok)
    print("UPGRADE_RESULT", "PASS" if ok else "FAIL")
    c.close()
    sys.exit(0 if ok else 1)


if mode == "recurring":
    rows = c.execute("SELECT title,status,repeat,due FROM tasks WHERE title LIKE 'UpgradeTest%' ORDER BY id").fetchall()
    for r in rows:
        print("row", r)
    done = c.execute("SELECT count(*) FROM tasks WHERE title='UpgradeTest2' AND status='done'").fetchone()[0]
    fresh = c.execute("SELECT count(*) FROM tasks WHERE title='UpgradeTest2' AND status='new' AND repeat='daily'").fetchone()[0]
    print("recurring_done_row", done, "recurring_next_row", fresh)
    print("RECUR_RESULT", "PASS" if done >= 1 and fresh >= 1 else "FAIL")
    c.close()
    sys.exit(0 if done >= 1 and fresh >= 1 else 1)

print("unknown mode", mode)
sys.exit(2)
