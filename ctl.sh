#!/system/bin/sh
# 游戏助手 WebUI 后端。
MODDIR=${0%/*}
. "$MODDIR/common.sh"
load_settings

cmd=$1
shift 2>/dev/null

root_manager() {
    if [ -d /data/adb/ksu ] || command -v ksud >/dev/null 2>&1; then
        echo KernelSU
    elif [ -d /data/adb/magisk ]; then
        echo Magisk
    elif [ -d /data/adb/ap ]; then
        echo APatch
    elif command -v magisk >/dev/null 2>&1; then
        echo Magisk
    else
        echo Unknown
    fi
}

case "$cmd" in
    status)
        _age=$(hb_age)
        _run=0
        _spid=""
        [ -f "$STATE/service.pid" ] && _spid=$(cat "$STATE/service.pid" 2>/dev/null)
        if [ -n "$_spid" ] && kill -0 "$_spid" 2>/dev/null; then
            if [ "$_age" -ge 0 ] 2>/dev/null && [ "$_age" -lt 180 ] 2>/dev/null; then
                _run=1
            fi
        fi
        _adb=$(settings get global adb_enabled 2>/dev/null)
        _adbd=$(getprop init.svc.adbd 2>/dev/null)
        if [ -f "$STATE/adb_error" ]; then
            _adb_err=$(tr '\r\n' '  ' < "$STATE/adb_error" 2>/dev/null)
        else
            _adb_err=""
        fi
        printf 'RUN=%s\nAGE=%s\nCLEAN=%s\nADB_BOOT=%s\nADB=%s\nADBD=%s\nADB_ERR=%s\n' \
            "$_run" "${_age:--1}" "$CLEAN_ENABLED" "$ADB_BOOT" \
            "${_adb:-unknown}" "${_adbd:-unknown}" "$_adb_err"
        ;;
    device)
        _name=$(settings get global device_name 2>/dev/null)
        case "$_name" in ''|null) _name=$(getprop ro.product.name 2>/dev/null) ;; esac
        case "$_name" in ''|null) _name=$(getprop ro.product.model 2>/dev/null) ;; esac
        _mem=$(awk '/MemTotal/ {printf "%.1f GB", $2/1048576}' /proc/meminfo 2>/dev/null)
        [ -z "$_mem" ] && _mem=$(getprop ro.config.ram_size 2>/dev/null)
        [ -z "$_mem" ] && _mem=Unknown
        _root=$(root_manager)
        _selinux=$(getenforce 2>/dev/null)
        printf 'name=%s\nbrand=%s\nmodel=%s\nandroid=%s\nsdk=%s\narch=%s\nmem=%s\nmodule=%s\nkernel=%s\nroot=%s\nselinux=%s\n' \
            "${_name:-Unknown}" "$(getprop ro.product.brand 2>/dev/null)" "$(getprop ro.product.model 2>/dev/null)" \
            "$(getprop ro.build.version.release 2>/dev/null)" "$(getprop ro.build.version.sdk 2>/dev/null)" \
            "$(uname -m 2>/dev/null)" "$_mem" "$(module_version)" "$(uname -r 2>/dev/null)" \
            "$_root" "${_selinux:-Unknown}"
        ;;
    apps)
        if [ "$1" = "refresh" ]; then
            : > "$APP_LABELS"
            write_log "APPS 标签缓存已清空，重新读取应用列表"
        fi
        apps_list
        ;;
    games)
        games_list
        ;;
    setgames)
        _tmp="$GAMES.tmp.$$"
        : > "$_tmp"
        for _p in "$@"; do
            valid_pkg "$_p" || continue
            grep -qxF "$_p" "$_tmp" 2>/dev/null || printf '%s\n' "$_p" >> "$_tmp"
        done
        mv -f "$_tmp" "$GAMES" 2>/dev/null || { rm -f "$_tmp"; echo ERR:save_failed; exit 1; }
        # 清理已从列表移除游戏的状态文件，避免旧状态触发退出清理。
        if [ -d "$STATE/running" ]; then
            for _f in "$STATE/running"/*; do
                [ -e "$_f" ] || continue
                _p=${_f##*/}
                grep -qxF "$_p" "$GAMES" 2>/dev/null || rm -f "$_f"
            done
        fi
        write_log "GAMES 已更新，共 $(grep -c . "$GAMES" 2>/dev/null) 个"
        echo OK
        ;;
    setclean)
        case "$1" in
            on|1)
                cfg_set CLEAN_ENABLED 1
                write_log "CLEAN 总开关开启"
                echo OK
                ;;
            off|0)
                cfg_set CLEAN_ENABLED 0
                rm -f "$STATE"/running/* 2>/dev/null
                write_log "CLEAN 总开关关闭"
                echo OK
                ;;
            *) echo "ERR:bad_value"; exit 1 ;;
        esac
        ;;
    setadbboot)
        case "$1" in
            on|1) cfg_set ADB_BOOT 1; echo OK ;;
            off|0) cfg_set ADB_BOOT 0; echo OK ;;
            *) echo "ERR:bad_value"; exit 1 ;;
        esac
        ;;
    cleannow)
        if [ "$CLEAN_ENABLED" != "1" ]; then
            echo "ERR:清理总开关已关闭"
            exit 1
        fi
        write_log "MANUAL 立即清理开始"
        global_clean_selected
        echo OK
        ;;
    cleanpaths)
        case "$1" in
            ''|list)
                list_clean_paths
                ;;
            add)
                add_clean_path "$2" || exit 1
                ;;
            remove)
                remove_clean_path "$2" || exit 1
                ;;
            *)
                echo "ERR:bad_cleanpaths_cmd"
                exit 1
                ;;
        esac
        ;;
    adbnow)
        if adb_off; then
            echo OK
        else
            _e=$(cat "$STATE/adb_error" 2>/dev/null)
            echo "ERR:${_e:-ADB 关闭失败}"
            exit 1
        fi
        ;;
    scan)
        if [ -f "$MODDIR/scan_game.sh" ]; then
            sh "$MODDIR/scan_game.sh"
            echo OK
        else
            echo "ERR:scan_game.sh 不存在"
            exit 1
        fi
        ;;
    *)
        echo "ERR:unknown_cmd"
        exit 1
        ;;
esac
