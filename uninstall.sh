#!/system/bin/sh
# 卸载清理：停止本模块服务；仅清空本模块写入的 DRM ID 属性、结束已注入的 DRM 进程；
# 删除本模块数据，不改动其它模块的数据。
base_dir="/data/adb/game_assistant"
prop_name="persist.vendor.wvid"

if [ -f "$base_dir/state/service.pid" ]; then
    _spid=$(cat "$base_dir/state/service.pid" 2>/dev/null)
    if [ -n "$_spid" ]; then
        kill "$_spid" 2>/dev/null
        sleep 1
    fi
fi

# 只有属性值仍等于本模块 DRM ID 时才清空，避免覆盖其它写入者。
_id=""
if [ -f "$base_dir/drmid/DRMID" ]; then
    _id=$(tr -d '\r\n' < "$base_dir/drmid/DRMID" 2>/dev/null)
fi
_cur=$(getprop "$prop_name" 2>/dev/null)
if [ -n "$_id" ] && [ "$_cur" = "$_id" ]; then
    setprop "$prop_name" "" 2>/dev/null
fi

# 结束匹配的 DRM 进程，让已注入的 hook 随进程退出。
for _d in /proc/[0-9]*; do
    [ -d "$_d" ] || continue
    _cmd=""
    IFS= read -r _cmd < "$_d/cmdline" 2>/dev/null
    [ -z "$_cmd" ] && continue
    case "$_cmd" in
        *android.hardware.drm*widevine*|*mediadrmserver*)
            kill -9 "${_d#/proc/}" 2>/dev/null
            ;;
    esac
done

rm -rf "$base_dir" 2>/dev/null
su -c am broadcast -a android.intent.action.TOAST --es text "游戏助手已卸载" >/dev/null 2>&1
