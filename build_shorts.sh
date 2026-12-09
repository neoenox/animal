#!/usr/bin/env bash
# 分割クリップを YouTube Shorts 用に仕上げる（連結 + BGM + ラウドネス）
#
#   ./build_shorts.sh out/最終.mp4 bgm.mp3 clip1.mp4 clip2.mp4 ...
#
# 出力: 1080x1920 / 24fps / 48kHz / 台詞 -16 LUFS 基準 / BGM は台詞の14dB下 / 仕上げ -14 LUFS
set -euo pipefail

OUT="${1:?output path}"; BGM="${2:?bgm path}"; shift 2
[ $# -ge 1 ] || { echo "クリップを1本以上指定する" >&2; exit 1; }

W=1080; H=1920; FPS=24
SCALE="scale=${W}:${H}:flags=lanczos,unsharp=5:5:0.5:5:5:0.0,setsar=1,fps=${FPS}"

inputs=(); vf=""; af=""
i=0
for c in "$@"; do
  [ -f "$c" ] || { echo "クリップが無い: $c" >&2; exit 1; }
  inputs+=(-i "$c")
  vf+="[${i}:v]${SCALE}[v${i}];"
  af+="[${i}:a]aresample=48000[a${i}];"
  i=$((i+1))
done
[ -f "$BGM" ] || { echo "BGMが無い: $BGM" >&2; exit 1; }
inputs+=(-i "$BGM")

TOTAL=0
for c in "$@"; do
  d=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$c")
  TOTAL=$(awk -v a="$TOTAL" -v b="$d" 'BEGIN{print a+b}')
done
TOTAL=$(awk -v t="$TOTAL" 'BEGIN{printf "%.3f", t}')
FO=$(awk -v t="$TOTAL" 'BEGIN{printf "%.2f", t-1.7}')

vcat=""; for j in $(seq 0 $((i-1))); do vcat+="[v${j}]"; done
acat=""; for j in $(seq 0 $((i-1))); do acat+="[a${j}]"; done

FILTER="${vf}${af}${vcat}concat=n=${i}:v=1:a=0[v];${acat}concat=n=${i}:v=0:a=1[d0];"
FILTER+="[d0]loudnorm=I=-16:TP=-2:LRA=11[d];"
FILTER+="[${i}:a]aresample=48000,atrim=0:${TOTAL},asetpts=N/SR/TB,loudnorm=I=-30:TP=-6:LRA=11,afade=t=in:st=0:d=1.5,afade=t=out:st=${FO}:d=1.7[bg];"
FILTER+="[d][bg]amix=inputs=2:duration=first:normalize=0,loudnorm=I=-14:TP=-1.5:LRA=11[a]"

echo "clips=$i  total=${TOTAL}s  output=${OUT}"
if awk -v t="$TOTAL" 'BEGIN{exit !(t>31)}'; then
  echo "警告: ${TOTAL}s は仕様の上限30秒を超えている。1本外すか短いクリップに差し替える。" >&2
fi

ffmpeg -hide_banner -loglevel error -y "${inputs[@]}" -filter_complex "${FILTER}" \
  -map "[v]" -map "[a]" -c:v libx264 -crf 18 -preset medium -pix_fmt yuv420p \
  -c:a aac -b:a 192k -ar 48000 -movflags +faststart "$OUT"

ffprobe -v error -show_entries format=duration,size -of default=nw=1 "$OUT"
ffmpeg -hide_banner -nostats -i "$OUT" -af loudnorm=I=-14:TP=-1.5:print_format=json -f null - 2>&1 \
  | grep -E '"input_i"|"input_tp"' || true
