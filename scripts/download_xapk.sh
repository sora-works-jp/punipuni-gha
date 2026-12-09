#!/usr/bin/env bash
# ぷにぷに 4.179.0 の XAPK をワークフロー内で取得するスクリプト。
#
# APK 本体はリポジトリに含めない（base 74MB + arm64 split 90MB で git に不向き）。
#
# 取得方式（優先順）:
#   1. 環境変数 XAPK_URL があればそこから直接ダウンロード
#   2. 環境変数 XAPK_SOURCE=release の場合、GitHub Release アセットから取得
#      （gh release download、要 GITHUB_TOKEN。手順は README「フォールバック」参照）
#   3. 既定: APKCombo 経由（前回の静的解析で実際に取得できた手順の再現）
#      - ダウンロードページ: https://apkcombo.com/ぷにぷに/com.Level5.YWP/download/apk
#      - ページ内のフォームを POST して中間リンク → CDN リンクを辿る
#      - APKCombo 側の仕様変更で再現できないことがある。その場合は 1 か 2 を使う。
#
# どの方式でも、取得後に SHA-256 を照合する（APKPure 掲載値と一致した実績値）。
# 照合に失敗したら別バージョン／改変の可能性があるためエラーで止める。
#
# 使い方: scripts/download_xapk.sh [出力先パス]   既定: ./punipuni_4.179.0.xapk
set -euo pipefail

OUT="${1:-./punipuni_4.179.0.xapk}"
EXPECTED_SHA256="1b25b1644bd5e73fa487b85e0a9c6fe376d49b8b2748e5ca347f140945487bc5"
UA="Mozilla/5.0 (X11; Linux aarch64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT

download_release() {
  local tag="${XAPK_RELEASE_TAG:-apk-4.179.0}"
  echo "[download] GitHub Release (tag=$tag) から取得します"
  gh release download "$tag" --pattern "punipuni_4.179.0.xapk" --output "$OUT"
}

download_apkcombo() {
  local page_url="https://apkcombo.com/%E3%81%B7%E3%81%AB%E3%81%B7%E3%81%AB/com.Level5.YWP/download/apk"
  echo "[download] APKCombo ダウンロードページを取得: $page_url"
  curl -sL -A "$UA" -c "$WORKDIR/cookies.txt" "$page_url" -o "$WORKDIR/page.html"

  # APKCombo のフォームはチェック用トークンを含む hidden input を持つことがある。
  # hidden input を全部拾って POST する（前回取得時の手順の再現）。
  local post_data
  post_data="$(python3 - "$WORKDIR/page.html" <<'PY'
import re, sys, urllib.parse
html = open(sys.argv[1], encoding="utf-8", errors="replace").read()
fields = re.findall(r'<input[^>]+type="hidden"[^>]*>', html)
pairs = []
for f in fields:
    name = re.search(r'name="([^"]+)"', f)
    value = re.search(r'value="([^"]*)"', f)
    if name:
        pairs.append((name.group(1), value.group(1) if value else ""))
print(urllib.parse.urlencode(pairs))
PY
)"
  echo "[download] フォーム POST (fields: ${post_data:+あり})"
  curl -sL -A "$UA" -b "$WORKDIR/cookies.txt" -c "$WORKDIR/cookies.txt" \
    -X POST --data "$post_data" "$page_url" -o "$WORKDIR/step2.html"

  # 中間ページ／最終ページから .xapk / .apk の CDN リンクを抽出する
  local cdn_url
  cdn_url="$(grep -oE 'https?://[^"'"'"' ]+\.(xapk|apk)(\?[^"'"'"' ]*)?' "$WORKDIR/step2.html" | head -1 || true)"
  if [ -z "$cdn_url" ]; then
    echo "[download] ERROR: APKCombo ページからダウンロードリンクを抽出できませんでした" >&2
    echo "APKCombo 側の仕様が変わった可能性があります。README のフォールバック" >&2
    echo "（Release アセット / XAPK_URL）を参照してください。" >&2
    exit 1
  fi
  echo "[download] CDN リンクからダウンロード中..."
  curl -sL -A "$UA" -b "$WORKDIR/cookies.txt" -e "$page_url" "$cdn_url" -o "$OUT"
}

if [ -n "${XAPK_URL:-}" ]; then
  echo "[download] XAPK_URL から直接取得: $XAPK_URL"
  curl -sL -A "$UA" "$XAPK_URL" -o "$OUT"
elif [ "${XAPK_SOURCE:-apkcombo}" = "release" ]; then
  download_release
else
  download_apkcombo
fi

echo "[download] SHA-256 照合..."
ACTUAL="$(sha256sum "$OUT" | awk '{print $1}')"
echo "  expected: $EXPECTED_SHA256"
echo "  actual  : $ACTUAL"
if [ "$ACTUAL" != "$EXPECTED_SHA256" ]; then
  echo "[download] ERROR: ハッシュ不一致。対象バージョンと異なるか改変の可能性があります" >&2
  exit 1
fi

# XAPK を展開し、split 一覧を表示（呼び出し側で install-multiple に使う）
mkdir -p "$(dirname "$OUT")/xapk_extracted"
unzip -o -q "$OUT" -d "$(dirname "$OUT")/xapk_extracted"
ls -lh "$(dirname "$OUT")/xapk_extracted"
echo "[download] OK: $OUT"
