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

tap_text() {
  local s=$1 t=$2 f="/tmp/tap.xml"
  dump "$s" "$f"
  local xy
  xy=$(python3 ci/ui_find.py "$f" "$t" tap 2>/dev/null) || xy=""
  [ -n "$xy" ] || return 1
  adb -s "$s" shell input tap $xy
  return 0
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
  [ -s "$2" ] || return 1
  return 0
}

boot() {
  local s=$1 i
  adb -s "$s" wait-for-device
  # الإقلاع على runner بيفضل ٦-٩ دقايق مع swiftshader؛ المهلة القديمة (٦ دقايق)
  # كانت بتقطع المحاكي وهو لسه بيقلع.
  for i in $(seq 1 180); do
    [ "$(adb -s "$s" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] && return 0
    sleep 4
  done
  return 1
}

echo "== 0) adb"
adb start-server >/dev/null 2>&1 || true
adb devices
echo "== 1) محاكيين اتنين"
IMG="system-images;android-34;google_apis;x86_64"
AVD=e2e
export ANDROID_AVD_HOME="$HOME/.android/avd"
mkdir -p "$ANDROID_AVD_HOME"
# المكان اللي المحاكي بيدوّر فيه لازم يبقى هو نفسه اللي avdmanager بيكتب فيه،
# وإلا المحاكي بيقول Unknown AVD والفحص كله بيقف.
if ! "$SDK/emulator/emulator" -list-avds 2>/dev/null | grep -qx "$AVD"; then
  yes | "$SDK/cmdline-tools/latest/bin/sdkmanager" --licenses >/dev/null 2>&1 || true
  yes | "$SDK/cmdline-tools/latest/bin/sdkmanager" --install "$IMG" 2>&1 | tail -3 || true
  echo no | "$SDK/cmdline-tools/latest/bin/avdmanager" create avd -n $AVD -k "$IMG" --device "pixel_6" --force 2>&1 | tail -5
fi
echo "--- AVDs:"; "$SDK/emulator/emulator" -list-avds || true; ls -l "$ANDROID_AVD_HOME" 2>/dev/null || true
[ -f "$ANDROID_AVD_HOME/$AVD.ini" ] || bad "الـAVD مش موجود في $ANDROID_AVD_HOME"
# بالترتيب مش مع بعض: الاتنين مع بعض على runner صغير بيبطّأوا الإقلاع لحد المهلة.
"$SDK/emulator/emulator" -avd $AVD -port 5554 -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect -netdelay none -netspeed full >emuA.log 2>&1 &
sleep 5
boot $A || { echo "--- emuA.log"; tail -40 emuA.log; bad "المحاكي A ماقلعش"; }
say "A قلع"
"$SDK/emulator/emulator" -avd $AVD -port 5556 -read-only -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect -netdelay none -netspeed full >emuB.log 2>&1 &
sleep 5
boot $B || { echo "--- emuB.log"; tail -40 emuB.log; echo "--- devices"; adb devices; bad "المحاكي B ماقلعش"; }
say "الاتنين قلعوا"
for s in $A $B; do
  adb -s "$s" shell settings put global window_animation_scale 0 >/dev/null 2>&1
  adb -s "$s" shell settings put global transition_animation_scale 0 >/dev/null 2>&1
  adb -s "$s" shell settings put global animator_duration_scale 0 >/dev/null 2>&1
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

echo "== 5) A يتصل بـ B بالعنوان والكود"
adb -s $A shell am start -n "$PKG/.MainActivity" --es screen homesync >/dev/null 2>&1
sleep 8
tap_text $A "مش دلوقتي" || true
sleep 2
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
tap_text $A "اتصل" || bad "زرار «اتصل» مش موجود"
sleep 12
shot $A sync_a_after_pair
dump $A /tmp/apair.xml
if grep -q "لسه مفيش جهاز مقرون" /tmp/apair.xml; then bad "الإقران ماحصلش — A لسه بيقول مفيش جهاز مقرون"; fi
say "PAIR PASS: A بقى فيه جهاز مقرون"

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
SIZE=$(adb -s $A shell wm size | tr -d '\r' | grep -o '[0-9]*x[0-9]*' | head -1)
W=${SIZE%x*}; H=${SIZE#*x}
adb -s $A shell input tap $((W / 2)) $((H * 185 / 1000)); sleep 1
adb -s $A shell input text "SyncE2E" >/dev/null 2>&1; sleep 1
tap_text $A "حفظ" || bad "زرار «حفظ» مش موجود"
sleep 3
shot $A sync_a_task_saved
pull_db $A /tmp/a2.db || bad "مش قادر أسحب قاعدة A بعد الحفظ"
ON_A=$(python3 -c "import sqlite3;print(sqlite3.connect('/tmp/a2.db').execute(\"select count(*) from tasks where title like 'SyncE2E%'\").fetchone()[0])" 2>/dev/null || echo err)
[ "$ON_A" = "1" ] || bad "المهمة ماتحفظتش على A ($ON_A)"
say "TASK_ON_A PASS"

echo "== 8) A بيزامن مع B"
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
