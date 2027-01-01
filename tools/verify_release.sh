#!/usr/bin/env bash
# تحقق مستقل بعد النشر — منفصل عن publish_release.sh عن قصد.
#
#   bash tools/verify_release.sh <version> <vc> <sha256>
#
# السبب: أمر النشر بيعمل خطوات طويلة (رفع + كتابة فيد + انتظار كاش). لو الـtimeout
# قطعه، التحقق مايضيعش معاه — الأمر ده بيتشغّل لوحده في أي وقت وبيرجع كود خطأ
# واضح لو أي شرط مش متحقق.
set -uo pipefail
VERSION="${1:?usage: verify_release.sh <version> <vc> <sha256>}"
VC="${2:?}"
SHA="${3:?}"
REPO="${RELEASE_REPO:-AbdoAlaa2025/ai-community-releases}"
TAG="v$VERSION"
NAME="AiCommunity-$VERSION.apk"
FAIL=0

ok()  { echo "PASS  $*"; }
bad() { echo "::error::$*"; echo "FAIL  $*"; FAIL=1; }

# ١) الإصدار نفسه: منشور مش draft
J="$(curl -fsS --max-time 30 -H "Authorization: Bearer $(cat "${TOKEN_FILE:-/home/sandbox/.vault/github-token-wird-build-2fbf9d/password}")" \
  "https://api.github.com/repos/$REPO/releases/tags/$TAG" 2>/dev/null || true)"
DRAFT="$(printf '%s' "$J" | python3 -c 'import json,sys;print(json.load(sys.stdin).get("draft"))' 2>/dev/null || echo "?")"
[ "$DRAFT" = "False" ] && ok "الإصدار $TAG منشور (مش draft)" || bad "الإصدار $TAG: draft=$DRAFT"

# ٢) اللينك العام بيرجّع 200 وبنفس الحجم والبصمة
TMP="$(mktemp)"
CODE="$(curl -sSL --max-time 120 -o "$TMP" -w '%{http_code}' "https://github.com/$REPO/releases/download/$TAG/$NAME" 2>/dev/null || echo 000)"
GOT_SHA="$(sha256sum "$TMP" 2>/dev/null | cut -d' ' -f1)"
GOT_SIZE="$(stat -c%s "$TMP" 2>/dev/null || echo 0)"
rm -f "$TMP"
[ "$CODE" = "200" ] && ok "لينك الـAPK http=200" || bad "لينك الـAPK http=$CODE"
[ "$GOT_SHA" = "$SHA" ] && ok "بصمة اللينك العام مطابقة ($SHA)" || bad "بصمة اللينك $GOT_SHA مش $SHA"

# ٣) الفيد: كل مصدر على حدة، بالمصدر والرقم
check_feed() {
  local url="$1" what="$2"
  local d vc sha
  d="$(curl -fsS --max-time 25 "$url" 2>/dev/null || true)"
  vc="$(printf '%s' "$d" | python3 -c 'import json,sys;print(json.load(sys.stdin).get("versionCode",""))' 2>/dev/null || true)"
  sha="$(printf '%s' "$d" | python3 -c 'import json,sys;print((json.load(sys.stdin).get("sha256") or "").lower())' 2>/dev/null || true)"
  echo "   $what → versionCode=${vc:-غير مقروء} sha=${sha:0:12}"
  if [ "$vc" = "$VC" ] && [ "$sha" = "$SHA" ]; then ok "$what متزامن"; else bad "$what لسه مش متزامن (vc=${vc:-?})"; fi
}
check_feed "https://raw.githubusercontent.com/$REPO/main/site/version.json" "raw/version.json"
check_feed "https://raw.githubusercontent.com/$REPO/main/site/release.json" "raw/release.json"
check_feed "https://cdn.jsdelivr.net/gh/$REPO@main/site/version.json" "jsdelivr/version.json"
check_feed "https://cdn.jsdelivr.net/gh/$REPO@main/site/release.json" "jsdelivr/release.json"

# ٤) صفحة التحميل — تحذير مش فشل (زي ما اتفقنا)
PJ="$(curl -fsS --max-time 20 "https://aicommunity-updates.pages.dev/version.json" 2>/dev/null || true)"
PV="$(printf '%s' "$PJ" | python3 -c 'import json,sys;print(json.load(sys.stdin).get("versionCode",""))' 2>/dev/null || true)"
if [ "$PV" = "$VC" ]; then ok "صفحة التحميل متزامنة"; else echo "::warning::صفحة التحميل (pages.dev) على vc=${PV:-غير مقروء} مش $VC — تحذير، مش فشل"; fi

echo "VERIFY_RESULT $([ $FAIL -eq 0 ] && echo PASS || echo FAIL)"
exit $FAIL
