#!/system/bin/sh
# 全部使用硬路径, 避免变量拼接在部分 shell/ROM 上取不到
LING=/data/adb/modules/game_assistant/bin/drmid
CFG=/data/adb/game_assistant/settings.conf
TMPDIR=/data/local/tmp
PIDCACHE=/data/adb/game_assistant/drmid/.hal_pids
# 兜底清理: 正常注入成功后副本会立即删除, 这里只清理上一次异常中断残留的副本.
# 不能无脑 rm -f "$TMPDIR"/DRMID_*.so: WebUI 的"重新注入"和守护进程可能同时跑本脚本,
# 那样会删掉对方刚复制、正准备 dlopen 的副本, 导致那一次注入失败.
# 规则: 目标进程已退出的副本直接删; 目标进程还在的只在超过 10 分钟时才当残留清掉
for f in "$TMPDIR"/DRMID_*.so; do
  [ -e "$f" ] || continue
  tp=$(printf '%s' "${f##*/}" | sed -n 's/^DRMID_[AB]_\([0-9][0-9]*\)[^0-9].*/\1/p')
  [ -n "$tp" ] || continue
  if [ -d "/proc/$tp" ]; then
    [ -n "$(find "$f" -mmin +10 2>/dev/null)" ] || continue
  fi
  rm -f "$f" 2>/dev/null
done
SCHEME=$(sed -n 's/^DRM_SCHEME=//p' "$CFG" 2>/dev/null | tr -d '\r' | head -n 1)
case "$SCHEME" in
  B|b) SCHEME=B ;;
  *)   SCHEME=A ;;
esac
SRC="$LING/DRMID-$SCHEME.so"
inject_one() {
  local p=$1
  grep -q "DRMID_${SCHEME}_" "/proc/$p/maps" 2>/dev/null && return 0
  # 注入副本放在 /data/local/tmp (shell_data_file): 目标进程一定能按路径 dlopen
  # 文件名带本脚本 pid: 两个实例同时注入同一进程时各用各的副本, 不会互相覆盖成半截文件
  local so="$TMPDIR/DRMID_${SCHEME}_${p}_$$.so"
  cp "$SRC" "$so" 2>/dev/null || return 1
  chmod 755 "$so" 2>/dev/null
  chcon u:object_r:shell_data_file:s0 "$so" 2>/dev/null
  "$LING/DRMID-inject" "$p" "$so" >/dev/null 2>&1
  if grep -q DRMID_ "/proc/$p/maps" 2>/dev/null; then
    rm -f "$so" 2>/dev/null   # 已映射进目标进程, 删除副本不影响运行
    return 0
  fi
  rm -f "$so" 2>/dev/null
  return 1
}
n=0
NEED_SCAN=1
if [ -f "$PIDCACHE" ]; then
  NEED_SCAN=0
  for p in $(cat "$PIDCACHE" 2>/dev/null); do
    if [ -d "/proc/$p" ] && grep -q "DRMID_${SCHEME}_" "/proc/$p/maps" 2>/dev/null; then
      n=$((n+1))
    else
      NEED_SCAN=1
    fi
  done
fi
if [ "$NEED_SCAN" = "1" ]; then
  n=0
  NEWPIDS=""
  for d in /proc/[0-9]*; do
    p=${d#/proc/}
    cmd=""
    IFS= read -r cmd < "$d/cmdline" 2>/dev/null
    [ -z "$cmd" ] && continue
    case "$cmd" in
      *android.hardware.drm*widevine*|*mediadrmserver*)
        inject_one "$p" && n=$((n+1))
        NEWPIDS="$NEWPIDS $p"
        ;;
    esac
  done
  [ -n "$NEWPIDS" ] && echo "$NEWPIDS" > "$PIDCACHE"
fi
echo "$n"
