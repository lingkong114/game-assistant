#!/system/bin/sh
# 游戏助手公共函数：配置、日志、心跳、游戏列表、清理逻辑、ADB 操作。
MODDIR=${MODDIR:-${0%/*}}
BASE=/data/adb/game_assistant
STATE=$BASE/state
CFG=$BASE/settings.conf
GAMES=$BASE/games.txt
TARGET_FILE=$BASE/target.txt
EXTERNAL_FILE=$BASE/external_pkg.txt
LOG=$BASE/run.log
APP_LABELS=$BASE/app_labels.tsv

# DRMID（DRM ID 伪装）相关路径与属性。
DRM_DATA=$BASE/drmid
DRM_ID_FILE=$DRM_DATA/DRMID
DRM_PIDCACHE=$DRM_DATA/.hal_pids
DRM_BIN_DIR=$MODDIR/bin/drmid
DRM_SCRIPT=$DRM_BIN_DIR/DRMID.sh
DRM_PROP=persist.vendor.wvid

mkdir -p "$BASE" "$STATE" "$DRM_DATA" 2>/dev/null

write_log() {
    printf '%s | %s\n' "$(date '+%F %T')" "$*" >> "$LOG" 2>/dev/null
    _sz=$(wc -c < "$LOG" 2>/dev/null)
    case "$_sz" in ''|*[!0-9]*) _sz=0 ;; esac
    if [ "$_sz" -gt 1048576 ] 2>/dev/null; then
        tail -c 262144 "$LOG" > "$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG" 2>/dev/null
    fi
}

cfg_set() {
    _k=$1; _v=$2
    touch "$CFG" 2>/dev/null
    if grep -q "^$_k=" "$CFG" 2>/dev/null; then
        sed -i "s|^$_k=.*|$_k=$_v|" "$CFG" 2>/dev/null
    else
        printf '%s=%s\n' "$_k" "$_v" >> "$CFG"
    fi
    chmod 0600 "$CFG" 2>/dev/null
}
# 纯 shell 逐行读取，不执行配置内容，也不为每个开关创建外部进程。
# 每次 2 秒循环重新读取，保留手动修改 settings.conf 的即时生效行为。
load_settings() {
    CLEAN_ENABLED=1
    ADB_BOOT=1
    DRM_ENABLED=1
    DRM_SCHEME=A
    if [ -f "$CFG" ]; then
        while IFS='=' read -r _k _v || [ -n "$_k" ]; do
            case "$_k" in
                CLEAN_ENABLED)
                    case "$_v" in 0|1) CLEAN_ENABLED=$_v ;; esac
                    ;;
                ADB_BOOT)
                    case "$_v" in 0|1) ADB_BOOT=$_v ;; esac
                    ;;
                DRM_ENABLED)
                    case "$_v" in 0|1) DRM_ENABLED=$_v ;; esac
                    ;;
                DRM_SCHEME)
                    case "$_v" in A|a) DRM_SCHEME=A ;; B|b) DRM_SCHEME=B ;; esac
                    ;;
            esac
        done < "$CFG"
    fi
}

hb() { date +%s > "$STATE/heartbeat" 2>/dev/null; }
hb_age() {
    _h=$(cat "$STATE/heartbeat" 2>/dev/null || echo 0)
    _n=$(date +%s)
    case "$_h" in ''|*[!0-9]*) echo -1; return ;; esac
    [ "$_h" -gt 0 ] 2>/dev/null && echo $((_n - _h)) || echo -1
}

valid_pkg() {
    case "$1" in ''|*[!A-Za-z0-9_.]*) return 1 ;; esac
    return 0
}

adb_alive() {
    [ "$(getprop init.svc.adbd 2>/dev/null)" = "running" ] && return 0
    pidof adbd >/dev/null 2>&1
}
adb_off() {
    _ok=1
    settings put global adb_enabled 0 >/dev/null 2>&1 || _ok=0
    settings put global adb_wifi_enabled 0 >/dev/null 2>&1 || _ok=0
    _i=0
    while [ "$_i" -lt 3 ]; do
        adb_alive || break
        stop adbd >/dev/null 2>&1
        sleep 1
        _i=$((_i + 1))
    done
    if adb_alive; then
        _msg="ADB 关闭失败：adbd 仍在运行（当前环境可能缺少权限或被系统策略限制）"
        printf '%s\n' "$_msg" > "$STATE/adb_error" 2>/dev/null
        write_log "$_msg"
        return 1
    fi
    _v=$(settings get global adb_enabled 2>/dev/null)
    if [ "$_v" != "0" ]; then
        _msg="ADB 关闭失败：adb_enabled=${_v:-unknown}"
        printf '%s\n' "$_msg" > "$STATE/adb_error" 2>/dev/null
        write_log "$_msg"
        return 1
    fi
    _w=$(settings get global adb_wifi_enabled 2>/dev/null)
    if [ -n "$_w" ] && [ "$_w" != "0" ] && [ "$_w" != "null" ]; then
        _msg="ADB 关闭失败：adb_wifi_enabled=$_w"
        printf '%s\n' "$_msg" > "$STATE/adb_error" 2>/dev/null
        write_log "$_msg"
        return 1
    fi
    if [ "$_ok" = "0" ]; then
        _msg="ADB 关闭部分成功：adbd 已停止，但设置写入失败"
        printf '%s\n' "$_msg" > "$STATE/adb_error" 2>/dev/null
        write_log "$_msg"
        return 1
    fi
    rm -f "$STATE/adb_error" 2>/dev/null
    write_log "ADB 已关闭"
    return 0
}

pkg_running() {
    pidof "$1" >/dev/null 2>&1 || pgrep -f "$1" >/dev/null 2>&1
}

pkg_label() {
    _p=$1
    _l=$(awk -F '\t' -v p="$_p" '$1==p {print $2; exit}' "$APP_LABELS" 2>/dev/null)
    if [ -n "$_l" ]; then
        printf '%s' "$_l"
        return
    fi
    [ -z "$_l" ] && _l=$_p
    printf '%s\t%s\n' "$_p" "$_l" >> "$APP_LABELS" 2>/dev/null
    printf '%s' "$_l"
}

apps_list() {
    [ -f "$APP_LABELS" ] || : > "$APP_LABELS"
    pm list packages -3 -f 2>/dev/null | while IFS= read -r _line; do
        _entry=${_line#package:}
        _pkg=${_entry##*=}
        valid_pkg "$_pkg" || continue
        _l=$(awk -F '\t' -v p="$_pkg" '$1==p {print $2; exit}' "$APP_LABELS" 2>/dev/null)
        if [ -z "$_l" ]; then
            _l=$_pkg
            printf '%s\t%s\n' "$_pkg" "$_l" >> "$APP_LABELS" 2>/dev/null
        fi
        printf '%s\t%s\n' "$_pkg" "$_l"
    done | sort -u
}

games_list() {
    [ -f "$GAMES" ] || return 0
    while IFS= read -r _p || [ -n "$_p" ]; do
        case "$_p" in ''|'#'*) continue ;; esac
        valid_pkg "$_p" || continue
        _l=$(pkg_label "$_p")
        printf '%s\t%s\n' "$_p" "$_l"
    done < "$GAMES"
}

cleanup_ano_tmp() {
    _pkg=$1
    [ -z "$_pkg" ] && return
    for _uid in $(ls -d /data/user/* 2>/dev/null | grep -E '^/data/user/[0-9]+$' | sed 's/\/data\/user\///') 0 10 11 999; do
        _d="/data/user/$_uid/$_pkg/files/ano_tmp"
        [ -d "$_d" ] && rm -rf "$_d" 2>/dev/null
    done
}

# 完整保留 CC_XC 清理逻辑：游戏本身的 ano_tmp/缓存与系统行为日志分开，便于兼容
# 原 service.sh 的“每个游戏完整清理”以及原 global_clean.sh 的“全游戏缓存 + 系统痕迹一次清理”。
cleanup_game_cache() {
    _pkg=$1
    [ -z "$_pkg" ] && return
    cleanup_ano_tmp "$_pkg"
    rm -rf "/sdcard/Android/data/$_pkg/cache" 2>/dev/null
    rm -rf "/data/data/$_pkg/cache" 2>/dev/null
}

wipe_device_trace() {
    echo 16384 > /proc/sys/fs/inotify/max_queued_events 2>/dev/null
    echo 128 > /proc/sys/fs/inotify/max_user_instances 2>/dev/null
    echo 8192 > /proc/sys/fs/inotify/max_user_watches 2>/dev/null
    rm -rf /data/system/dropbox/* 2>/dev/null
    rm -rf /data/system/usagestats/* 2>/dev/null
    rm -rf /data/system/appops.xml 2>/dev/null
    rm -rf /data/system/ifw/* 2>/dev/null
    if [ -d /data/system/ndebugsocket ]; then
        rm -rf /data/system/ndebugsocket/* 2>/dev/null
    else
        rm -f /data/system/ndebugsocket 2>/dev/null
    fi
    rm -rf /data/anr/* 2>/dev/null
    rm -rf /data/tombstones/* 2>/dev/null
    rm -rf /data/misc/logd/* 2>/dev/null
    rm -rf /data/misc/update_engine/log/* 2>/dev/null
    rm -rf /data/misc/bootstat/* 2>/dev/null
    rm -rf /data/misc/perfprofd/* 2>/dev/null
    rm -rf /data/vendor/logs/* 2>/dev/null
    rm -rf /mnt/vendor/persist/log/* 2>/dev/null
    write_log "TRACE 完成系统行为与日志痕迹清理"
}

cleanup_package() {
    _pkg=$1
    [ -z "$_pkg" ] && return
    cleanup_game_cache "$_pkg"
    wipe_device_trace
    write_log "CLEANUP 完成清理 $_pkg 游戏残留与设备标记日志"
}

cleanup_all_games() {
    [ -f "$GAMES" ] || return 0
    _n=0
    while IFS= read -r _p || [ -n "$_p" ]; do
        case "$_p" in ''|'#'*) continue ;; esac
        valid_pkg "$_p" || continue
        cleanup_package "$_p"
        _n=$((_n + 1))
    done < "$GAMES"
    write_log "CLEANUP 批量完成，共 $_n 个游戏"
}

# 对应原 global_clean.sh：所有选中游戏清缓存，系统痕迹最后统一清一次。
global_clean_selected() {
    [ -f "$GAMES" ] || return 0
    _n=0
    while IFS= read -r _p || [ -n "$_p" ]; do
        case "$_p" in ''|'#'*) continue ;; esac
        valid_pkg "$_p" || continue
        cleanup_game_cache "$_p"
        _n=$((_n + 1))
    done < "$GAMES"
    wipe_device_trace
    write_log "GLOBAL_CLEAN 批量完成，共 $_n 个游戏"
}

module_version() {
    sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -n 1
}
