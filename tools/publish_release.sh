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

echo "== بوابة الفيد: الفيد العام لازم يطابق النسخة اللي بننشرها"
# الفيد اللي التطبيق بيقراه لازم يقول نفس رقم النسخة، وإلا اللي بينزّل بياخد
# نسخة قديمة ومحدش هيشوف تحديث. المقارنة بالرقم اللي جوه الملف، مش بكود 200.
FEED_OK=0
# pages.dev مش في القائمة: التطبيق بقى مايقراهوش (كان بيرجّع نسخة أقدم بـ١٨ إصدار)،
# وبوابة تفشل بسبب مصدر اتشال = بوابة بتعطّل الشغل على الفاضي.
for U in "https://raw.githubusercontent.com/AbdoAlaa2025/ai-community-releases/main/site/version.json" \
         "https://cdn.jsdelivr.net/gh/AbdoAlaa2025/ai-community-releases@main/site/version.json"; do
  VC_FEED="$(curl -fsS --max-time 20 "$U" 2>/dev/null | python3 -c "import json,sys;print(json.load(sys.stdin).get('versionCode',''))" 2>/dev/null || true)"
  echo "   $U → versionCode=${VC_FEED:-غير مقروء}"
  if [ -n "$VC_FEED" ] && [ "$VC_FEED" = "$VC" ]; then FEED_OK=1; fi
done
if [ "$FEED_OK" != "1" ]; then
  echo "!! مفيش فيد عام واحد بيقول vc$VC — النشر بيقف (اللي بينزّل هياخد نسخة قديمة)"
  exit 19
fi
echo "== بوابة الفيد: PASS"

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
