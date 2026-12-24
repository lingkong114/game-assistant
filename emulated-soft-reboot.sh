#!/system/bin/sh
# KernelSU 模拟软重启前停止本模块后台进程，避免旧服务重复运行。
base_dir="/data/adb/game_assistant"
if [ -f "$base_dir/state/service.pid" ]; then
    kill "$(cat "$base_dir/state/service.pid" 2>/dev/null)" 2>/dev/null
fi
