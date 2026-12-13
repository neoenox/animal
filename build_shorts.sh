#!/usr/bin/env bash
# 分割クリップを YouTube Shorts 用に仕上げる（無音トリム + 連結 + BGM + ラウドネス + 任意で字幕）
#
#   ./build_shorts.sh out/最終.mp4 bgm.mp3 clip1.mp4 clip2.mp4 ...
#   ./build_shorts.sh out/最終.mp4 bgm.mp3 --sub subs.srt clip1.mp4 clip2.mp4 ...
#
# 既定で、頭の無音（0.6秒以上）と末尾の無音（1.0秒以上）を切る。--no-trim-head / --no-trim-tail で無効化。
# 出力: 1080x1920 / 24fps / 48kHz ステレオ / 台詞 -16 LUFS 基準 / BGM は台詞の14dB下 / 仕上げ -14 LUFS
set -euo pipefail

# ffmpeg / ffprobe が PATH に無い場合の保険（WinGet で入れた既定の場所）
if ! command -v ffmpeg >/dev/null 2>&1 || ! command -v ffprobe >/dev/null 2>&1; then
  _windir="$LOCALAPPDATA/Microsoft/WinGet/Links"
  if command -v cygpath >/dev/null 2>&1 && [ -n "${LOCALAPPDATA:-}" ]; then
    _windir="$(cygpath -u "$LOCALAPPDATA")/Microsoft/WinGet/Links"
  fi
  for d in "$_windir" "/c/Program Files/ffmpeg/bin"; do
    if [ -x "$d/ffmpeg.exe" ] || [ -x "$d/ffmpeg" ]; then export PATH="$d:$PATH"; break; fi
  done
fi
command -v ffmpeg >/dev/null 2>&1 || { echo "ffmpeg が見つからない（PATH を確認）" >&2; exit 1; }
command -v ffprobe >/dev/null 2>&1 || { echo "ffprobe が見つからない（PATH を確認）" >&2; exit 1; }

SUBS=""; SUB_SIZE=64; EMIT_CUTS=""
TRIM_HEAD=1; TRIM_HEAD_MIN=0.50; TRIM_HEAD_KEEP=0.15
TRIM_TAIL=1; TRIM_TAIL_MIN=0.70; TRIM_TAIL_KEEP=0.30
ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --sub) SUBS="${2:?}"; shift 2 ;;
    --sub-size) SUB_SIZE="${2:?}"; shift 2 ;;
    --no-trim-head) TRIM_HEAD=0; shift ;;
    --no-trim-tail) TRIM_TAIL=0; shift ;;
    --emit-cuts) EMIT_CUTS="${2:?}"; shift 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done

OUT="${ARGS[0]:?output path}"; BGM="${ARGS[1]:?bgm path}"
CLIPS=("${ARGS[@]:2}")
[ ${#CLIPS[@]} -ge 1 ] || { echo "クリップを1本以上指定する" >&2; exit 1; }

MAX_SEC="${MAX_SEC:-40}"
W=1080; H=1920; FPS=24
SCALE="scale=${W}:${H}:flags=lanczos,unsharp=5:5:0.5:5:5:0.0,setsar=1,fps=${FPS}"
ASTD="aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo"

# 字幕はパスをフィルタ文字列に書くとエスケープで壊れるので、単純名でコピーする
SUB_TMP=""
if [ -n "$SUBS" ]; then
  [ -f "$SUBS" ] || { echo "字幕が無い: $SUBS" >&2; exit 1; }
  SUB_TMP=".sub_tmp.$$.ass"
  case "$SUBS" in
    *.ass) cp "$SUBS" "$SUB_TMP" ;;
    *)
      grep -q -- '-->' "$SUBS" || { echo "SRT形式ではない（--> が無い）: $SUBS" >&2; exit 1; }
      node tools/srt2ass.js "$SUBS" "$SUB_SIZE" > "$SUB_TMP" || { echo "SRTの変換に失敗: $SUBS" >&2; exit 1; }
      ;;
  esac
  trap 'rm -f "$SUB_TMP"' EXIT
  echo "subtitles: $SUBS（サイズ ${SUB_SIZE}px）"
fi

# 頭の無音の長さ（silencedetect のログから拾う）
lead_silence() {
  awk '
    /silence_start:/ { l=$0; sub(/.*silence_start: */, "", l); split(l, a, " "); if (a[1]+0 == 0) p=1 }
    /silence_end:/   { l=$0; sub(/.*silence_end: */, "", l);   split(l, a, " "); if (p == 1) { print a[1]; p=0 } }
  ' | head -1
}

# 末尾の無音の長さ
tail_silence() {
  # EOF が無音のときだけ末尾無音とみなす（silence_end が尺とほぼ同じ場合も含む）
awk -v d="${1}" '
    /silence_start:/ { l=$0; sub(/.*silence_start: */, "", l); split(l, a, " "); start=a[1]; in_sil=1; endv="" }
    /silence_end:/   { l=$0; sub(/.*silence_end: */, "", l); split(l, a, " "); endv=a[1]; in_sil=0 }
    END {
      t = 0
      if (in_sil == 1 && start != "") t = d - start
      else if (endv != "" && (endv + 0) >= (d - 0.05)) t = d - start
      if (t > 0) printf "%.2f", t; else print "0"
    }
  '
}

# --- 事前チェック（映像/音声の有無と尺）------------------------------------
inputs=(); vf=""; af=""; DURS=()
CUT_START=0
if [ -n "$EMIT_CUTS" ]; then : > "$EMIT_CUTS"; fi
i=0
for c in "${CLIPS[@]}"; do
  [ -f "$c" ] || { echo "クリップが無い: $c" >&2; exit 1; }
  kinds=$(ffprobe -v error -show_entries stream=codec_type -of csv=p=0 "$c" | sort -u | tr '\n' ' ')
  case "$kinds" in
    *video*) ;;
    *) echo "映像ストリームが無い: $c" >&2; exit 1 ;;
  esac
  case "$kinds" in
    *audio*) ;;
    *) echo "音声ストリームが無い: $c（無音トラックを入れるか、音声付きで再生成する）" >&2; exit 1 ;;
  esac

  src=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$c")
  lead=0; tailcut=0
  sd=$(ffmpeg -hide_banner -nostats -i "$c" -af silencedetect=noise=-35dB:d=0.4 -f null - 2>&1 || true)

  if [ "$TRIM_HEAD" = "1" ]; then
    lead=$(printf '%s\n' "$sd" | lead_silence)
    [ -n "$lead" ] || lead=0
    if awk -v l="$lead" -v m="$TRIM_HEAD_MIN" 'BEGIN{exit !(l>=m)}'; then
      lead=$(awk -v l="$lead" -v k="$TRIM_HEAD_KEEP" 'BEGIN{printf "%.2f", l-k}')
    else
      lead=0
    fi
  fi

  if [ "$TRIM_TAIL" = "1" ]; then
    t=$(printf '%s\n' "$sd" | tail_silence "$src")
    if awk -v t="$t" -v m="$TRIM_TAIL_MIN" 'BEGIN{exit !(t>=m)}'; then
      tailcut=$(awk -v t="$t" -v k="$TRIM_TAIL_KEEP" 'BEGIN{printf "%.2f", t-k}')
    fi
  fi

  if [ "$lead" != "0" ] || [ "$tailcut" != "0" ]; then
    echo "  trim 頭${lead}s / 末尾${tailcut}s: $(basename "$c")"
  fi

  d=$(awk -v s="$src" -v l="$lead" -v t="$tailcut" 'BEGIN{printf "%.3f", s-l-t}')
  DURS+=("$d")
  if [ -n "$EMIT_CUTS" ]; then printf '%d,%s,%s\n' "$i" "$(awk -v t="$CUT_START" 'BEGIN{printf "%.3f", t}')" "$d" >> "$EMIT_CUTS"; fi
  CUT_START=$(awk -v a="$CUT_START" -v d="$d" 'BEGIN{printf "%.3f", a+d}')
  inputs+=(-i "$c")
  if [ "$lead" != "0" ] || [ "$tailcut" != "0" ]; then
    endsrc=$(awk -v s="$src" -v t="$tailcut" 'BEGIN{printf "%.3f", s-t}')
    vf+="[${i}:v]trim=start=${lead}:end=${endsrc},setpts=PTS-STARTPTS,${SCALE}[v${i}];"
    af+="[${i}:a]${ASTD},atrim=start=${lead}:end=${endsrc},asetpts=PTS-STARTPTS[a${i}];"
  else
    vf+="[${i}:v]${SCALE}[v${i}];"
    af+="[${i}:a]${ASTD}[a${i}];"
  fi
  i=$((i+1))
done
[ -f "$BGM" ] || { echo "BGMが無い: $BGM" >&2; exit 1; }
inputs+=(-i "$BGM")

TOTAL=0
for d in "${DURS[@]}"; do
  TOTAL=$(awk -v a="$TOTAL" -v b="$d" 'BEGIN{print a+b}')
done
TOTAL=$(awk -v t="$TOTAL" 'BEGIN{printf "%.3f", t}')
FADEOUT=$(awk -v t="$TOTAL" 'BEGIN{printf "%.2f", t-1.7}')

# --- 尺の確認 -------------------------------------------------------------
if awk -v t="$TOTAL" -v m="$MAX_SEC" 'BEGIN{exit !(t>m)}'; then
  {
    echo "警告: ${TOTAL}s は上限${MAX_SEC}秒を超えている（クリップは削っていない）。"
    n=0
    for d in "${DURS[@]}"; do
      n=$((n+1))
      printf '  %d本目: %.2fs\n' "$n" "$d"
    done
    found=0
    n=0
    for d in "${DURS[@]}"; do
      n=$((n+1))
      rem=$(awk -v t="$TOTAL" -v x="$d" 'BEGIN{printf "%.2f", t-x}')
      if awk -v r="$rem" -v m="$MAX_SEC" 'BEGIN{exit !(r<=m)}'; then
        printf '  案: %d本目を外すと %ss（${MAX_SEC}秒以内）\n' "$n" "$rem"
        found=1
      fi
    done
    if [ "$found" = "0" ]; then
      echo "  案: 1本外しても収まらない。短いクリップに差し替えるか尺を詰める。"
    fi
  } >&2
elif awk -v t="$TOTAL" 'BEGIN{exit !(t<15)}'; then
  echo "注意: ${TOTAL}s は仕様の下限15秒を下回る。クリップを足すか尺を伸ばす。" >&2
fi

vcat=""; for j in $(seq 0 $((i-1))); do vcat+="[v${j}]"; done
acat=""; for j in $(seq 0 $((i-1))); do acat+="[a${j}]"; done

if [ -n "$SUB_TMP" ]; then
  VOUT="[vsub]"
  SUBCHAIN="[v]ass=${SUB_TMP}[vsub];"
else
  VOUT="[v]"
  SUBCHAIN=""
fi

FILTER="${vf}${af}${vcat}concat=n=${i}:v=1:a=0[v];${SUBCHAIN}${acat}concat=n=${i}:v=0:a=1[d0];"
FILTER+="[d0]loudnorm=I=-16:TP=-2:LRA=11[d];"
FILTER+="[${i}:a]${ASTD},atrim=0:${TOTAL},asetpts=N/SR/TB,loudnorm=I=-30:TP=-6:LRA=11,afade=t=in:st=0:d=1.5,afade=t=out:st=${FADEOUT}:d=1.7[bg];"
FILTER+="[d][bg]amix=inputs=2:duration=first:normalize=0,aformat=channel_layouts=stereo,loudnorm=I=-14:TP=-1.5:LRA=11[a]"

echo "clips=$i  total=${TOTAL}s  output=${OUT}${SUB_TMP:+  (字幕あり)}"

ffmpeg -hide_banner -loglevel error -y "${inputs[@]}" -filter_complex "${FILTER}" \
  -map "${VOUT}" -map "[a]" -c:v libx264 -crf 18 -preset medium -pix_fmt yuv420p \
  -c:a aac -b:a 192k -ar 48000 -ac 2 -movflags +faststart "$OUT"

ffprobe -v error -show_entries format=duration,size -of default=nw=1 "$OUT"

# --- 最終ラウドネス合わせ（単パス loudnorm のズレを詰める）-------------------
I0=$(ffmpeg -hide_banner -nostats -i "$OUT" -af loudnorm=I=-14:print_format=json -f null - 2>&1 \
  | sed -n 's/.*"input_i" *: *"\([-0-9.]*\)".*/\1/p' | head -1)
if [ -n "$I0" ]; then
  NEED=$(awk -v i="$I0" 'BEGIN{d=-14-i; if(d<0)d=-d; print (d>0.4)?1:0}')
  if [ "$NEED" = "1" ]; then
    GAIN=$(awk -v i="$I0" 'BEGIN{printf "%.2f", -14-i}')
    echo "  ラウドネス調整: ${I0} LUFS -> -14 LUFS (${GAIN}dB)"
    TMPOUT=".norm.$$.mp4"
    ffmpeg -hide_banner -loglevel error -y -i "$OUT" -c:v copy \
      -af "volume=${GAIN}dB,alimiter=limit=0.84:attack=5:release=100:level=false" \
      -c:a aac -b:a 192k -movflags +faststart "$TMPOUT" && mv "$TMPOUT" "$OUT"
  fi
fi

# --- 仕上がりの検収（-14 LUFS / TP -1.5 を狙う）----------------------------
MEAS=$(ffmpeg -hide_banner -nostats -i "$OUT" -af loudnorm=I=-14:TP=-1.5:print_format=json -f null - 2>&1 || true)
I=$(printf '%s\n' "$MEAS" | sed -n 's/.*"input_i" *: *"\([-0-9.]*\)".*/\1/p' | head -1)
TP=$(printf '%s\n' "$MEAS" | sed -n 's/.*"input_tp" *: *"\([-0-9.]*\)".*/\1/p' | head -1)
if [ -n "$I" ] && [ -n "$TP" ]; then
  echo "仕上がり: ${I} LUFS / TP ${TP} dBTP"
  if awk -v i="$I" -v tp="$TP" 'BEGIN{exit !(i>=-15 && i<=-13 && tp<=-1.0)}'; then
    echo "検収: OK（-14±1 LUFS / TP -1.5 目安）"
  else
    echo "検収: 要確認（目標は -14 LUFS / TP -1.5）" >&2
  fi
else
  echo "検収: ラウドネスを測れなかった" >&2
fi
