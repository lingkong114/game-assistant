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
CLEAN_PATHS=$BASE/clean_paths.txt

# DRMID（DRM ID 伪装）相关路径与属性。
DRM_DATA=$BASE/drmid
DRM_ID_FILE=$DRM_DATA/DRMID
DRM_PIDCACHE=$DRM_DATA/.hal_pids
DRM_BIN_DIR=$MODDIR/bin/drmid
DRM_SCRIPT=$DRM_BIN_DIR/DRMID.sh
DRM_PROP=persist.vendor.wvid

mkdir -p "$BASE" "$STATE" "$DRM_DATA" 2>/dev/null

# 自定义清理路径：仅在文件不存在时写入默认 Documents；已存在（包括空文件）不重建。
if [ ! -e "$CLEAN_PATHS" ]; then
    ( umask 077; printf '%s\n' '/storage/emulated/0/Documents' > "$CLEAN_PATHS" ) 2>/dev/null
    chmod 0600 "$CLEAN_PATHS" 2>/dev/null
fi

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

# 规范化并校验自定义清理路径，成功时只向 stdout 输出规范化后的绝对路径。
# 仅允许 /storage/emulated/0 与 /data/media/0 下的条目，不检查路径当前是否存在。
normalize_clean_path() {
    [ "$#" -eq 1 ] || return 1
    _ncp_path=$1
    [ -n "$_ncp_path" ] || return 1
    case "$_ncp_path" in /*) ;; *) return 1 ;; esac

    # 过滤换行、制表符、回车、DEL 等控制字符；tr 删除后的内容必须与原值完全一致。
    _ncp_clean=$(printf '%s' "$_ncp_path" | LC_ALL=C tr -d '[:cntrl:]' 2>/dev/null) || return 1
    [ "$_ncp_clean" = "$_ncp_path" ] || return 1
    case "$_ncp_path" in *//*) return 1 ;; esac

    _ncp_path=${_ncp_path%/}
    [ -n "$_ncp_path" ] || return 1
    case "$_ncp_path" in
        /sdcard) _ncp_path=/storage/emulated/0 ;;
        /sdcard/*) _ncp_path=/storage/emulated/0/${_ncp_path#/sdcard/} ;;
        /storage/self/primary) _ncp_path=/storage/emulated/0 ;;
        /storage/self/primary/*) _ncp_path=/storage/emulated/0/${_ncp_path#/storage/self/primary/} ;;
    esac

    _ncp_rest=${_ncp_path#/}
    [ -n "$_ncp_rest" ] || return 1
    while [ -n "$_ncp_rest" ]; do
        _ncp_seg=${_ncp_rest%%/*}
        case "$_ncp_seg" in ''|.|..) return 1 ;; esac
        if [ "$_ncp_seg" = "$_ncp_rest" ]; then
            _ncp_rest=""
        else
            _ncp_rest=${_ncp_rest#*/}
        fi
    done

    case "$_ncp_path" in
        /storage/emulated/0/*|/data/media/0/*) ;;
        *) return 1 ;;
    esac
    printf '%s\n' "$_ncp_path"
}

# 真实路径（readlink -f 的结果）是否位于允许根或其 canonical 别名内；允许根本身用于父目录判断。
cleanpath_within_roots() {
    _cwr_path=$1
    for _cwr_root in /storage/emulated/0 /data/media/0; do
        _cwr_real=$(readlink -f "$_cwr_root" 2>/dev/null)
        [ -n "$_cwr_real" ] || _cwr_real=$_cwr_root
        case "$_cwr_path" in
            "$_cwr_root"|"$_cwr_root"/*|"$_cwr_real"|"$_cwr_real"/*) return 0 ;;
        esac
    done
    return 1
}

# 父目录解析后必须仍在允许根内，避免经符号链接逃出允许根。
cleanpath_parent_in_roots() {
    _cpp_parent=${1%/*}
    _cpp_real=$(readlink -f "$_cpp_parent" 2>/dev/null) || return 1
    [ -n "$_cpp_real" ] || return 1
    cleanpath_within_roots "$_cpp_real"
}

# 输出已配置路径及类型：path<TAB>dir|file|link|missing。
list_clean_paths() {
    [ -f "$CLEAN_PATHS" ] || return 0
    while IFS= read -r _lcp_line || [ -n "$_lcp_line" ]; do
        case "$_lcp_line" in ''|'#'*) continue ;; esac
        _lcp_norm=$(normalize_clean_path "$_lcp_line") || continue
        [ -n "$_lcp_norm" ] || continue
        if [ -L "$_lcp_norm" ]; then
            _lcp_type=link
        elif [ -d "$_lcp_norm" ]; then
            _lcp_type=dir
        elif [ -e "$_lcp_norm" ]; then
            _lcp_type=file
        else
            _lcp_type=missing
        fi
        printf '%s\t%s\n' "$_lcp_norm" "$_lcp_type"
    done < "$CLEAN_PATHS"
}

# 添加自定义清理路径：规范化、去重，追加并设为 0600。成功输出 OK。
add_clean_path() {
    [ "$#" -eq 1 ] || { printf 'ERR:invalid_path\n'; return 1; }
    _acp_norm=$(normalize_clean_path "$1") || { printf 'ERR:invalid_path\n'; return 1; }
    [ -n "$_acp_norm" ] || { printf 'ERR:invalid_path\n'; return 1; }
    if [ -f "$CLEAN_PATHS" ]; then
        while IFS= read -r _acp_line || [ -n "$_acp_line" ]; do
            case "$_acp_line" in ''|'#'*) continue ;; esac
            _acp_cur=$(normalize_clean_path "$_acp_line") || continue
            if [ "$_acp_cur" = "$_acp_norm" ]; then
                printf 'ERR:exists\n'
                return 1
            fi
        done < "$CLEAN_PATHS"
    fi
    if ! (
        umask 077
        if [ -s "$CLEAN_PATHS" ] && [ -n "$(tail -c 1 "$CLEAN_PATHS" 2>/dev/null)" ]; then
            printf '\n'
        fi
        printf '%s\n' "$_acp_norm"
    ) >> "$CLEAN_PATHS" 2>/dev/null; then
        printf 'ERR:write_failed\n'
        return 1
    fi
    chmod 0600 "$CLEAN_PATHS" 2>/dev/null
    printf 'OK\n'
    return 0
}

# 删除自定义清理路径：规范化后按行精确匹配，保留空文件。成功输出 OK。
remove_clean_path() {
    [ "$#" -eq 1 ] || { printf 'ERR:invalid_path\n'; return 1; }
    _rcp_norm=$(normalize_clean_path "$1") || { printf 'ERR:invalid_path\n'; return 1; }
    [ -n "$_rcp_norm" ] || { printf 'ERR:invalid_path\n'; return 1; }
    [ -f "$CLEAN_PATHS" ] || { printf 'ERR:not_found\n'; return 1; }

    _rcp_tmp="$CLEAN_PATHS.tmp.$$"
    _rcp_found=0
    _rcp_write_ok=1
    if ! ( umask 077; : > "$_rcp_tmp" ) 2>/dev/null; then
        printf 'ERR:write_failed\n'
        return 1
    fi
    while IFS= read -r _rcp_line || [ -n "$_rcp_line" ]; do
        case "$_rcp_line" in ''|'#'*)
            printf '%s\n' "$_rcp_line" >> "$_rcp_tmp" 2>/dev/null || _rcp_write_ok=0
            continue
            ;;
        esac
        _rcp_cur=$(normalize_clean_path "$_rcp_line") || {
            printf '%s\n' "$_rcp_line" >> "$_rcp_tmp" 2>/dev/null || _rcp_write_ok=0
            continue
        }
        if [ "$_rcp_cur" = "$_rcp_norm" ]; then
            _rcp_found=1
        else
            printf '%s\n' "$_rcp_line" >> "$_rcp_tmp" 2>/dev/null || _rcp_write_ok=0
        fi
    done < "$CLEAN_PATHS"
    if [ "$_rcp_found" -eq 0 ]; then
        rm -f "$_rcp_tmp" 2>/dev/null
        printf 'ERR:not_found\n'
        return 1
    fi
    if [ "$_rcp_write_ok" != "1" ] || ! chmod 0600 "$_rcp_tmp" 2>/dev/null || ! mv -f "$_rcp_tmp" "$CLEAN_PATHS" 2>/dev/null; then
        rm -f "$_rcp_tmp" 2>/dev/null
        printf 'ERR:write_failed\n'
        return 1
    fi
    chmod 0600 "$CLEAN_PATHS" 2>/dev/null
    printf 'OK\n'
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

# 清理自定义路径：目录连同目录自身递归删除，文件/符号链接删除项本身，不存在跳过。
# 仅处理真实路径位于允许根内的项；最终项是符号链接时只删除链接本身，不跟随链接目标。
# 日志只记录处理数量，不记录具体用户路径。
cleanup_extra_paths() {
    _cept_dirs=0
    _cept_files=0
    _cept_links=0
    _cept_missing=0
    _cept_skipped=0
    if [ -f "$CLEAN_PATHS" ]; then
        while IFS= read -r _cept_line || [ -n "$_cept_line" ]; do
            case "$_cept_line" in ''|'#'*) continue ;; esac
            _cept_path=$(normalize_clean_path "$_cept_line") || {
                _cept_skipped=$((_cept_skipped + 1))
                continue
            }
            if [ -L "$_cept_path" ]; then
                if ! cleanpath_parent_in_roots "$_cept_path"; then
                    _cept_skipped=$((_cept_skipped + 1))
                    continue
                fi
                if rm -f "$_cept_path" 2>/dev/null; then
                    _cept_links=$((_cept_links + 1))
                else
                    _cept_skipped=$((_cept_skipped + 1))
                fi
            elif [ -d "$_cept_path" ]; then
                _cept_real=$(readlink -f "$_cept_path" 2>/dev/null) || _cept_real=""
                if ! cleanpath_parent_in_roots "$_cept_path" || [ -z "$_cept_real" ] || ! cleanpath_within_roots "$_cept_real"; then
                    _cept_skipped=$((_cept_skipped + 1))
                    continue
                fi
                if rm -rf "$_cept_path" 2>/dev/null; then
                    _cept_dirs=$((_cept_dirs + 1))
                else
                    _cept_skipped=$((_cept_skipped + 1))
                fi
            elif [ -e "$_cept_path" ]; then
                _cept_real=$(readlink -f "$_cept_path" 2>/dev/null) || _cept_real=""
                if ! cleanpath_parent_in_roots "$_cept_path" || [ -z "$_cept_real" ] || ! cleanpath_within_roots "$_cept_real"; then
                    _cept_skipped=$((_cept_skipped + 1))
                    continue
                fi
                if rm -f "$_cept_path" 2>/dev/null; then
                    _cept_files=$((_cept_files + 1))
                else
                    _cept_skipped=$((_cept_skipped + 1))
                fi
            else
                _cept_missing=$((_cept_missing + 1))
            fi
        done < "$CLEAN_PATHS"
    fi
    write_log "EXTRA_CLEAN 完成：目录 $_cept_dirs，文件 $_cept_files，链接 $_cept_links，缺失 $_cept_missing，跳过 $_cept_skipped"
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
    if [ ! -f "$GAMES" ]; then
        write_log "GLOBAL_CLEAN 未找到游戏列表，仅执行自定义路径清理"
        cleanup_extra_paths
        return 0
    fi
    _n=0
    while IFS= read -r _p || [ -n "$_p" ]; do
        case "$_p" in ''|'#'*) continue ;; esac
        valid_pkg "$_p" || continue
        cleanup_game_cache "$_p"
        _n=$((_n + 1))
    done < "$GAMES"
    wipe_device_trace
    write_log "GLOBAL_CLEAN 批量完成，共 $_n 个游戏"
    cleanup_extra_paths
}

module_version() {
    sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -n 1
}
