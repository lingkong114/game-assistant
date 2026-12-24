#!/system/bin/sh
# 游戏助手 DRM ID 伪装后端控制脚本。
# 由 service.sh 每约 20 秒调用一次 tick；其余命令供脚本/界面手动调用。
MODDIR=${MODDIR:-${0%/*}}
. "$MODDIR/common.sh"
load_settings

# ---------------------------------------------------------------- 基础函数

drm_read_id() {
    [ -f "$DRM_ID_FILE" ] || return 0
    tr -d '\r\n' < "$DRM_ID_FILE" 2>/dev/null | head -c 64
}

# 只接受 2-64 位、偶数长度的十六进制 ID。
valid_drm_id() {
    case "$1" in
        ''|*[!0-9a-fA-F]*) return 1 ;;
    esac
    _len=${#1}
    [ "$_len" -ge 2 ] && [ "$_len" -le 64 ] || return 1
    [ $((_len % 2)) -eq 0 ] || return 1
    return 0
}

# 目标匹配规则与 DRMID.sh 保持一致。
drm_match_cmdline() {
    case "$1" in
        *android.hardware.drm*widevine*|*mediadrmserver*) return 0 ;;
    esac
    return 1
}

drm_scan_state() {
    DRM_TARGET_COUNT=0
    DRM_INJECTED=0
    DRM_INJECTED_SCHEME=""
    DRM_HAL=""
    for _d in /proc/[0-9]*; do
        _p=${_d#/proc/}
        [ -d "$_d" ] || continue
        _cmd=""
        IFS= read -r _cmd < "$_d/cmdline" 2>/dev/null
        [ -z "$_cmd" ] && continue
        drm_match_cmdline "$_cmd" || continue
        DRM_TARGET_COUNT=$((DRM_TARGET_COUNT + 1))
        if [ -z "$DRM_HAL" ]; then
            _hal=$(readlink "$_d/exe" 2>/dev/null)
            if [ -z "$_hal" ]; then
                _hal=$(tr '\000' ' ' < "$_d/cmdline" 2>/dev/null)
                case "$_hal" in ''|*[![:print:]]*) _hal="$_cmd" ;; esac
            fi
            DRM_HAL=$_hal
        fi
        if grep -q 'DRMID_A_' "$_d/maps" 2>/dev/null; then
            DRM_INJECTED=1
            case ",$DRM_INJECTED_SCHEME," in
                *,A,*) ;;
                *) DRM_INJECTED_SCHEME="${DRM_INJECTED_SCHEME:+$DRM_INJECTED_SCHEME,}A" ;;
            esac
        fi
        if grep -q 'DRMID_B_' "$_d/maps" 2>/dev/null; then
            DRM_INJECTED=1
            case ",$DRM_INJECTED_SCHEME," in
                *,B,*) ;;
                *) DRM_INJECTED_SCHEME="${DRM_INJECTED_SCHEME:+$DRM_INJECTED_SCHEME,}B" ;;
            esac
        fi
    done
}

drm_has_target() {
    for _d in /proc/[0-9]*; do
        _cmd=""
        IFS= read -r _cmd < "$_d/cmdline" 2>/dev/null
        [ -z "$_cmd" ] && continue
        drm_match_cmdline "$_cmd" && return 0
    done
    return 1
}

# 结束所有匹配的 DRM 进程，让已注入的 hook 随进程退出。
drm_kill_targets() {
    for _d in /proc/[0-9]*; do
        [ -d "$_d" ] || continue
        _cmd=""
        IFS= read -r _cmd < "$_d/cmdline" 2>/dev/null
        [ -z "$_cmd" ] && continue
        drm_match_cmdline "$_cmd" || continue
        kill -9 "${_d#/proc/}" 2>/dev/null
    done
}

# 把 ID 同步到 persist.vendor.wvid；返回 0 成功、1 ID 无效、2 属性写入失败。
drm_sync_prop() {
    _id=$(drm_read_id)
    valid_drm_id "$_id" || return 1
    _cur=$(getprop "$DRM_PROP" 2>/dev/null)
    [ "$_cur" = "$_id" ] && return 0
    setprop "$DRM_PROP" "$_id" 2>/dev/null
    _cur=$(getprop "$DRM_PROP" 2>/dev/null)
    [ "$_cur" = "$_id" ] || return 2
    return 0
}

# 调用注入脚本，成功时 DRM_INJECT_COUNT 为脚本输出的已注入进程数。
drm_inject() {
    if [ ! -f "$DRM_SCRIPT" ]; then
        DRM_ERR="missing_script"
        return 1
    fi
    _out=$(sh "$DRM_SCRIPT" 2>/dev/null)
    case "$_out" in
        ''|*[!0-9]*)
            DRM_ERR="inject_failed"
            return 1
            ;;
    esac
    DRM_INJECT_COUNT=$_out
    return 0
}

drm_gen_id() {
    _g=$(od -An -N32 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n\r')
    case "$_g" in ''|*[!0-9a-f]*) _g="" ;; esac
    if [ "${#_g}" -ne 64 ]; then
        _g=$(date +%s%N 2>/dev/null | sha256sum 2>/dev/null | awk '{print $1}')
        case "$_g" in ''|*[!0-9a-f]*) _g="" ;; esac
    fi
    [ "${#_g}" -eq 64 ] || return 1
    printf '%s' "$_g"
}

# 与 Tenc 原 WebUI 一致：ID/方案变化后结束检测应用，避免其缓存显示旧值。
drm_stop_detector() {
    command -v am >/dev/null 2>&1 || return 0
    am force-stop flar2.devcheck >/dev/null 2>&1
}

drm_write_id() {
    mkdir -p "$DRM_DATA" 2>/dev/null
    printf '%s' "$1" > "$DRM_ID_FILE" 2>/dev/null || return 1
    chmod 0600 "$DRM_ID_FILE" 2>/dev/null
    return 0
}

# ---------------------------------------------------------------- 命令实现

cmd_status() {
    load_settings
    _id=$(drm_read_id)
    _prop=$(getprop "$DRM_PROP" 2>/dev/null)
    drm_scan_state
    printf 'ENABLED=%s\nSCHEME=%s\nID=%s\nPROP=%s\nINJECTED=%s\nINJECTED_SCHEME=%s\nTARGET_COUNT=%s\nHAL=%s\n' \
        "$DRM_ENABLED" "$DRM_SCHEME" "$_id" "$_prop" \
        "$DRM_INJECTED" "$DRM_INJECTED_SCHEME" "$DRM_TARGET_COUNT" "$DRM_HAL"
}

cmd_on() {
    load_settings
    _id=$(drm_read_id)
    valid_drm_id "$_id" || { echo "ERR:invalid_id"; exit 1; }
    cfg_set DRM_ENABLED 1
    drm_sync_prop
    _rc=$?
    [ "$_rc" -eq 1 ] && { echo "ERR:invalid_id"; exit 1; }
    [ "$_rc" -eq 2 ] && { echo "ERR:setprop_failed"; exit 1; }
    write_log "DRM 开关开启，方案=$DRM_SCHEME，尝试注入"
    drm_inject || { echo "ERR:$DRM_ERR"; exit 1; }
    drm_stop_detector
    echo OK
}

cmd_off() {
    cfg_set DRM_ENABLED 0
    drm_kill_targets
    rm -f "$DRM_PIDCACHE" 2>/dev/null
    setprop "$DRM_PROP" "" 2>/dev/null
    write_log "DRM 开关关闭，已结束 DRM 进程并清除伪装属性"
    if [ -n "$(getprop "$DRM_PROP" 2>/dev/null)" ]; then
        echo "ERR:setprop_failed"
        exit 1
    fi
    drm_stop_detector
    echo OK
}

cmd_scheme() {
    case "$1" in
        A|a) _s=A ;;
        B|b) _s=B ;;
        *) echo "ERR:bad_scheme"; exit 1 ;;
    esac
    cfg_set DRM_SCHEME "$_s"
    rm -f "$DRM_PIDCACHE" 2>/dev/null
    drm_kill_targets
    sleep 3
    load_settings
    if [ "$DRM_ENABLED" = "1" ]; then
        _id=$(drm_read_id)
        valid_drm_id "$_id" || { echo "ERR:invalid_id"; exit 1; }
        drm_sync_prop
        _rc=$?
        [ "$_rc" -eq 1 ] && { echo "ERR:invalid_id"; exit 1; }
        [ "$_rc" -eq 2 ] && { echo "ERR:setprop_failed"; exit 1; }
        drm_inject || { echo "ERR:$DRM_ERR"; exit 1; }
        write_log "DRM 方案切换为 ${_s} 并重新注入"
    else
        write_log "DRM 方案切换为 ${_s}（开关关闭，未注入）"
    fi
    drm_stop_detector
    echo OK
}

cmd_set() {
    _id=${1:-}
    valid_drm_id "$_id" || { echo "ERR:bad_id"; exit 1; }
    setprop "$DRM_PROP" "$_id" 2>/dev/null
    [ "$(getprop "$DRM_PROP" 2>/dev/null)" = "$_id" ] || { echo "ERR:setprop_failed"; exit 1; }
    drm_write_id "$_id" || { echo "ERR:write_failed"; exit 1; }
    write_log "DRM ID 已更新为自定义值（长度 ${#_id}）"
    drm_stop_detector
    echo OK
}

cmd_random() {
    _id=$(drm_gen_id) || { echo "ERR:rng_failed"; exit 1; }
    setprop "$DRM_PROP" "$_id" 2>/dev/null
    [ "$(getprop "$DRM_PROP" 2>/dev/null)" = "$_id" ] || { echo "ERR:setprop_failed"; exit 1; }
    drm_write_id "$_id" || { echo "ERR:write_failed"; exit 1; }
    write_log "DRM ID 已随机生成（64 位十六进制）"
    drm_stop_detector
    echo OK
}

cmd_reinject() {
    load_settings
    [ "$DRM_ENABLED" = "1" ] || { echo "ERR:disabled"; exit 1; }
    _id=$(drm_read_id)
    valid_drm_id "$_id" || { echo "ERR:invalid_id"; exit 1; }
    drm_sync_prop
    _rc=$?
    [ "$_rc" -eq 1 ] && { echo "ERR:invalid_id"; exit 1; }
    [ "$_rc" -eq 2 ] && { echo "ERR:setprop_failed"; exit 1; }
    drm_inject || { echo "ERR:$DRM_ERR"; exit 1; }
    drm_stop_detector
    echo OK
}

# 开机只同步一次 ID 文件到属性，与 Tenc 原守护进程保持一致。
cmd_sync() {
    load_settings
    [ "$DRM_ENABLED" = "1" ] || exit 0
    _id=$(drm_read_id)
    valid_drm_id "$_id" || { echo "ERR:invalid_id"; exit 1; }
    drm_sync_prop
    _rc=$?
    [ "$_rc" -eq 1 ] && { echo "ERR:invalid_id"; exit 1; }
    [ "$_rc" -eq 2 ] && { echo "ERR:setprop_failed"; exit 1; }
    echo OK
}

cmd_tick() {
    load_settings
    [ "$DRM_ENABLED" = "1" ] || exit 0
    _id=$(drm_read_id)
    valid_drm_id "$_id" || { echo "ERR:invalid_id"; exit 1; }
    if drm_has_target; then
        drm_inject || { echo "ERR:$DRM_ERR"; exit 1; }
        printf 'INJECTED=%s\n' "$DRM_INJECT_COUNT"
    else
        printf 'INJECTED=0\n'
    fi
}

# 开机一次性补运行时 SELinux 规则（静态 sepolicy.rule 已随模块加载，这里是兜底）。
# 每个域执行 2 次 ksud sepolicy patch：先 file 规则，再 dir 规则，单条规则作为一个 argv。
# 只由 service.sh 开机调用一次，不进入 20 秒循环；没有 ksud 时静默跳过。
cmd_sepolicy() {
    _ksud=""
    if command -v ksud >/dev/null 2>&1; then
        _ksud="ksud"
    elif [ -x /data/adb/ksu/bin/ksud ]; then
        _ksud="/data/adb/ksu/bin/ksud"
    fi
    [ -n "$_ksud" ] || exit 0
    _fail=0
    for _dom in vendor_hal_drm_widevine hal_drm_default hal_drm_widevine mediadrmserver; do
        "$_ksud" sepolicy patch "allow $_dom shell_data_file file { read open getattr map execute }" >/dev/null 2>&1 || _fail=$((_fail + 1))
        "$_ksud" sepolicy patch "allow $_dom shell_data_file dir search" >/dev/null 2>&1 || _fail=$((_fail + 1))
    done
    if [ "$_fail" -eq 0 ]; then
        echo OK
    else
        echo "ERR:sepolicy_patch_failed"
        exit 1
    fi
}

cmd=${1:-}
shift 2>/dev/null
case "$cmd" in
    status) cmd_status ;;
    tick) cmd_tick ;;
    on) cmd_on ;;
    off) cmd_off ;;
    scheme) cmd_scheme "$1" ;;
    set) cmd_set "$1" ;;
    random) cmd_random ;;
    reinject) cmd_reinject ;;
    sync) cmd_sync ;;
    sepolicy) cmd_sepolicy ;;
    *) echo "ERR:unknown_cmd"; exit 1 ;;
esac
