#!/usr/bin/env bash
# YouTube（どうぶつ談義）へアップロードする。
#
#   ./upload_youtube.sh <file.mp4> --title "サモエドと猫 #Shorts" [--desc "..."] [--privacy public|unlisted|private]
#                        [--authuser N] [--channel "AI談義"] [--schedule "YYYY-MM-DD HH:MM"|"HH:MM"]
#                        [--force] [--precheck-only] [--stop-after-inject]
#
# 前提: ユーザーの Chrome が bsk に接続されていること。
# 背景: bsk upload は Google のページで Chrome の "Not allowed" になるため、
#       ページ内 fetch + DataTransfer でファイルを流し込む（tools/bsk-file-inject.js）。
set -euo pipefail
cd "$(dirname "$0")"
# shellcheck source=config.sh disable=SC1091
source ./config.sh

CHANNEL="$CHANNEL_NAME"
FILE=""; TITLE=""; DESC=""; PRIVACY="public"; STOP_AFTER_INJECT=0; PORT=8736; FORCE=0; PRECHECK_ONLY=0; SCHEDULE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --title) TITLE="${2:?}"; shift 2 ;;
    --desc) DESC="${2:-}"; shift 2 ;;
    --privacy) PRIVACY="${2:?}"; shift 2 ;;
    --authuser) AUTHUSER="${2:?}"; shift 2 ;;
    --port) PORT="${2:?}"; shift 2 ;;
    --force) FORCE=1; shift ;;
    --channel) CHANNEL="${2:?}"; shift 2 ;;
    --channel-id) CHANNEL_ID="${2:?}"; shift 2 ;;
    --schedule) SCHEDULE="${2:?}"; shift 2 ;;
    --precheck-only) PRECHECK_ONLY=1; shift ;;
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

# --- 事前チェック: ショートとして成立する形式か ---------------------------
VW=$(ffprobe -v error -select_streams v:0 -show_entries stream=width -of csv=p=0 "$FILE_ABS" | tr -dc '0-9')
VH=$(ffprobe -v error -select_streams v:0 -show_entries stream=height -of csv=p=0 "$FILE_ABS" | tr -dc '0-9')
VDUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$FILE_ABS" | tr -dc '0-9.')
echo "== 形式: ${VW}x${VH} / ${VDUR}s"
if [ -n "$VW" ] && [ -n "$VH" ] && [ "$VH" -le "$VW" ]; then
  echo "縦型ではない（${VW}x${VH}）。ショートは 9:16 を前提にする" >&2
  [ "$FORCE" = "1" ] || exit 1
fi
if awk -v d="$VDUR" 'BEGIN{exit !(d > 180)}'; then
  echo "180秒超はショートにならない" >&2
  [ "$FORCE" = "1" ] || exit 1
elif awk -v d="$VDUR" 'BEGIN{exit !(d > 60)}'; then
  echo "注意: 60秒を超えている（ショートの推奨外）" >&2
fi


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

# --- チャンネルの取り違え防止 ----------------------------------------------
CHNAME=$(node tools/vom.js "$VOM" channel)
echo "   チャンネル: ${CHNAME:-(不明)}"
if [ -z "$CHNAME" ]; then
  echo "チャンネル名が読めない。ログイン状態を確認する" >&2
  [ "$FORCE" = "1" ] || exit 1
elif [ "$CHANNEL" != "-" ] && [ "$(printf '%s' "$CHNAME" | tr -d '[:space:]')" != "$(printf '%s' "$CHANNEL" | tr -d '[:space:]')" ]; then
  echo "別のチャンネルが開いている: ${CHNAME}（期待: $CHANNEL）" >&2
  echo "Chrome のアカウント/チャンネルを切り替えるか、--authuser を変える。意図的なら --force" >&2
  [ "$FORCE" = "1" ] || exit 1
fi

# --- 既存タイトルとの重複チェック（二重アップロード防止）-------------------
# Studio の一覧はタブ切替が不安定なので、公開チャンネルページから拾う（認証不要）
EXIST=$(curl -sL "https://www.youtube.com/channel/${CHANNEL_ID}/shorts" -H "Accept-Language: ja" 2>/dev/null \
  | node tools/titles.js 2>/dev/null || true)
if [ -z "$EXIST" ]; then
  echo "注意: 既存タイトルを取得できず重複チェックを省略した（--channel-id を確認）" >&2
else
  echo "   既存ショート: $(printf '%s\n' "$EXIST" | grep -c .) 件"
  if grep -Fxq "$TITLE" <<< "$EXIST"; then
    echo "同じタイトルの動画が既にある: $TITLE" >&2
    echo "二重アップロードを避けるため中止した（意図的なら --force）" >&2
    [ "$FORCE" = "1" ] || exit 1
  fi
fi

[ "$PRECHECK_ONLY" = "1" ] && { echo "== precheck-only で終了"; exit 0; }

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

if [ -n "$SCHEDULE" ]; then
  # ---- 予約公開 -------------------------------------------------------------
  WHEN_DATE=""; WHEN_TIME="$SCHEDULE"
  case "$SCHEDULE" in
    *" "*) WHEN_DATE="${SCHEDULE%% *}"; WHEN_TIME="${SCHEDULE##* }" ;;
  esac
  TS="${WHEN_TIME%%:*}"; TS=$(printf '%02d' "$TS" 2>/dev/null || echo "$TS")
  TM="${WHEN_TIME##*:}"; TM=$(printf '%02d' "$TM" 2>/dev/null || echo "$TM")
  WHEN_TIME="${TS}:${TM}"
  echo "== 予約設定 (${WHEN_DATE:-既定日} ${WHEN_TIME})"

  click "$(ref 'radio "公開"')"
  obs
  EX="$(ref 'button "公開" \[ctx: 動画を')"
  [ -n "$EX" ] || { echo "スケジュール欄が見つからない" >&2; exit 1; }
  click "$EX"
  obs
  waitfor 'スケジュールを設定' 30 || true

  # 日付: 指定がある場合だけ、カレンダーの日番号を押す
  if [ -n "$WHEN_DATE" ]; then
    WANT_DAY=$(printf '%s' "$WHEN_DATE" | awk -F- '{print $3}' | sed 's/^0//')
    WANT_LABEL=$(printf '%s' "$WHEN_DATE" | awk -F- '{printf "%s/%s/%s", $1, $2, $3}')
    obs
    if ! has "\"${WANT_LABEL}\""; then
      click "$(ref 'button "20[0-9][0-9]/[0-9]+/[0-9]+"')"
      sleep 2; obs
      DR="$(ref "button \"${WANT_DAY}\" ")"
      [ -n "$DR" ] && click "$DR"
      sleep 2; obs
      has "\"${WANT_LABEL}\"" || echo "注意: 日付を ${WANT_LABEL} にできなかった（Studio の既定日を使う）" >&2
    fi
  fi

  obs
  TIME_FIELD="$(ref 'textbox "[0-9]+:[0-9]+"')"
  [ -n "$TIME_FIELD" ] && fill "$TIME_FIELD" "$WHEN_TIME"
  obs
  BTN="$(ref 'button "スケジュールを設定"')"
  [ -n "$BTN" ] || { echo "スケジュール設定ボタンが見つからない" >&2; exit 1; }
  click "$BTN"

  # 予約ダイアログ（スケジュールされた動画）が出るまで待つ
  waitfor 'スケジュールされた動画' 45 || true
  obs
  URL=$(node tools/vom.js "$VOM" url 2>/dev/null || true)
  [ -n "$URL" ] || { echo "URL が取れない。Studio で予約状態を確認" >&2; exit 1; }
  if has 'スケジュールされた動画'; then
    echo "== 予約完了: $URL（${WHEN_DATE:-既定日} ${WHEN_TIME}）"
  else
    echo "== URL は取れたが予約確認ができない: $URL" >&2
    exit 1
  fi
  exit 0
fi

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
PLAY="?"
for _ in 1 2 3 4 5 6 7 8 9 10; do
  BODY=$(curl -sL "$URL" -H "Accept-Language: ja" 2>/dev/null || true)
  case "$BODY" in
    *'"playabilityStatus":{"status":"OK"'*) PLAY="OK"; break ;;
    *'"status":"UNPLAYABLE"'*) PLAY="UNPLAYABLE"; break ;;
  esac
  sleep 5
  CODE=$(curl -s -o /dev/null -w "%{http_code}" -L "$URL" || echo "000")
done
echo "== 完了: $URL (HTTP $CODE / playability=$PLAY)"
if [ "$PLAY" != "OK" ]; then
  echo "再生確認が取れていない。Studio で公開設定と処理状況を確認する" >&2
  exit 1
fi
