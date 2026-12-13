#!/usr/bin/env bash
# クリップを結合する前に、中だるみ・冒頭の間・尺の偏りを機械的に検出する。
#   ./tools/check_clips.sh clip1.mp4 clip2.mp4 ...
#
# 判定の目安（2026-12-10 の戦略）:
#   頭の無音 0.5秒以上 -> 冒頭で止まってもらえない（引きが弱い）
#   末尾の無音 1.0秒以上 -> 次のクリップへつながらない（間延び）
#   尺が 8秒±1.5秒 から外れる -> テンポが崩れやすい
set -euo pipefail
cd "$(dirname "$0")/.."

[ $# -ge 1 ] || { echo "usage: ./tools/check_clips.sh clip1.mp4 ..." >&2; exit 2; }

WARN=0
printf '%-28s %7s %7s %7s %7s  %s\n' "clip" "len" "head" "tail" "LUFS" "判定"

for c in "$@"; do
  [ -f "$c" ] || { echo "クリップが無い: $c" >&2; exit 1; }
  dur=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$c" | tr -dc '0-9.')
  sil=$(ffmpeg -hide_banner -nostats -i "$c" -af silencedetect=noise=-35dB:d=0.4 -f null - 2>&1 || true)
  i=$(ffmpeg -hide_banner -nostats -i "$c" -af loudnorm=I=-16:print_format=json -f null - 2>&1 \
      | sed -n 's/.*"input_i" *: *"\([-0-9.]*\)".*/\1/p' | head -1)

  # 先頭が無音で始まるなら、その長さ（silencedetect の行からラベル基準で拾う）
  head=$(printf '%s\n' "$sil" | awk '
    /silence_start:/ { l=$0; sub(/.*silence_start: */,"",l); split(l,a," "); if (a[1]+0==0) pending=1 }
    /silence_end:/ { l=$0; sub(/.*silence_end: */,"",l); split(l,a," "); if (pending==1) { print a[1]; pending=0 } }
    END { if (pending==1) print "999" }')
  # 末尾の無音
  # EOF が無音のときだけ末尾無音とみなす
  tail=$(printf '%s\n' "$sil" | awk -v d="$dur" '
    /silence_start:/ { l=$0; sub(/.*silence_start: */,"",l); split(l,a," "); start=a[1]; in_sil=1; endv="" }
    /silence_end:/   { l=$0; sub(/.*silence_end: */,"",l); split(l,a," "); endv=a[1]; in_sil=0 }
    END {
      t=0
      if (in_sil==1 && start!="") t=d-start
      else if (endv!="" && (endv+0)>=(d-0.05)) t=d-start
      if (t>0) printf "%.2f", t; else print "0"
    }')

  verdict=""
  if awk -v h="${head:-0}" 'BEGIN{exit !(h>=0.5)}'; then
    verdict+="頭の間 "
    WARN=1
  fi
  if awk -v t="${tail:-0}" 'BEGIN{exit !(t>=1.0)}'; then
    verdict+="末尾が無音 "
    WARN=1
  fi
  if awk -v d="$dur" 'BEGIN{e=d-8; if(e<0)e=-e; exit !(e>1.5)}'; then
    verdict+="尺が8秒から外れ "
    WARN=1
  fi
  [ -z "$verdict" ] && verdict="ok"

  printf '%-28s %7.2f %7.2f %7.2f %7s  %s\n' "$(basename "$c")" "$dur" "${head:-0}" "${tail:-0}" "${i:-?}" "$verdict"
done

if [ "$WARN" = "1" ]; then
  echo
  echo "警告あり: 冒頭の間・末尾の無音・尺の偏りは中だるみの原因になる（戦略: 各クリップ末尾2秒に次の引き）。" >&2
  exit 1
fi
echo
echo "検収: 問題なし（冒頭0.5秒未満 / 末尾1.0秒未満 / 尺8秒±1.5秒）"
