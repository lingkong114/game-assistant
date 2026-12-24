#!/system/bin/sh
# Magisk 操作按钮：原 CC_XC 的扫描 + 全局清理入口（关闭总开关时不执行）。
MODDIR=${0%/*}
. "$MODDIR/common.sh"
load_settings

if [ "$CLEAN_ENABLED" != "1" ]; then
    echo "清理总开关已关闭，操作停止"
    exit 1
fi

echo "==== 游戏助手：扫描 + 全局清理 ===="
sh "$MODDIR/scan_game.sh"
sh "$MODDIR/global_clean.sh"
echo "完成"
