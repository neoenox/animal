#!/usr/bin/env bash
# 分割クリップ -> 連結 + BGM -> YouTube 公開までを1コマンドで。
#
#   ./publish.sh out/今日.mp4 --bgm BGM.mp3 --title "サモエドと猫 #Shorts" out/clip1.mp4 out/clip2.mp4 ...
#                 [--desc "..."] [--privacy public|unlisted|private] [--sub subs.srt] [--build-only]
#
# 説明文を省略すると既定のクレジット文を使う（BGM: 魔王魂「パピー」）。
set -euo pipefail
cd "$(dirname "$0")"

OUT=""; BGM=""; TITLE=""; DESC=""; PRIVACY="public"; BUILD_ONLY=0; AUTHUSER=""; CHANNEL=""; SUB=""; CLIPS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --bgm) BGM="${2:?}"; shift 2 ;;
    --title) TITLE="${2:?}"; shift 2 ;;
    --desc) DESC="${2:-}"; shift 2 ;;
    --privacy) PRIVACY="${2:?}"; shift 2 ;;
    --authuser) AUTHUSER="${2:?}"; shift 2 ;;
    --channel) CHANNEL="${2:?}"; shift 2 ;;
    --sub) SUB="${2:?}"; shift 2 ;;
    --build-only) BUILD_ONLY=1; shift ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) if [ -z "$OUT" ]; then OUT="$1"; else CLIPS+=("$1"); fi; shift ;;
  esac
done
[ -n "$OUT" ] || { echo "usage: ./publish.sh out/final.mp4 --bgm BGM.mp3 --title '...' clip1.mp4 ..." >&2; exit 2; }
[ ${#CLIPS[@]} -ge 1 ] || { echo "クリップが無い" >&2; exit 2; }
[ -n "$BGM" ] || { echo "--bgm が必要" >&2; exit 2; }

DEFAULT_DESC='音楽：魔王魂「パピー」 https://maou.audio/bgm_piano06/ #Shorts #どうぶつ談義'
[ -n "$DESC" ] || DESC="$DEFAULT_DESC"

mkdir -p "$(dirname "$OUT")"
BUILD_ARGS=()
[ -n "$SUB" ] && BUILD_ARGS+=(--sub "$SUB")
./build_shorts.sh "$OUT" "$BGM" "${BUILD_ARGS[@]}" "${CLIPS[@]}"

if [ "$BUILD_ONLY" = "1" ]; then
  echo "== build-only で終了: $OUT"
  exit 0
fi

[ -n "$TITLE" ] || { echo "--title が必要（アップロードする場合）" >&2; exit 2; }
EXTRA=()
[ -n "$AUTHUSER" ] && EXTRA+=(--authuser "$AUTHUSER")
[ -n "$CHANNEL" ] && EXTRA+=(--channel "$CHANNEL")
./upload_youtube.sh "$OUT" --title "$TITLE" --desc "$DESC" --privacy "$PRIVACY" "${EXTRA[@]}"
