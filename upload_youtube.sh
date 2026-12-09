#!/usr/bin/env bash
# YouTube（どうぶつ談義）へアップロードする。
#
#   ./upload_youtube.sh <file.mp4> --title "サモエドと猫 #Shorts" [--desc "..."] [--privacy public|unlisted|private]
#                        [--authuser 4] [--stop-after-inject]
#
# 前提: ユーザーの Chrome が bsk に接続されていること。
# 背景: bsk upload は Google のページで Chrome の "Not allowed" になるため、
#       ページ内 fetch + DataTransfer でファイルを流し込む（tools/bsk-file-inject.js）。
set -euo pipefail
cd "$(dirname "$0")"

FILE=""; TITLE=""; DESC=""; PRIVACY="public"; AUTHUSER=4; STOP_AFTER_INJECT=0; PORT=8765
while [ $# -gt 0 ]; do
  case "$1" in
    --title) TITLE="${2:?}"; shift 2 ;;
    --desc) DESC="${2:-}"; shift 2 ;;
    --privacy) PRIVACY="${2:?}"; shift 2 ;;
    --authuser) AUTHUSER="${2:?}"; shift 2 ;;
    --port) PORT="${2:?}"; shift 2 ;;
    --stop-after-inject) STOP_AFTER_INJECT=1; shift ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) FILE="$1"; shift ;;
  esac
done
[ -f "$FILE" ] || { echo "ファイルが無い: $FILE" >&2; exit 1; }
[ -n "$TITLE" ] || { echo "--title が必要" >&2; exit 1; }
FILE_ABS=$(cd "$(dirname "$FILE")" && pwd)/$(basename "$FILE")
DIR=$(dirname "$FILE_ABS"); BASE=$(basename "$FILE_ABS")

case "$PRIVACY" in
  public) PRIV_LABEL="公開" ;;
  unlisted) PRIV_LABEL="限定公開" ;;
  private) PRIV_LABEL="非公開" ;;
  *) echo "--privacy は public|unlisted|private" >&2; exit 2 ;;
esac

TMP=$(mktemp -d)
SRV_PID=""
cleanup() {
  [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null || true
  rm -rf "$TMP"
}
trap cleanup EXIT

VOM="$TMP/v.json"
obs() { bsk observe --json > "$VOM" 2>/dev/null || true; }
ref() { node tools/vom.js "$VOM" ref "$1" 2>/dev/null || true; }
has() { node tools/vom.js "$VOM" has "$1" 2>/dev/null; }
waitfor() {
  local pat="$1" limit="${2:-60}" i=0
  while [ "$i" -lt "$limit" ]; do
    obs
    if has "$pat"; then return 0; fi
    sleep 2; i=$((i+2))
  done
  return 1
}
click() { [ -n "${1:-}" ] || return 1; bsk step --action click --params "{\"ref\":\"$1\"}" >/dev/null 2>&1 || true; sleep 1; }
fill() {
  local p
  p=$(node -e 'const [r,v]=process.argv.slice(1);process.stdout.write(JSON.stringify({ref:r,value:v}))' "$1" "$2")
  bsk step --action fill --params "$p" >/dev/null 2>&1 || true
  sleep 1
}

echo "== Studio を開く (authuser=$AUTHUSER)"
bsk close >/dev/null 2>&1 || true
bsk open "https://studio.youtube.com/?authuser=$AUTHUSER" >/dev/null 2>&1 || true
waitfor "動画をアップロード" 60 || { echo "Studio のダッシュボードが出ない。Chrome のログイン/チャンネルを確認" >&2; exit 1; }

R=$(ref 'button "動画をアップロード"')
if [ -z "$R" ]; then
  click "$(ref 'button "作成"')"
  obs
  R=$(ref 'menuitem "動画をアップロード"')
fi
[ -n "$R" ] || R=$(ref 'button "アップロードする動画ファイルをドラッグ')
[ -n "$R" ] || { echo "アップロードボタンが見つからない" >&2; exit 1; }
echo "== アップロードダイアログを開く ($R)"
click "$R"
waitfor "ファイルを選択|ドラッグ" 60 || { echo "ダイアログが開かない" >&2; exit 1; }

echo "== ファイルを注入 ($BASE)"
node tools/file-server.js "$DIR" "$PORT" > "$TMP/srv.log" 2>&1 &
SRV_PID=$!
sleep 1
sed -e "s|final_5clips_1080x1920_bgm.mp4|$BASE|g" -e "s|8765|$PORT|g" tools/bsk-file-inject.js > "$TMP/inject.js"
OBS=$(bsk cooperate sync --json 2>/dev/null | node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>{try{console.log(JSON.parse(s).observation_id)}catch(e){}})")
[ -n "$OBS" ] || { echo "observation_id が取れない" >&2; exit 1; }
RES=$(bsk evaluate "$(cat "$TMP/inject.js")" --observation "$OBS" 2>&1 | tr '\n' ' ')
case "$RES" in
  *INJECTED*) echo "   $RES" ;;
  *) echo "注入に失敗: $RES" >&2; exit 1 ;;
esac

if [ "$STOP_AFTER_INJECT" = "1" ]; then
  waitfor "アップロード中|アップロードしています|タイトル（必須）" 40 && echo "   受け付けを確認（テストなので中止）"
  click "$(ref 'button "閉じる"')"
  echo "== stop-after-inject で終了"
  exit 0
fi

waitfor "タイトル（必須）" 120 || { echo "詳細フォームが出ない" >&2; exit 1; }

echo "== メタデータ"
fill "$(ref 'textbox "動画について説明するタイトル')" "$TITLE"
if [ -n "$DESC" ]; then fill "$(ref 'textbox "視聴者に向けて動画の内容')" "$DESC"; fi
click "$(ref 'radio "いいえ、子ども向けではありません"')"

echo "== 公開設定まで進む"
obs
for _ in 1 2 3 4 5; do
  if has 'tab "公開設定"[^"]*\[selected\]' || has 'tab "公開設定" \[ctx:[^]]*\[selected\]'; then break; fi
  click "$(ref 'button "次へ"')"
  obs
done
has 'tab "公開設定"' || { echo "公開設定タブに到達できない" >&2; exit 1; }

click "$(ref "radio \"$PRIV_LABEL\"")"
obs
PUB=$(ref 'button "公開"')
[ -n "$PUB" ] || PUB=$(ref 'button "保存"')
[ -n "$PUB" ] || { echo "保存/公開ボタンが見つからない" >&2; exit 1; }
echo "== 公開 ($PUB)"
click "$PUB"

for _ in 1 2 3 4 5 6 7 8 9 10; do
  sleep 3; obs
  URL=$(node tools/vom.js "$VOM" url 2>/dev/null || true)
  if [ -n "$URL" ]; then break; fi
  # 確認ダイアログが出た場合
  C=$(ref 'button "公開する"'); [ -n "$C" ] && click "$C"
done
[ -n "$URL" ] || { echo "URL が取れない。Studio で状態を確認" >&2; exit 1; }

CODE=$(curl -s -o /dev/null -w "%{http_code}" -L "$URL" || echo "000")
echo "== 完了: $URL (HTTP $CODE)"
