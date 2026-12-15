#!/usr/bin/env bash
# cuts.txt 의 구간을 잘라 자막·페이드를 넣고 하나의 시연 영상으로 잇는다.
# 줄 형식: <raw/ 안의 파일명>  <시작>  <끝>  [자막...]   (# 으로 시작하면 주석)
# 앞 구간과 같은 파일에서 끝난 시각 그대로 이어지는 구간은 페이드 없이 붙여,
# 한 장면 안에서 자막만 바꿀 수 있다.
set -euo pipefail
cd "$(dirname "$0")"

FFMPEG="${FFMPEG:-ffmpeg}"
FFPROBE="${FFPROBE:-ffprobe}"
CUTS="${1:-cuts.txt}"
OUT="out/Untrodden_시연영상.mp4"
FONT="${FONT:-C\\:/Windows/Fonts/malgunbd.ttf}"
FADE=0.25
CAP_SEC="${CAP_SEC:-4.5}"  # 자막을 보여 주는 최대 초(구간이 더 짧으면 구간 끝까지)
HOLD="${HOLD:-3}"          # 마지막 구간의 마지막 화면을 멈춰 보여 줄 초

[ -f "$CUTS" ] || { echo "$CUTS 가 없습니다. README.md 3번을 참고해 만드세요."; exit 1; }
mkdir -p out tmp
rm -f tmp/part_*.mp4 tmp/cap_*.txt tmp/list.txt

to_sec() { # mm:ss, hh:mm:ss, 초 → 초
  awk -F: '{ s=0; for(i=1;i<=NF;i++) s=s*60+$i; printf "%.3f", s }' <<<"$1"
}

# 먼저 모든 줄을 읽어 둔다(앞뒤 구간이 이어지는지 알아야 하므로).
files=(); starts=(); ends=(); caps=()
while IFS= read -r line || [ -n "$line" ]; do
  line="${line%$'\r'}"
  [[ -z "${line// }" || "$line" =~ ^[[:space:]]*# ]] && continue
  read -r file start end caption <<<"$line"
  [ -f "raw/$file" ] || { echo "raw/$file 이 없습니다."; exit 1; }
  files+=("$file"); starts+=("$(to_sec "$start")"); ends+=("$(to_sec "$end")"); caps+=("${caption:-}")
done < "$CUTS"
total=${#files[@]}
[ "$total" -gt 0 ] || { echo "$CUTS 에 구간이 없습니다."; exit 1; }

joined() { # $1 구간이 바로 앞 구간에서 끊김 없이 이어지는가
  local i=$1
  [ "$i" -gt 0 ] && [ "${files[$i]}" = "${files[$((i-1))]}" ] && \
    awk -v a="${ends[$((i-1))]}" -v b="${starts[$i]}" 'BEGIN{exit !(a==b)}'
}

for ((i=0; i<total; i++)); do
  file=${files[$i]}; s=${starts[$i]}; e=${ends[$i]}; caption=${caps[$i]}
  n=$((i+1)); part=$(printf "tmp/part_%02d.mp4" "$n")
  src_dur=$(awk -v a="$s" -v b="$e" 'BEGIN{printf "%.3f", b-a}')

  hold=0
  [ "$n" -eq "$total" ] && hold=$HOLD
  dur=$(awk -v d="$src_dur" -v h="$hold" 'BEGIN{printf "%.3f", d+h}')
  fo=$(awk -v d="$dur" -v f="$FADE" 'BEGIN{printf "%.3f", d-f}')

  fade_in=1; fade_out=1
  joined "$i" && fade_in=0
  [ "$n" -lt "$total" ] && joined "$n" && fade_out=0

  vf="scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:(ow-iw)/2:(oh-ih)/2:color=0x132238,fps=30,format=yuv420p"
  [ "$hold" != "0" ] && vf="$vf,tpad=stop_mode=clone:stop_duration=$hold"
  [ "$fade_in" = 1 ] && vf="$vf,fade=t=in:st=0:d=$FADE"
  [ "$fade_out" = 1 ] && vf="$vf,fade=t=out:st=$fo:d=$FADE"
  if [ -n "$caption" ]; then
    printf '%s' "$caption" > "tmp/cap_$n.txt"
    vf="$vf,drawtext=fontfile='$FONT':textfile=tmp/cap_$n.txt:fontsize=42:fontcolor=white:box=1:boxcolor=0x132238@0.75:boxborderw=18:x=(w-tw)/2:y=h-130:enable='lt(t,$CAP_SEC)'"
  fi

  # 게임 소리가 있으면 쓰고, 없으면 무음 트랙을 넣어 이어 붙일 때 형식을 맞춘다.
  if [ -n "$("$FFPROBE" -v error -select_streams a -show_entries stream=index -of csv=p=0 "raw/$file")" ]; then
    af="[0:a]aresample=48000,aformat=channel_layouts=stereo,apad=whole_dur=$dur"
    [ "$fade_in" = 1 ] && af="$af,afade=t=in:st=0:d=$FADE"
    [ "$fade_out" = 1 ] && af="$af,afade=t=out:st=$fo:d=$FADE"
    af="$af[a]"
  else
    af="anullsrc=r=48000:cl=stereo,atrim=0:$dur[a]"
  fi

  echo "[$n] $file ${s}~${e}s ${caption}"
  "$FFMPEG" -hide_banner -loglevel error -y -ss "$s" -t "$src_dur" -i "raw/$file" \
    -filter_complex "[0:v]$vf[v];$af" -map "[v]" -map "[a]" -t "$dur" \
    -c:v libx264 -preset medium -crf 20 -c:a aac -b:a 160k "$part"
  echo "file '$(basename "$part")'" >> tmp/list.txt
done

"$FFMPEG" -hide_banner -loglevel error -y -f concat -safe 0 -i tmp/list.txt -c copy "$OUT"
echo "완료: $(pwd)/$OUT"
