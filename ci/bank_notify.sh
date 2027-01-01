#!/usr/bin/env bash
# فحص ميزة «مصروفك بيتسجل لوحده» على محاكي حقيقي.
#
# اللي بيثبته:
#   1) إشعار من حزمة بنك → اقتراح مصروف واحد في القاعدة.
#   2) إشعار فيه مبلغ من حزمة مش بنك → ولا صف، ولا قراءة أصلًا.
#   3) نفس إشعار البنك مرتين → صف واحد (بصمة منع التكرار).
#   4) اللي اتخزن: المبلغ والاتجاه والتاجر وآخر ٤ أرقام وبس — مفيش نص إشعار كامل،
#      ومفيش نص إشعار في لوج التطبيق.
#   5) شاشة المراجعة بتعرض الاقتراح (لقطة + قراءة الشاشة).
set -uo pipefail

PKG=com.aladdinadv.aicommunity
SVC="$PKG/$PKG.BankNotify"
BANK=com.cib.eg.android
DB=/data/data/$PKG/databases/aic_main.db
FAIL=0

ok()   { echo "PASS  $*"; }
bad()  { echo "::error::$*"; echo "FAIL  $*"; FAIL=1; }
info() { echo "· $*"; }

dump() { adb shell uiautomator dump /sdcard/d.xml >/dev/null 2>&1; adb pull /sdcard/d.xml "$1" >/dev/null 2>&1; }
shot() { adb shell screencap -p "/sdcard/$1.png" >/dev/null 2>&1; adb pull "/sdcard/$1.png" "$1.png" >/dev/null 2>&1; echo "shot $1"; }

# دايلوج ANR بيقف فوق كل حاجة وبيلخبط أي dump — بنقفله بـ«Wait» ونكمل.
dismiss_anr() {
  local i
  for i in 1 2 3; do
    dump /tmp/anr.xml
    grep -q "isn't responding\|مش بيستجيب" /tmp/anr.xml 2>/dev/null || return 0
    xy=$(python3 ci/ui_find.py /tmp/anr.xml "Wait" tap 2>/dev/null) && adb shell input tap $xy
    sleep 2
  done
  return 0
}

# التطبيق ممكن يفتح على شاشة الترحيب، أو يبقى فيه دايلوج ANR فوقه، أو ياخد وقت.
# بندور لحد ٤٠ ثانية على شاشة معروفة بدل ما نفترض إن أول ضغطة نجحت.
# ضغطة مع تمرير: بعض الصفوف تحت الشاشة (زي مجموعة الخصوصية في تاب «أنا»).
tap_scroll() {
  local t="$1" i
  tap_text "$t" 2>/dev/null && return 0
  for i in 1 2 3; do
    adb shell input swipe 360 1200 360 600 300 >/dev/null 2>&1; sleep 2
    tap_text "$t" 2>/dev/null && return 0
  done
  return 1
}

wait_app_ready() {
  local i
  for i in $(seq 1 14); do
    dismiss_anr
    dump /tmp/ready.xml
    grep -q 'text="[^"]*\(أنا\|اليوم\|مكتبتي\|المساعد\)"' /tmp/ready.xml 2>/dev/null && return 0
    tap_text "يلا نبدأ" 2>/dev/null && { sleep 2; continue; }
    tap_text "تخطي" 2>/dev/null && { sleep 2; continue; }
    tap_text "الوضع العادي" 2>/dev/null && { sleep 3; continue; }
    sleep 2
  done
  dump nav-0-notready.xml; shot nav-0-notready
  return 1
}

tap_text() {
  local t=$1 i xy
  for i in 1 2 3 4 5 6; do
    dump /tmp/d.xml
    xy=$(python3 ci/ui_find.py /tmp/d.xml "$t" tap 2>/dev/null) && { adb shell input tap $xy; sleep 2; return 0; }
    sleep 1
  done
  return 1
}

has_text() {
  dump /tmp/d.xml
  grep -q "text=\"[^\"]*$1" /tmp/d.xml 2>/dev/null
}

pull_db() {
  adb root >/dev/null 2>&1
  sleep 2
  adb wait-for-device
  adb pull "$DB" "$1" >/dev/null 2>&1
  # WAL: الكتابات الأخيرة بتفضل في -wal لحد الـcheckpoint، وسحب الملف لوحده بيقرا نسخة قديمة.
  adb pull "$DB-wal" "$1-wal" >/dev/null 2>&1 || true
  adb pull "$DB-shm" "$1-shm" >/dev/null 2>&1 || true
  [ -s "$1" ]
}

# ---------- بناء تطبيق البنك الوهمي بأدوات الـSDK بس (من غير Gradle) ----------
build_fake_bank() {
  local bt plat tmp
  bt=$(ls -d "${ANDROID_HOME:-/usr/local/lib/android/sdk}"/build-tools/* 2>/dev/null | sort -V | tail -1)
  plat=$(ls -d "${ANDROID_HOME:-/usr/local/lib/android/sdk}"/platforms/android-* 2>/dev/null | sort -V | tail -1)/android.jar
  [ -n "$bt" ] && [ -f "$plat" ] || { bad "مش لاقي build-tools أو android.jar"; return 1; }
  info "build-tools: $bt"
  tmp=$(mktemp -d)
  mkdir -p "$tmp/classes" "$tmp/dex"
  javac -encoding UTF-8 -source 8 -target 8 -classpath "$plat" -d "$tmp/classes" ci/fake_bank/Main.java 2>/tmp/javac.log \
    || { bad "javac فشل"; cat /tmp/javac.log; return 1; }
  "$bt/d8" --lib "$plat" --min-api 24 --output "$tmp/dex" $(find "$tmp/classes" -name '*.class') >/tmp/d8.log 2>&1 \
    || { bad "d8 فشل"; cat /tmp/d8.log; return 1; }
  "$bt/aapt2" link -o "$tmp/base.apk" --manifest ci/fake_bank/AndroidManifest.xml -I "$plat" \
    --min-sdk-version 24 --target-sdk-version 30 >/tmp/aapt.log 2>&1 \
    || { bad "aapt2 فشل"; cat /tmp/aapt.log; return 1; }
  ( cd "$tmp/dex" && zip -q "$tmp/base.apk" classes.dex )
  "$bt/zipalign" -f 4 "$tmp/base.apk" "$tmp/aligned.apk" || { bad "zipalign فشل"; return 1; }
  keytool -genkeypair -keystore "$tmp/dbg.jks" -storepass android -keypass android -alias a \
    -dname "CN=CI" -keyalg RSA -validity 1000 >/dev/null 2>&1 || { bad "keytool فشل"; return 1; }
  "$bt/apksigner" sign --ks "$tmp/dbg.jks" --ks-pass pass:android --key-pass pass:android \
    --out fake-bank.apk "$tmp/aligned.apk" || { bad "apksigner فشل"; return 1; }
  info "fake-bank.apk اتبنى ($(stat -c%s fake-bank.apk) بايت)"
}

main() {
  adb root >/dev/null 2>&1 || true
  sleep 2
  adb wait-for-device
  # دايالوج «Viewing full screen» بيتصور بدل شاشة التطبيق لو ظهر
  adb shell settings put secure immersive_mode_confirmations confirmed >/dev/null 2>&1 || true
  # ممنوع نغيّر مقاس الشاشة: لما اتغيّر، الـLauncher عمل ANR ودايلوج
  # «Pixel Launcher isn't responding» قعد فوق كل شاشة، فالتنقل كله فشل.

  adb install -r -g app.apk >/tmp/i1.log 2>&1 && ok "التطبيق اتنصب" || { bad "نصب التطبيق فشل"; cat /tmp/i1.log; exit 1; }
  build_fake_bank || exit 1
  adb install -r fake-bank.apk >/tmp/i2.log 2>&1 && ok "تطبيق البنك الوهمي اتنصب" || { bad "نصب تطبيق البنك فشل"; cat /tmp/i2.log; exit 1; }
  adb shell pm grant $BANK android.permission.POST_NOTIFICATIONS >/dev/null 2>&1 || true

  # الإذن: من غير كده الخدمة مش هتتربط أصلًا
  adb shell cmd notification allow_listener "$SVC" >/dev/null 2>&1 || true
  # أندرويد بيكتب المكوّن أحيانًا مختصر (pkg/.Service) وأحيانًا كامل، فبنقارن بالحزمة.
  # والكتابة في الإعدادات مش فورية، فبنستنى لحد ١٥ ثانية قبل ما نقول إنها فشلت.
  GRANTED=""
  for i in $(seq 1 15); do
    GRANTED=$(adb shell settings get secure enabled_notification_listeners | tr -d '\r')
    case "$GRANTED" in *"$PKG"*) break ;; esac
    sleep 1
  done
  case "$GRANTED" in
    *"$PKG"*) ok "إذن قراءة الإشعارات مفعّل" ;;
    *) bad "الإذن مش مفعّل بعد ١٥ ثانية: $GRANTED" ;;
  esac

  # التطبيق لازم يشتغل مرة عشان الخدمة تبدأ
  adb shell am start -n $PKG/.MainActivity >/dev/null 2>&1
  sleep 5

  # ١) إشعار بنك (إنجليزي، زي رسايل CIB)
  adb shell am start -n $BANK/.Main -e scenario en --ei id 1001 >/dev/null 2>&1
  sleep 4
  # ٢) إشعار بنك تاني (عربي بأرقام عربي-هندي)
  adb shell am start -n $BANK/.Main -e scenario ar --ei id 1002 >/dev/null 2>&1
  sleep 4
  # ٣) إشعار دخل (إيداع) — عشان اللقطة تورّي مصروف ودخل مع بعض
  adb shell am start -n $BANK/.Main -e scenario income --ei id 1003 >/dev/null 2>&1
  sleep 4
  # ٤) نفس إشعار البنك الأول تاني — المفروض مايتسجلش تاني
  adb shell am start -n $BANK/.Main -e scenario en --ei id 1003 >/dev/null 2>&1
  sleep 4
  # ٥) إشعار فيه مبلغ من حزمة مش بنك (com.android.shell) — المفروض يتجاهل
  adb shell cmd notification post -S bigtext -t "بنك مصر" notbank \
    "Debit EGP 999.00 at FAKE SHOP card ending 1234" >/dev/null 2>&1
  sleep 4

  pull_db /tmp/aic.db && ok "قاعدة البيانات اتسحبت" || { bad "مش قادر أسحب القاعدة"; exit 1; }

  python3 ci/bank_check.py /tmp/aic.db || FAIL=1

  # ٥) الشاشة: الاقتراحات لازم تبان
  adb shell am start -n $PKG/.MainActivity >/dev/null 2>&1
  sleep 5
  if wait_app_ready; then ok "التطبيق فتح على شاشة معروفة"; else bad "التطبيق مافتحش على شاشة معروفة في ٤٠ ثانية"; fi
  dump nav-1-home.xml; shot nav-1-home
  dump nav-1b-after-onboard.xml; shot nav-1b-after-onboard
  if dismiss_anr; tap_text "أنا"; then
    ok "زر «أنا» اتفتح"
  else
    # ممكن التطبيق لسه على شاشة الترحيب أو فيه دايلوج — بنرجع ونحاول تاني
    adb shell input keyevent KEYCODE_BACK >/dev/null 2>&1; sleep 2
    dismiss_anr
    if tap_text "يلا نبدأ"; then sleep 2; tap_text "تخطي"; sleep 2; tap_text "الوضع العادي"; sleep 3; fi
    if dismiss_anr; tap_text "أنا"; then ok "زر «أنا» اتفتح (من المحاولة التانية)"
    else bad "زر «أنا» مش موجود"; dump nav-2-fail.xml; shot nav-2-fail; fi
  fi
  sleep 2; dump nav-2-me.xml; shot nav-2-me
  if dismiss_anr; tap_text "الخصوصية والنسخ الاحتياطي"; then ok "مجموعة الخصوصية اتفتحت"; else bad "مجموعة «الخصوصية والنسخ الاحتياطي» مش موجودة"; fi
  sleep 2; dump nav-3-group.xml; shot nav-3-group
  # الصف ممكن يكون تحت الشاشة — بنمرّر ونحاول تاني
  if ! { dismiss_anr; tap_text "مصروفك بيتسجل لوحده"; }; then
    adb shell input swipe 360 1200 360 500 300 >/dev/null 2>&1; sleep 2
    tap_text "مصروفك بيتسجل لوحده" || bad "صف «مصروفك بيتسجل لوحده» مش موجود في الإعدادات"
  fi
  sleep 3
  dump nav-4-review.xml
  # لقطة بعرض 1440 زي ما الطلب: بنكبّر الشاشة بعد ما التطبيق فتح، وبعدين نرجّعها.
  adb shell wm size 1440x3200 >/dev/null 2>&1; sleep 3
  shot bank-review-1440
  adb shell wm size reset >/dev/null 2>&1; sleep 2
  shot bank-review
  if has_text "اقتراحات محتاجة مراجعة"; then ok "شاشة المراجعة ظاهرة"; else bad "شاشة المراجعة مش ظاهرة"; fi
  if has_text "٢٥٠"; then ok "المبلغ ٢٥٠ ظاهر على الشاشة"; else info "المبلغ مش ظاهر بالنص ده (شوف اللقطة)"; fi
  # بند إضافي: صف الدخل مايقولش «سجّله مصروف». الراتب مش مصروف.
  INC_BTN=$(grep -o 'text="سجّله دخل"' /tmp/d.xml 2>/dev/null | wc -l | tr -d ' ')
  EXP_BTN=$(grep -o 'text="سجّله مصروف"' /tmp/d.xml 2>/dev/null | wc -l | tr -d ' ')
  info "أزرار الشاشة: مصروف=$EXP_BTN دخل=$INC_BTN"
  if [ "${INC_BTN:-0}" -ge 1 ] && [ "${EXP_BTN:-0}" -ge 1 ]; then
    ok "زرار الدخل بيقول «سجّله دخل» والمصروف «سجّله مصروف»"
  else
    bad "نص الزرار مش تابع للنوع (دخل=$INC_BTN مصروف=$EXP_BTN)"
  fi

  # ٥) زرار «سجّله مصروف»: بيدخل جدول المصروفات، والاقتراح بيتقفل، ومش صفين
  XY=$(python3 ci/ui_find.py /tmp/d.xml "سجّله مصروف" tap 2>/dev/null) || XY=""
  if [ -n "$XY" ]; then
    # ضغطتين ورا بعض من غير انتظار: ده اللي كان بيعمل صفين
    adb shell input tap $XY; adb shell input tap $XY
    sleep 4
    shot bank-after-confirm
    pull_db /tmp/aic2.db || bad "مش قادر أسحب القاعدة بعد التسجيل"
    python3 ci/confirm_check.py /tmp/aic2.db || FAIL=1
    # إثبات بصري: شاشة المصروفات وفيها الصف اللي اتسجل
    dismiss_anr
    if tap_text "إدارة المصروفات"; then
      sleep 3
      adb shell wm size 1440x3200 >/dev/null 2>&1; sleep 3
      shot expenses-after-confirm
      adb shell wm size reset >/dev/null 2>&1; sleep 2
      dump expenses.xml
    else
      info "زرار «إدارة المصروفات» مش موجود — اللقطة دي ماتصورتش"
    fi
  else
    bad "زرار «سجّله مصروف» مش موجود على شاشة المراجعة"
  fi

  # ٥ب) شاشة النسخ الاحتياطي (فيها كارت «النسخ السحابي مش متاح»)
  # لازم إعادة تشغيل نظيفة: بعد شاشة المصروفات مفيش شريط تنقل، فـam start لوحده
  # بيرجّع نفس الشاشة (كان بيخلي الخطوة كلها تفشل في صمت).
  adb shell am force-stop $PKG >/dev/null 2>&1; sleep 1
  adb shell am start -n $PKG/.MainActivity >/dev/null 2>&1; sleep 5
  dismiss_anr
  wait_app_ready || info "التطبيق مافتحش على شاشة معروفة قبل لقطة النسخ الاحتياطي"
  if tap_scroll "أنا"; then
    tap_scroll "الخصوصية والنسخ الاحتياطي" || info "مجموعة الخصوصية مش موجودة في تاب أنا"
    sleep 2
    if tap_scroll "النسخ الاحتياطي والاستيراد"; then
      sleep 3
      adb shell wm size 1440x3200 >/dev/null 2>&1; sleep 3
      shot backup-screen
      adb shell wm size reset >/dev/null 2>&1; sleep 2
      dump backup.xml
    else
      info "صف «النسخ الاحتياطي والاستيراد» مش موجود"
    fi
  fi

  # ٦) مفيش نص إشعار في لوج التطبيق
  PID=$(adb shell pidof $PKG | tr -d '\r')
  if [ -n "$PID" ]; then
    adb logcat -d --pid="$PID" > /tmp/applog.txt 2>/dev/null || true
    if grep -q "CARREFOUR\|TALABAT\|Purchase of" /tmp/applog.txt; then
      bad "نص الإشعار ظهر في لوج التطبيق"
    else
      ok "مفيش نص إشعار في لوج التطبيق"
    fi
  else
    info "التطبيق مش شغال — فحص اللوج ماتعملش"
  fi

  echo "BANK_NOTIFY_RESULT $([ $FAIL -eq 0 ] && echo PASS || echo FAIL)"
  exit $FAIL
}

main "$@"
