#!/usr/bin/env bash
# اختبار المزامنة بين جهازين فعليين: محاكيين اتنين على نفس الـrunner.
# جهاز B بيعمل كود إقران، وجهاز A بيتصل بيه بعنوانه (10.0.2.2 + منفذ مُمرَّر)،
# وبعدين A بيعمل مهمة وبيزامن، ولازم المهمة تظهر في قاعدة B.
set -uo pipefail
PKG=com.aladdinadv.aicommunity
A=emulator-5554
B=emulator-5556
PORT=47821
SDK="${ANDROID_HOME:-$ANDROID_SDK_ROOT}"

say() { echo "SYNC-E2E: $*"; }
bad() { echo "SYNC-E2E: FAIL $*"; exit 1; }

dump() { adb -s "$1" shell uiautomator dump /sdcard/d.xml >/dev/null 2>&1; adb -s "$1" pull /sdcard/d.xml "$2" >/dev/null 2>&1; }

# الشاشة أطول من الشاشة: الأزرار اللي تحت (إضافة بعنوان · زامن دلوقتي) مش موجودة في
# الشجرة غير لما تتزحزح في المدى، فبنزوّم لتحت لحد ما نلاقيها بدل ما نقول «مش موجود».
tap_text() {
  local s=$1 t=$2 f="/tmp/tap.xml" xy i
  for i in 1 2 3 4 5; do
    dump "$s" "$f"
    xy=$(python3 ci/ui_find.py "$f" "$t" tap 2>/dev/null) || xy=""
    if [ -n "$xy" ]; then adb -s "$s" shell input tap $xy; return 0; fi
    # الأبعاد بتتقرا من الجهاز: كتابة ١٠٨٠×٢٤٠٠ ثابتة كانت بتزحزح بره الشاشة
    # (شاشة المحاكي هنا ٣٢٠×٦٤٠) فالزحزحة مكانتش بتعمل حاجة والأزرار تحت ماتوصلناش.
    local sz w h
    sz=$(adb -s "$s" shell wm size | tr -d '\r' | grep -o '[0-9]*x[0-9]*' | head -1)
    w=${sz%x*}; h=${sz#*x}
    adb -s "$s" shell input swipe $((w / 2)) $((h * 8 / 10)) $((w / 2)) $((h * 25 / 100)) 400 >/dev/null 2>&1
    sleep 2
  done
  return 1
}

wait_text() {
  local s=$1 t=$2 n=${3:-15} i
  for i in $(seq 1 "$n"); do
    dump "$s" /tmp/w.xml
    grep -q "text=\"$t\"" /tmp/w.xml 2>/dev/null && return 0
    sleep 2
  done
  return 1
}

shot() { adb -s "$1" shell screencap -p "/sdcard/$2.png" >/dev/null 2>&1; adb -s "$1" pull "/sdcard/$2.png" "$2.png" >/dev/null 2>&1; echo "shot $2"; }

# القاعدة بتتقرا بالروت (صور google_apis بتسمح) — عشان الدليل يبقى من القاعدة نفسها.
pull_db() {
  adb -s "$1" root >/dev/null 2>&1
  sleep 2
  adb -s "$1" wait-for-device
  adb -s "$1" pull "/data/data/$PKG/databases/aic_main.db" "$2" >/dev/null 2>&1
  # القاعدة في وضع WAL: الكتابات الأخيرة بتفضل في -wal لحد الـcheckpoint، وسحب
  # الملف لوحده بيقرا نسخة قديمة (ده اللي خلّى عدّاد المحاولات يبان ٢ بدل ٦).
  adb -s "$1" pull "/data/data/$PKG/databases/aic_main.db-wal" "$2-wal" >/dev/null 2>&1 || true
  adb -s "$1" pull "/data/data/$PKG/databases/aic_main.db-shm" "$2-shm" >/dev/null 2>&1 || true
  [ -s "$2" ] || return 1
  return 0
}

boot() {
  # wait-for-device من غير timeout بيعلّق للأبد لو المحاكي ماسجلش عند adb —
  # ده اللي خلّى رن كامل يقعد ٢٥ دقيقة من غير ما يقول حاجة.
  local s=$1 i st
  if ! timeout 150 adb -s "$s" wait-for-device >/dev/null 2>&1; then
    echo "boot[$s]: wait-for-device مارجعش"; adb devices; return 1
  fi
  for i in $(seq 1 100); do
    st=$(adb -s "$s" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')
    [ "$st" = "1" ] && { echo "boot[$s]: خلص في $((i * 3)) ثانية"; return 0; }
    if [ $((i % 10)) -eq 0 ]; then echo "boot[$s]: $((i * 3))s st=$st"; adb devices; fi
    sleep 3
  done
  echo "boot[$s]: ماخلصش"; adb devices; return 1
}

echo "== 0) adb"
adb start-server >/dev/null 2>&1 || true
adb devices
echo "== 1) المحاكي التاني"
# المحاكي الأول بيجي من أكشن android-emulator-runner (هو اللي بيعمل AVD و adb سليمين).
# إحنا بنقلع التاني بإيدينا على منفذ تاني، وبنستخدم نفس الـAVD بـ-read-only.
A=$(adb devices | awk '/^emulator-[0-9]+[[:space:]]+device/{print $1; exit}')
[ -n "$A" ] || { adb devices; bad "مفيش محاكي شغال من الأكشن"; }
say "المحاكي الأول: $A"
AVD_NAME=$("$SDK/emulator/emulator" -list-avds 2>/dev/null | head -1)
[ -n "$AVD_NAME" ] || bad "مفيش AVD جاهز"
say "الـAVD بتاع الأكشن: $AVD_NAME"
# مينفعش نعمل إقلاع تاني على نفس الـAVD: المحاكي الأول ماسك قفل الكتابة،
# والـ-read-only مارضيش (Another emulator instance is running). فبنعمل AVD تاني
# من نفس صورة النظام — إنشاؤه ثواني ومحتاجش إقلاع.
SYSDIR=$(grep -m1 '^image.sysdir.1=' "$HOME/.android/avd/$AVD_NAME.avd/config.ini" 2>/dev/null | cut -d= -f2)
[ -n "$SYSDIR" ] || bad "مش لاقي صورة النظام في config.ini"
IMG=$(echo "${SYSDIR%/}" | tr '/' ';')
say "صورة النظام: $IMG"
AVD2=b2
if ! "$SDK/emulator/emulator" -list-avds 2>/dev/null | grep -qx "$AVD2"; then
  echo no | "$SDK/cmdline-tools/latest/bin/avdmanager" create avd -n $AVD2 -k "$IMG" --force 2>&1 | tail -3
fi
"$SDK/emulator/emulator" -list-avds
[ -f "$HOME/.android/avd/$AVD2.ini" ] || bad "الـAVD التاني ماتعملش"
"$SDK/emulator/emulator" -avd "$AVD2" -port 5556 -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect -netdelay none -netspeed full >emuB.log 2>&1 &
EMU_B_PID=$!
sleep 10
if ! kill -0 "$EMU_B_PID" 2>/dev/null; then echo "--- emuB.log"; tail -20 emuB.log; bad "المحاكي التاني مات فورًا"; fi
B=emulator-5556
boot $B || { echo "--- emuB.log"; tail -30 emuB.log; adb devices; bad "المحاكي التاني ماقلعش"; }
say "المحاكي التاني قلع: $B"
for s in $A $B; do
  adb -s "$s" shell settings put global window_animation_scale 0 >/dev/null 2>&1
  adb -s "$s" shell settings put global transition_animation_scale 0 >/dev/null 2>&1
  adb -s "$s" shell settings put global animator_duration_scale 0 >/dev/null 2>&1
  # شاشة المحاكي الافتراضية ٣٢٠×٦٤٠ — أصغر من أي موبايل حقيقي، واللقطات كانت
  # بتطلع نص متقطّع. بنكبّرها لعرض قريب من موبايل المستخدم (720×1604) قبل أي لقطة.
  adb -s "$s" shell wm size 720x1604 >/dev/null 2>&1
  adb -s "$s" shell wm density 320 >/dev/null 2>&1
  sleep 3
  say "$s: $(adb -s "$s" shell wm size | tr -d '\r')"
done

echo "== 2) تثبيت التطبيق على الاتنين"
adb -s $A install -r app.apk >/tmp/instA.txt 2>&1 || bad "التثبيت فشل على A: $(tail -2 /tmp/instA.txt)"
adb -s $B install -r app.apk >/tmp/instB.txt 2>&1 || bad "التثبيت فشل على B: $(tail -2 /tmp/instB.txt)"
say "اتثبت على الاتنين"

echo "== 3) B بيعمل كود إقران"
adb -s $B shell am start -n "$PKG/.MainActivity" --es screen homesync >/dev/null 2>&1
sleep 8
tap_text $B "مش دلوقتي" || true
sleep 2
tap_text $B "اعمل كود إقران" || bad "زرار «اعمل كود إقران» مش موجود على B"
sleep 4
shot $B sync_b_pairing
dump $B /tmp/bcode.xml
CODE=$(python3 ci/ui_find.py /tmp/bcode.xml "" code 2>/dev/null) || CODE=""
[ -n "$CODE" ] || bad "الكود مش ظاهر على شاشة B"
say "الكود على B: $CODE"

echo "== 4) تمرير منفذ B على المضيف"
adb -s $B forward tcp:$PORT tcp:$PORT >/dev/null 2>&1 || bad "التمرير فشل"
say "forward tcp:$PORT → $B"

echo "== 5) A يدوّر على B لوحده على الشبكة (اكتشاف mDNS، من غير أي عنوان متكتب)"
adb -s $A shell am force-stop "$PKG" >/dev/null 2>&1; sleep 2
adb -s $A shell am start -n "$PKG/.MainActivity" --es screen homesync >/dev/null 2>&1
sleep 8
tap_text $A "مش دلوقتي" || true
sleep 2
dump $A /tmp/a_self.xml
SELF=$(grep -o 'text="الجهاز ده: [^"]*"' /tmp/a_self.xml | head -1 | sed 's/text="الجهاز ده: //; s/"$//')
say "اسم الجهاز على A: ${SELF:-مش ظاهر}"
tap_text $A "دوّر تاني" || bad "زرار «دوّر تاني» مش موجود"
sleep 12
dump $A /tmp/a_disc.xml
grep -o 'text="AICommunity-[^"]*"' /tmp/a_disc.xml | sed 's/text="//; s/"$//' | sort -u > /tmp/disc.txt
say "الأجهزة اللي شافها A: $(tr '\n' ' ' < /tmp/disc.txt)"
OTHER=$(grep -v -F "${SELF:-###}" /tmp/disc.txt | head -1)
if [ -n "$OTHER" ]; then echo "MDNS_DISCOVERY PASS ($OTHER)"; else echo "MDNS_DISCOVERY FAIL"; fi
shot $A sync_a_discovery

PAIRED=0
try_pair() {  # $1 = كود
  tap_text $A "اتصل" || return 1
  sleep 3
  tap_text $A "٦ أرقام" || return 1
  adb -s $A shell input text "$(echo "$1" | tr -d ' ')" >/dev/null 2>&1
  sleep 1
  tap_text $A "اقرن" || return 1
  sleep 8
  return 0
}

if [ -n "$OTHER" ]; then
  echo "== 5a) كود غلط لازم يترفض، ومحاولات متكررة لازم تتوقف"
  # الكود بييجي من الشاشة فيه مسافة ("444 370")؛ int(' ') بيرمي استثناء والكود الغلط
  # كان بيطلع فاضي — يعني المحاولات كانت بتترفض محليًا قبل أي اتصال، والفحص كان بيعدّي كدب.
  CODE_D=$(echo "$CODE" | tr -d ' ')
  WRONG=$(python3 -c "print(''.join(str((int(d)+1)%10) for d in '$CODE_D'))")
  [ -n "$WRONG" ] || bad "مش قادر أحسب كود غلط من $CODE"
  say "الكود الصح: $CODE · الكود الغلط: $WRONG"
  for i in 1 2 3 4 5 6; do
    try_pair "$WRONG" || say "محاولة $i: ماقدرتش أدوس (ممكن تكون الشاشة مقفولة بالتهدئة)"
    pull_db $A /tmp/aw.db || true
    NW=$(python3 -c "import sqlite3;print(len(sqlite3.connect('/tmp/aw.db').execute('select device_id from sync_peers').fetchall()))" 2>/dev/null || echo err)
    dump $A /tmp/atry.xml
    MSG=$(grep -o 'text="[^"]*"' /tmp/atry.xml | grep -E "الكود|الإقران|محاولات|٦ أرقام" | head -3 | tr '\n' ' ')
    say "محاولة $i بكود غلط: صفوف sync_peers على A = $NW · الشاشة: $MSG"
    if [ "$NW" != "0" ]; then echo "WRONG_CODE_FAIL — كود غلط اتقبل"; bad "كود غلط اتقبل على A"; fi
  done
  pull_db $B /tmp/bw.db || true
  NWB=$(python3 -c "import sqlite3;print(len(sqlite3.connect('/tmp/bw.db').execute('select device_id from sync_peers').fetchall()))" 2>/dev/null || echo err)
  say "صفوف sync_peers على B بعد المحاولات الغلط = $NWB"
  [ "$NWB" = "0" ] || bad "B سجل نظير من محاولات غلط"
  echo "WRONG_CODE PASS (مفيش نظير على أي جهاز)"
  # الدليل من قاعدة A نفسها مش من نص الشاشة: العدّاد ووقت التهدئة بيتحفظوا في sync_meta.
  pull_db $A /tmp/ablock.db || true
  FZ=$(python3 -c "import sqlite3;c=sqlite3.connect('/tmp/ablock.db');f=dict(c.execute(\"select key,value from sync_meta where key in ('pair_fail_n','pair_fail_until')\").fetchall());print(f.get('pair_fail_n','0'),f.get('pair_fail_until','0'))" 2>/dev/null || echo "err err")
  set -- $FZ
  FN=${1:-0}; FU=${2:-0}
  say "عدّاد المحاولات الغلط على A: $FN · وقت التهدئة: $FU"
  if [ "$FN" -ge 5 ] 2>/dev/null && [ "$FU" -gt 0 ] 2>/dev/null; then echo "PAIR_THROTTLE PASS (عدّاد=$FN، تهدئة مسجلة)"; else echo "PAIR_THROTTLE FAIL (عدّاد=$FN، تهدئة=$FU)"; fi
  dump $A /tmp/ablock.xml
  grep -q "محاولات كتير" /tmp/ablock.xml && echo "PAIR_THROTTLE_MSG PASS" || echo "PAIR_THROTTLE_MSG غير ظاهر في الشجرة"
  shot $A sync_a_throttled
  say "بنستنى ٦٥ ثانية لحد ما التهدئة تخلص"
  sleep 65
fi

if [ -n "$OTHER" ]; then
  echo "== 5b) A يقرن مع الجهاز اللي لقاه لوحده"
  tap_text $A "اتصل" || say "مفيش زرار «اتصل» في القايمة"
  sleep 3
  tap_text $A "٦ أرقام" && adb -s $A shell input text "$(echo $CODE | tr -d ' ')"
  sleep 1
  tap_text $A "اقرن" || say "زرار الإقران في الديالوج مش موجود"
  sleep 12
  shot $A sync_a_mdns_pair
  pull_db $A /tmp/a_disc.db
  N=$(python3 -c "import sqlite3;print(len(sqlite3.connect('/tmp/a_disc.db').execute('select device_id from sync_peers').fetchall()))" 2>/dev/null || echo err)
  say "sync_peers على A بعد إقران الاكتشاف: $N"
  [ "$N" = "1" ] && { echo "MDNS_PAIR PASS"; PAIRED=1; } || echo "MDNS_PAIR FAIL"
fi

if [ "$PAIRED" = "0" ]; then
  echo "== 5c) بديل: الإقران بالعنوان المكتوب"
  tap_text $A "إضافة بعنوان" || bad "زرار «إضافة بعنوان» مش موجود على A"
  sleep 3
  tap_text $A "العنوان، مثال" || bad "خانة العنوان مش موجودة"
  sleep 1
  adb -s $A shell input text "10.0.2.2:$PORT" >/dev/null 2>&1
  sleep 1
  tap_text $A "٦ أرقام" || bad "خانة الكود مش موجودة"
  sleep 1
  adb -s $A shell input text "$(echo $CODE | tr -d ' ')" >/dev/null 2>&1
  sleep 1
  shot $A sync_a_dialog
  tap_text $A "اقرن" || bad "زرار «اقرن» مش موجود"
  sleep 12
  shot $A sync_a_after_pair
  dump $A /tmp/apair.xml
  if grep -q "لسه مفيش جهاز مقرون" /tmp/apair.xml; then bad "الإقران ماحصلش — A لسه بيقول مفيش جهاز مقرون"; fi
  say "PAIR PASS (بالعنوان): A بقى فيه جهاز مقرون"
fi

echo "== 6) دليل من القاعدتين إن الإقران اتسجل"
pull_db $A /tmp/a.db || bad "مش قادر أسحب قاعدة A"
pull_db $B /tmp/b.db || bad "مش قادر أسحب قاعدة B"
PA=$(python3 -c "import sqlite3;print(len(sqlite3.connect('/tmp/a.db').execute('select device_id from sync_peers').fetchall()))" 2>/dev/null || echo err)
PB=$(python3 -c "import sqlite3;print(len(sqlite3.connect('/tmp/b.db').execute('select device_id from sync_peers').fetchall()))" 2>/dev/null || echo err)
say "sync_peers: A=$PA B=$PB"
[ "$PA" = "1" ] || bad "A مفيهوش نظير مقرون ($PA)"
[ "$PB" = "1" ] || bad "B مفيهوش نظير مقرون ($PB)"
echo "PAIR_ROWS PASS (A=$PA B=$PB)"

echo "== 7) A بيعمل مهمة"
adb -s $A shell am force-stop "$PKG" >/dev/null 2>&1; sleep 2
adb -s $A shell am start -n "$PKG/.MainActivity" --es screen "edit:tasks:" >/dev/null 2>&1
wait_text $A "حفظ" 12 || bad "محرر المهمة مافتحش على A"
# بنكوس على خانة الاسم من نصها مش بإحداثيات نسبة من الشاشة: بعد ما الشاشة بقت
# ٧٢٠×١٦٠٤ النسبة دي وقعت على مكان تاني والمهمة اتحفظت فاضية.
tap_text $A "اسم المهمة" || tap_text $A "الاسم" || bad "خانة اسم المهمة مش موجودة"
sleep 1
adb -s $A shell input text "SyncE2E" >/dev/null 2>&1; sleep 1
tap_text $A "حفظ" || bad "زرار «حفظ» مش موجود"
sleep 3
shot $A sync_a_task_saved
pull_db $A /tmp/a2.db || bad "مش قادر أسحب قاعدة A بعد الحفظ"
ON_A=$(python3 -c "import sqlite3;print(sqlite3.connect('/tmp/a2.db').execute(\"select count(*) from tasks where title like 'SyncE2E%'\").fetchone()[0])" 2>/dev/null || echo err)
[ "$ON_A" = "1" ] || bad "المهمة ماتحفظتش على A ($ON_A)"
say "TASK_ON_A PASS"

echo "== 8) A بيزامن مع B"
# من غير force-stop، التطبيق بيفضل واقف على محرر المهمة والـintent الجديد مابيغيّرش الشاشة.
adb -s $A shell am force-stop "$PKG" >/dev/null 2>&1; sleep 2
adb -s $A shell am start -n "$PKG/.MainActivity" --es screen homesync >/dev/null 2>&1
sleep 6
tap_text $A "زامن دلوقتي" || bad "زرار «زامن دلوقتي» مش موجود"
sleep 15
shot $A sync_a_synced
dump $A /tmp/async.xml
grep -q "اتزامنت مع" /tmp/async.xml && say "A بيقول اتزامنت" || say "A لسه مش بيقول اتزامنت (هنشوف القاعدة)"

echo "== 9) المهمة وصلت B؟"
pull_db $B /tmp/b2.db || bad "مش قادر أسحب قاعدة B بعد المزامنة"
ON_B=$(python3 -c "import sqlite3;print(sqlite3.connect('/tmp/b2.db').execute(\"select count(*) from tasks where title like 'SyncE2E%'\").fetchone()[0])" 2>/dev/null || echo err)
TITLE_B=$(python3 -c "import sqlite3;r=sqlite3.connect('/tmp/b2.db').execute(\"select title,sync_uid,updated_by from tasks where title like 'SyncE2E%' limit 1\").fetchone();print(r if r else '-')" 2>/dev/null || echo err)
say "tasks على B: $ON_B · $TITLE_B"
shot $B sync_b_after
echo "== 10) تعديل المهمة على A ومزامنة تانية (ختم التعديل لازم يتغيّر)"
TID=$(python3 -c "import sqlite3;r=sqlite3.connect('/tmp/a2.db').execute(\"select id from tasks where title like 'SyncE2E%'\").fetchone();print(r[0] if r else '')" 2>/dev/null)
[ -n "$TID" ] || bad "مش لاقي id المهمة على A"
adb -s $A shell am force-stop "$PKG" >/dev/null 2>&1; sleep 2
adb -s $A shell am start -n "$PKG/.MainActivity" --es screen "edit:tasks:$TID" >/dev/null 2>&1
wait_text $A "حفظ" 12 || bad "محرر المهمة مافتحش للتعديل"
tap_text $A "اسم المهمة" || tap_text $A "الاسم" || bad "خانة اسم المهمة مش موجودة (تعديل)"
sleep 1
adb -s $A shell input text "2" >/dev/null 2>&1; sleep 1
tap_text $A "حفظ" || bad "زرار الحفظ مش موجود في التعديل"
sleep 3
shot $A sync_a_edited
pull_db $A /tmp/a3.db || bad "مش قادر أسحب قاعدة A بعد التعديل"
NEW_TITLE=$(python3 -c "import sqlite3;r=sqlite3.connect('/tmp/a3.db').execute(\"select title from tasks where id=$TID\").fetchone();print(r[0] if r else '')" 2>/dev/null)
say "العنوان بعد التعديل على A: $NEW_TITLE"
[ "$NEW_TITLE" != "SyncE2E" ] || bad "التعديل ماغيّرش العنوان على A"

adb -s $A shell am force-stop "$PKG" >/dev/null 2>&1; sleep 2
adb -s $A shell am start -n "$PKG/.MainActivity" --es screen homesync >/dev/null 2>&1
sleep 6
tap_text $A "زامن دلوقتي" || bad "زرار «زامن دلوقتي» مش موجود (تعديل)"
sleep 15
shot $A sync_a_after_edit_sync
pull_db $B /tmp/b3.db || bad "مش قادر أسحب قاعدة B بعد تعديل المزامنة"
# المقارنة بالعنوان الجديد بالظبط مش بـLIKE 'SyncE2E%': التعديل بيدخل حرف في نص
# العنوان (SyncE2E ← SyncE22E) فالبادئة بتتغيّر والـLIKE كان بيقول «مش موجود» غلط.
EDIT_ON_B=$(NEW_TITLE="$NEW_TITLE" python3 -c "import sqlite3,os;r=sqlite3.connect('/tmp/b3.db').execute('select title from tasks where title=? limit 1',(os.environ['NEW_TITLE'],)).fetchone();print(r[0] if r else '-')" 2>/dev/null || echo '-')
say "العنوان على B بعد المزامنة التانية: $EDIT_ON_B"
if [ "$EDIT_ON_B" = "$NEW_TITLE" ]; then echo "EDIT_SYNC PASS ($EDIT_ON_B)"; else echo "EDIT_SYNC FAIL (A=$NEW_TITLE B=$EDIT_ON_B)"; fi

echo "== 11) حذف المهمة على A ومزامنة تالتة (لازم تختفي من B وتسب علامة حذف)"
adb -s $A shell am force-stop "$PKG" >/dev/null 2>&1; sleep 2
adb -s $A shell am start -n "$PKG/.MainActivity" --es screen "edit:tasks:$TID" >/dev/null 2>&1
wait_text $A "حذف" 12 || bad "زرار الحذف مش موجود في المحرر"
tap_text $A "حذف" || bad "مش قادر أدوس حذف"
sleep 3
tap_text $A "احذف" || bad "تأكيد الحذف مش ظاهر"
sleep 4
shot $A sync_a_deleted
pull_db $A /tmp/a4.db || bad "مش قادر أسحب قاعدة A بعد الحذف"
LEFT_A=$(python3 -c "import sqlite3;print(sqlite3.connect('/tmp/a4.db').execute(\"select count(*) from tasks where id=$TID\").fetchone()[0])" 2>/dev/null || echo err)
say "المهمة على A بعد الحذف: $LEFT_A"
[ "$LEFT_A" = "0" ] || bad "الحذف مامسحش الصف من A ($LEFT_A)"

adb -s $A shell am force-stop "$PKG" >/dev/null 2>&1; sleep 2
adb -s $A shell am start -n "$PKG/.MainActivity" --es screen homesync >/dev/null 2>&1
sleep 6
tap_text $A "زامن دلوقتي" || bad "زرار «زامن دلوقتي» مش موجود (حذف)"
sleep 15
shot $A sync_a_after_delete_sync
pull_db $B /tmp/b4.db || bad "مش قادر أسحب قاعدة B بعد مزامنة الحذف"
LEFT_B=$(NEW_TITLE="$NEW_TITLE" python3 -c "import sqlite3,os;print(sqlite3.connect('/tmp/b4.db').execute('select count(*) from tasks where title=?',(os.environ['NEW_TITLE'],)).fetchone()[0])" 2>/dev/null || echo err)
TOMB_B=$(python3 -c "import sqlite3;print(sqlite3.connect('/tmp/b4.db').execute(\"select count(*) from sync_tombstones where tbl='tasks'\").fetchone()[0])" 2>/dev/null || echo err)
say "المهمة على B بعد المزامنة: $LEFT_B · علامات الحذف على B: $TOMB_B"
if [ "$LEFT_B" = "0" ] && [ "$TOMB_B" != "0" ] && [ "$TOMB_B" != "err" ]; then echo "DELETE_SYNC PASS"; else echo "DELETE_SYNC FAIL"; fi

if [ "$ON_B" = "1" ]; then
  echo "SYNC_E2E: PASS — المهمة اللي اتعملت على A وصلت قاعدة B"
  echo "SYNC_E2E_RESULT PASS"
else
  echo "SYNC_E2E: FAIL — المهمة مش على B ($ON_B)"
  echo "SYNC_E2E_RESULT FAIL"
  adb -s $A logcat -d -t 400 2>/dev/null | grep -aiE "sync|AIC|Exception" > logcat_a.txt || true
  adb -s $B logcat -d -t 400 2>/dev/null | grep -aiE "sync|AIC|Exception" > logcat_b.txt || true
  exit 1
fi
