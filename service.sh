#!/system/bin/sh
# 游戏助手常驻服务：ADB 开机自关 + 游戏退出清理 + 心跳状态。
# 热循环仅用 shell 内建读取配置，不调用 sed/head；心跳每 30 秒写入一次。
MODDIR=${0%/*}
. "$MODDIR/common.sh"
load_settings

until [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && [ -d /data/user ]; do
    sleep 2
done
echo $$ > "$STATE/service.pid"
hb
write_log "SERVICE 启动"

# DRM 初始化：开机只在此时补一次运行时 SELinux 规则、从 ID 文件同步一次属性，再补一次 tick。
# 放到后台，避免注入/ksud 调用阻塞服务启动、清理与心跳主循环。
(
    sh "$MODDIR/drmid_ctl.sh" sepolicy >/dev/null 2>&1
    sh "$MODDIR/drmid_ctl.sh" sync >/dev/null 2>&1
    sh "$MODDIR/drmid_ctl.sh" tick >/dev/null 2>&1
) &

if [ "$ADB_BOOT" = "1" ]; then
    adb_off || true
fi

if [ "$CLEAN_ENABLED" = "1" ]; then
    write_log "BOOT 清理开始"
    cleanup_all_games
fi

rm -rf "$STATE/running" 2>/dev/null
mkdir -p "$STATE/running" 2>/dev/null

_loop=0
_drm_loop=0
_cleared=0
while true; do
    # 只做 shell 内建逐行解析，不创建 sed/head 进程；保留手动编辑配置的即时生效。
    load_settings

    _loop=$((_loop + 1))
    if [ "$_loop" -ge 15 ]; then
        _loop=0
        hb
    fi

    # 每 10 个 2 秒循环（约 20 秒）尝试一次 DRM 注入；不重写属性。
    _drm_loop=$((_drm_loop + 1))
    if [ "$_drm_loop" -ge 10 ]; then
        _drm_loop=0
        sh "$MODDIR/drmid_ctl.sh" tick >/dev/null 2>&1
    fi

    if [ "$CLEAN_ENABLED" = "1" ]; then
        _cleared=0
        _did_exit=0
        if [ -f "$GAMES" ]; then
            while IFS= read -r _p || [ -n "$_p" ]; do
                case "$_p" in ''|'#'*) continue ;; esac
                valid_pkg "$_p" || continue
                if pkg_running "$_p"; then
                    [ -f "$STATE/running/$_p" ] || touch "$STATE/running/$_p" 2>/dev/null
                else
                    if [ -f "$STATE/running/$_p" ]; then
                        cleanup_package "$_p"
                        rm -f "$STATE/running/$_p" 2>/dev/null
                        _did_exit=1
                    fi
                fi
            done < "$GAMES"
        fi
        [ "$_did_exit" = "1" ] && cleanup_extra_paths
    elif [ "$_cleared" = "0" ]; then
        rm -f "$STATE"/running/* 2>/dev/null
        _cleared=1
    fi
    sleep 2
done
