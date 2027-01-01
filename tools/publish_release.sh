#!/usr/bin/env bash
# نشر نسخة AI Community — ببوابة المحاكي قبل أي حاجة تطلع للناس.
#
#   bash tools/publish_release.sh <apk> <version> <vc> [<github-token-file>]
#
# البوابة (tools/emu_gate.sh) بترفض لو مفيش إثبات emu-smoke PASS على نفس البصمة
# ونفس النسخة، ومش أقدم من ٧ أيام. الإثبات بينزل من الـworkflow إلى site/emu-proof.json.
# مفيش إثبات → مفيش نشر (exit 17).
set -euo pipefail
APK="${1:?usage: publish_release.sh <apk> <version> <vc> [token-file]}"
VERSION="${2:?}"
VC="${3:?}"
TOKEN_FILE="${4:-/home/sandbox/.vault/github-token-wird-build-2fbf9d/password}"
REPO="${RELEASE_REPO:-AbdoAlaa2025/ai-community-releases}"
TAG="v$VERSION"
NAME="AiCommunity-$VERSION.apk"

echo "== بوابة المحاكي"
bash tools/emu_gate.sh "$APK" "$VERSION" "$VC"

echo "== بوابة الفيد (قبل النشر): الفيد لازم يبقى شغال ومش متجمّد"
# الفيد مايقدرش يقول النسخة الجديدة قبل ما الإصدار يوجد (اللينك جواه).
# فقبل النشر بنتأكد إن الفيد مقروء من استضافة حيّة، وبعد النشر بنحدّثه ونتأكد
# إنه بقى بيقول نفس versionCode — ولو ماتحدّثش، النشر بيفشل بصوت عالي.
FEED_LIVE=0
for U in "https://raw.githubusercontent.com/AbdoAlaa2025/ai-community-releases/main/site/version.json" \
         "https://cdn.jsdelivr.net/gh/AbdoAlaa2025/ai-community-releases@main/site/version.json"; do
  VC_FEED="$(curl -fsS --max-time 20 "$U" 2>/dev/null | python3 -c "import json,sys;print(json.load(sys.stdin).get('versionCode',''))" 2>/dev/null || true)"
  echo "   $U → versionCode=${VC_FEED:-غير مقروء}"
  [ -n "$VC_FEED" ] && FEED_LIVE=1
done
if [ "$FEED_LIVE" != "1" ]; then
  echo "!! مفيش فيد عام مقروء — النشر بيقف"
  exit 19
fi
echo "== بوابة الفيد: PASS (مقروء)"

SHA="$(sha256sum "$APK" | cut -d' ' -f1)"
SIZE="$(stat -c %s "$APK")"

# DRY_RUN=1 بيوقف بعد البوابة وقبل أي إنشاء إصدار: بيوريك نفس سطور اللوج
# اللي هتطلع في النشر الحقيقي، من غير ما ينشر حاجة.
if [ "${DRY_RUN:-0}" = "1" ]; then
  echo "== بوابة المحاكي: PASS — البوابة اللي في مسار النشر شغالة (دي سطورها فوق)"
  echo "== DRY RUN: كان هينشر $TAG · $NAME · $SIZE بايت · $SHA — ومش بنشر"
  exit 0
fi

TOKEN="$(cat "$TOKEN_FILE")"
echo "== النشر: $REPO · $TAG · $NAME · $SIZE بايت · $SHA"

if curl -fsS -H "Authorization: token $TOKEN" "https://api.github.com/repos/$REPO/releases/tags/$TAG" >/dev/null 2>&1; then
  echo "!! الإصدار $TAG موجود بالفعل — مش بنكتب فوق إصدار منشور"
  exit 18
fi

BODY=$(printf 'الإصدار %s (vc%s)\n\n- sha256: %s\n- الحجم: %s بايت\n- فحص المحاكي: PASS (%s)\n' \
  "$VERSION" "$VC" "$SHA" "$SIZE" "$(python3 -c "import json;print(json.load(open('site/emu-proof.json'))['verified_at'])" 2>/dev/null || echo '?')")

RID=$(curl -fsS -X POST -H "Authorization: token $TOKEN" -H "Accept: application/vnd.github+json" \
  "https://api.github.com/repos/$REPO/releases" \
  -d "$(python3 - "$TAG" "$BODY" <<'PY'
import json,sys
print(json.dumps({"tag_name": sys.argv[1], "name": sys.argv[1], "body": sys.argv[2], "draft": False, "prerelease": False}))
PY
)" | python3 -c 'import json,sys;print(json.load(sys.stdin)["id"])')
echo "release id: $RID"

curl -fsS -X POST -H "Authorization: token $TOKEN" -H "Content-Type: application/vnd.android.package-archive" \
  --data-binary @"$APK" \
  "https://uploads.github.com/repos/$REPO/releases/$RID/assets?name=$NAME" >/dev/null
echo "== اتنشر: https://github.com/$REPO/releases/tag/$TAG"

echo "== تحديث الفيد العام للنسخة الجديدة"
cd "$(dirname "$0")/.."
# المتغيّرات لازم تبقى مُصدَّرة: python بيقراها من البيئة، ولو مش مُصدَّرة بيقع
# بـKeyError بعد ما الإصدار يكون اتنشر خلاص (حصل فعلًا في أول نشر لـvc184).
export VERSION VC SIZE SHA
python3 - <<PYFEED
import json, os, datetime
p = "site/version.json"
d = json.load(open(p, encoding="utf-8"))
d["version"] = os.environ["VERSION"]
d["versionCode"] = int(os.environ["VC"])
d["date"] = datetime.date.today().isoformat()
d["sizeBytes"] = int(os.environ["SIZE"])
d["sizeMB"] = round(int(os.environ["SIZE"]) / 1048576, 2)
d["sha256"] = os.environ["SHA"]
base = "https://github.com/AbdoAlaa2025/ai-community-releases/releases/download/v" + os.environ["VERSION"]
d["apk"] = base + "/AiCommunity-" + os.environ["VERSION"] + ".apk"
d["apkVersioned"] = d["apk"]
json.dump(d, open(p, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
json.dump(d, open("site/release.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
print("feed written:", d["version"], d["versionCode"])
PYFEED
git -c user.email=dev@aladdin-adv.local -c user.name="AI Community" commit -qam "الفيد: $VERSION / vc$VC" || true
git push -q origin main || { echo "!! مش قادر أرفع الفيد"; exit 20; }

echo "== التحقق من الفيد العام بعد الرفع (لحد ١٢ محاولة)"
# بصمة الـAPK اللي بننشرها — الفيد لازم يقول نفس النسخة **ونفس البصمة**،
# مش بس versionCode: فيد بيقول 185 وبيوّدي لملف تاني = المستخدم بينزّل حاجة مش اللي اتفحصت.
SHA_BUILT="$(sha256sum "$APK" | cut -d' ' -f1)"
echo "== بصمة الـAPK المنشور: $SHA_BUILT"
OK=0
for i in $(seq 1 24); do
  for U in "https://raw.githubusercontent.com/AbdoAlaa2025/ai-community-releases/main/site/version.json" \
           "https://cdn.jsdelivr.net/gh/AbdoAlaa2025/ai-community-releases@main/site/version.json"; do
    J="$(curl -fsS --max-time 20 "$U" 2>/dev/null || true)"
    V="$(printf '%s' "$J" | python3 -c "import json,sys;print(json.load(sys.stdin).get('versionCode',''))" 2>/dev/null || true)"
    S="$(printf '%s' "$J" | python3 -c "import json,sys;print((json.load(sys.stdin).get('sha256') or '').lower())" 2>/dev/null || true)"
    echo "   محاولة $i: $U → versionCode=${V:-غير مقروء} sha=${S:-غير مقروء}"
    # المطابقة لازم تكون للاتنين: النسخة والبصمة
    [ "$V" = "$VC" ] && [ "$S" = "$SHA_BUILT" ] && OK=1
  done
  # المصدر الرسمي هو الملف في الريبو؛ الـCDN بيتأخر دقايق. بنقبل الملف من الـAPI
  # كإثبات إن الفيد اتحدّث، والـCDN بيتابع لوحده.
  if [ "$OK" != "1" ]; then
    VAPI="$(curl -fsS --max-time 20 -H "Authorization: token $TOKEN" \
      "https://api.github.com/repos/$REPO/contents/site/version.json?ref=main" 2>/dev/null \
      | python3 -c "import json,sys,base64;d=json.loads(base64.b64decode(json.load(sys.stdin)['content']).decode());print(d.get('versionCode',''),(d.get('sha256') or '').lower())" 2>/dev/null || true)"
    read -r VAPI SAPI <<< "$VAPI"
    echo "   محاولة $i: الملف في الريبو → versionCode=${VAPI:-غير مقروء}"
    [ "$VAPI" = "$VC" ] && [ "$SAPI" = "$SHA_BUILT" ] && OK=1
  fi
  [ "$OK" = "1" ] && break
  sleep 10
done
if [ "$OK" != "1" ]; then
  # فشل تحديث الفيد بعد رفع الإصدار = إصدار ظاهر للناس وفيد بيقول حاجة تانية.
  # بنرجّع الإصدار draft على طول عشان مايفضلش منشور بفيد متأخر.
  echo "!! الفيد العام مابيقولش vc$VC — برجّع الإصدار $TAG لـdraft"
  RID="$(curl -fsS -H "Authorization: token $TOKEN" "https://api.github.com/repos/$REPO/releases/tags/$TAG" | python3 -c "import json,sys;print(json.load(sys.stdin).get('id',''))" 2>/dev/null || true)"
  if [ -n "$RID" ]; then
    curl -fsS -X PATCH -H "Authorization: token $TOKEN" -H "Content-Type: application/json" \
      -d '{"draft":true}' "https://api.github.com/repos/$REPO/releases/$RID" >/dev/null && echo "== الإصدار رجع draft ($RID)"
  fi
  exit 21
fi
echo "== الفيد العام بيقول vc$VC: PASS"

# صفحة التحميل (Cloudflare Pages) هي اللي بيشوفها أي حد جديد، ومستقلة عن الفيد.
# صفحة بتقول نسخة قديمة = اللي بينزّل بياخد نسخة أقدم من اللي عنده. بتتقارن بالبصمة.
echo "== صفحة التحميل لازم تكون متزامنة"
PAGE_OK=0
for i in $(seq 1 12); do
  PJ="$(curl -fsS --max-time 20 "https://aicommunity-updates.pages.dev/version.json" 2>/dev/null || true)"
  PV="$(printf '%s' "$PJ" | python3 -c "import json,sys;print(json.load(sys.stdin).get('versionCode',''))" 2>/dev/null || true)"
  PS="$(printf '%s' "$PJ" | python3 -c "import json,sys;print((json.load(sys.stdin).get('sha256') or '').lower())" 2>/dev/null || true)"
  echo "   محاولة $i: الصفحة → versionCode=${PV:-غير مقروء} sha=${PS:-غير مقروء}"
  [ "$PV" = "$VC" ] && [ "$PS" = "$SHA_BUILT" ] && { PAGE_OK=1; break; }
  sleep 10
done
if [ "$PAGE_OK" != "1" ]; then
  echo "!! صفحة التحميل مش متزامنة مع vc$VC — برجّع الإصدار $TAG لـdraft"
  RID2="$(curl -fsS -H "Authorization: token $TOKEN" "https://api.github.com/repos/$REPO/releases/tags/$TAG" | python3 -c "import json,sys;print(json.load(sys.stdin).get('id',''))" 2>/dev/null || true)"
  [ -n "$RID2" ] && curl -fsS -X PATCH -H "Authorization: token $TOKEN" -H "Content-Type: application/json" -d '{"draft":true}' "https://api.github.com/repos/$REPO/releases/$RID2" >/dev/null
  exit 22
fi
echo "== صفحة التحميل متزامنة: PASS"

echo "== تم: $TAG"