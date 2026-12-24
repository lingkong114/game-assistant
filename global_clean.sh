#!/system/bin/sh
# 手动全局清理：只清理已选中的游戏与系统痕迹，不修改 persist 权限。
if [ -f "${0%/*}/common.sh" ]; then
    MODDIR=${0%/*}
else
    MODDIR=/data/adb/modules/game_assistant
fi
. "$MODDIR/common.sh"
load_settings

if [ "$CLEAN_ENABLED" != "1" ]; then
    echo "清理总开关已关闭"
    exit 1
fi
write_log "GLOBAL_CLEAN 手动全局清理开始"
global_clean_selected
echo "清理完成"
