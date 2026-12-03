#!/bin/sh
# 작업 G 전후 렌더: 360·411 폭 × 글자 1.0·1.3배 × 라이트·다크. 로컬 서버(G_PORT, 기본 8793)를 먼저 띄운다.
# 사용: sh tool/ui_render/render.sh <apps/mobile 절대 경로> <받을 폴더>
# 한 조합이라도 상태가 맞지 않으면 그 캡처 전에 멈추고(fail) 끝에 실패 수를 보이며 0이 아닌 값으로 끝난다.
if [ $# -ne 2 ] || [ -z "$1" ] || [ -z "$2" ]; then
  echo "사용: sh render.sh <apps/mobile 절대 경로> <받을 폴더> (인자 2개 필수)" >&2; exit 2
fi
[ -d "$1" ] || { echo "apps/mobile 폴더 없음: $1" >&2; exit 2; }
APP=$1
OUT=$2
SRC=$(cd "$(dirname "$0")" && pwd)/zz_g_render_test.dart
[ "$SRC" = "$APP/tool/ui_render/zz_g_render_test.dart" ] || { mkdir -p "$APP/tool/ui_render" && cp "$SRC" "$APP/tool/ui_render/zz_g_render_test.dart"; }
cd "$APP" || exit 2
bad=0
for w in 360 411; do for s in 1.0 1.3; do for d in 0 1; do
  if G_W=$w G_SCALE=$s G_DARK=$d UICHECK_OUT=$OUT flutter test --no-pub tool/ui_render/zz_g_render_test.dart >/dev/null 2>&1; then
    echo "ok   $w $s dark=$d"
  else
    echo "FAIL $w $s dark=$d (log: $OUT/log_${w}_${s}_*.txt)"; bad=$((bad + 1))
  fi
done; done; done
echo "실패 $bad"
[ $bad -eq 0 ]
