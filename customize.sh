#!/system/bin/sh
# 游戏助手模块安装脚本。
BASE=/data/adb/game_assistant
MODPATH=${MODPATH:-$PWD}
ui_print "******************************"
ui_print "        游戏助手 v2"
ui_print "   清理 / ADB 自关 / DRM ID 伪装"
ui_print "******************************"

# DRMID 二进制仅支持 arm64。
ABI=$(getprop ro.product.cpu.abi)
case "$ABI" in
    arm64*) ;;
    *) ui_print "! 不支持的CPU架构：$ABI（仅支持 arm64）"; abort "! 安装已终止" ;;
esac

mkdir -p "$BASE/state" "$BASE/drmid" 2>/dev/null
if [ ! -e "$BASE/clean_paths.txt" ]; then
    ( umask 077; printf '%s\n' '/storage/emulated/0/Documents' > "$BASE/clean_paths.txt" ) 2>/dev/null
    chmod 0600 "$BASE/clean_paths.txt" 2>/dev/null
    ui_print "- 已初始化默认自定义清理路径"
fi
if [ ! -f "$BASE/settings.conf" ]; then
    printf 'CLEAN_ENABLED=1\nADB_BOOT=1\nDRM_ENABLED=1\nDRM_SCHEME=\n' > "$BASE/settings.conf"
fi
# 已有配置补齐 DRM 键，不覆盖其它已有设置。
grep -q '^DRM_ENABLED=' "$BASE/settings.conf" 2>/dev/null || printf 'DRM_ENABLED=1\n' >> "$BASE/settings.conf"
grep -q '^DRM_SCHEME=' "$BASE/settings.conf" 2>/dev/null || printf 'DRM_SCHEME=\n' >> "$BASE/settings.conf"

# DRM ID 文件不存在（或为空）时生成 32 字节随机十六进制（64 位）。
if [ ! -s "$BASE/drmid/DRMID" ]; then
    SALT=$(od -An -N32 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
    case "$SALT" in ''|*[!0-9a-f]*) SALT="" ;; esac
    [ "${#SALT}" -eq 64 ] || SALT=$(date +%s%N | sha256sum 2>/dev/null | cut -c1-64)
    printf '%s' "$SALT" > "$BASE/drmid/DRMID"
    ui_print "- DRM ID 伪装：已随机生成伪装ID"
fi
chmod 0600 "$BASE/drmid/DRMID" 2>/dev/null

# AIDL/HIDL 自动探测：优先读取 VINTF 的 IDrmFactory/widevine，其次检查 HAL 库。
DRMFMT=$(cat /vendor/etc/vintf/manifest.xml /vendor/etc/vintf/manifest/*.xml 2>/dev/null | awk '
  /<hal format="/ { f = ($0 ~ /aidl/) ? "aidl" : "hidl" }
  /IDrmFactory\/widevine/ { print f; exit }
')
if [ -z "$DRMFMT" ]; then
    if [ -f /vendor/lib64/libwvaidl.so ] || [ -f /vendor/lib/libwvaidl.so ]; then
        DRMFMT=AIDL
    elif [ -f /vendor/lib64/libwvhidl.so ] || [ -f /vendor/lib/libwvhidl.so ]; then
        DRMFMT=HIDL
    fi
fi
case "$DRMFMT" in
    hidl) DRMSCHEME=B ;;
    *) DRMFMT=AIDL; DRMSCHEME=A ;;
esac
sed -i "s|^DRM_SCHEME=.*|DRM_SCHEME=$DRMSCHEME|" "$BASE/settings.conf" 2>/dev/null
chmod 0600 "$BASE/settings.conf" 2>/dev/null
ui_print "- 检测到 $DRMFMT 通道，启用 $DRMSCHEME 方案"

if [ ! -f "$BASE/target.txt" ]; then
    if [ -f /data/adb/CC_XC/target.txt ]; then
        cp -f /data/adb/CC_XC/target.txt "$BASE/target.txt" 2>/dev/null
        ui_print "- 已迁移旧 CC_XC 的 target.txt"
    fi
    [ -f "$BASE/target.txt" ] || printf 'com.tencent.tmgp.dfm\n' > "$BASE/target.txt"
fi
if [ ! -f "$BASE/external_pkg.txt" ] && [ -f /data/adb/CC_XC/external_pkg.txt ]; then
    cp -f /data/adb/CC_XC/external_pkg.txt "$BASE/external_pkg.txt" 2>/dev/null
    ui_print "- 已迁移旧 CC_XC 的 external_pkg.txt"
fi
[ -f "$BASE/external_pkg.txt" ] || : > "$BASE/external_pkg.txt"
[ -f "$BASE/app_labels.tsv" ] || : > "$BASE/app_labels.tsv"
chmod 0600 "$BASE/settings.conf" 2>/dev/null

# 原始 CC_XC 游戏扫描规则与关键词。
scan_external_games() {
    _tmp="$BASE/.gamescan.tmp"
    _old="$BASE/.gamescan.old"
    rm -f "$_tmp" "$_old"
    grep -v '^#' "$BASE/external_pkg.txt" 2>/dev/null | grep -v '^$' | sort -u > "$_old"
    pm list packages -3 2>/dev/null | sed 's/^package://' | while IFS= read -r _pkg; do
        [ -z "$_pkg" ] && continue
        _is_game=$(dumpsys package "$_pkg" 2>/dev/null | grep -m1 'appCategory="game"')
        _keywords='tmgp|garena|pubg|minecraft|roblox|fortnite|callofduty|freefire|clash|genshin|honkai|arknights|fgo|bluearchive|starrail|cf|dfm|chess|valorant'
        _hit=$(printf '%s\n' "$_pkg" | grep -E -i "$_keywords")
        if [ -n "$_is_game" ] || [ -n "$_hit" ]; then
            printf '%s\n' "$_pkg" >> "$_tmp"
        fi
    done
    cat "$_old" "$_tmp" 2>/dev/null | sort -u > "$BASE/.gamescan.merged"
    printf '# Auto scanned all game packages %s\n' "$(date)" > "$BASE/external_pkg.txt"
    cat "$BASE/.gamescan.merged" >> "$BASE/external_pkg.txt" 2>/dev/null
    rm -f "$_tmp" "$_old" "$BASE/.gamescan.merged"
}

ui_print "- 扫描本机游戏列表..."
if command -v pm >/dev/null 2>&1; then
    scan_external_games
else
    ui_print "  - pm 当前不可用，跳过安装时扫描"
    [ -f "$BASE/external_pkg.txt" ] || : > "$BASE/external_pkg.txt"
fi

if [ ! -f "$BASE/games.txt" ]; then
    cat "$BASE/target.txt" "$BASE/external_pkg.txt" 2>/dev/null | grep -v '^#' | grep -v '^$' | sort -u > "$BASE/games.txt"
    ui_print "- 已生成初始游戏选择列表 ($(grep -c . "$BASE/games.txt" 2>/dev/null) 个)"
else
    ui_print "- 保留已有游戏选择列表"
fi

cp -f "$MODPATH/scan_game.sh" "$BASE/scan_game.sh" 2>/dev/null
cp -f "$MODPATH/global_clean.sh" "$BASE/global_clean.sh" 2>/dev/null
chmod 0755 "$BASE/scan_game.sh" "$BASE/global_clean.sh" 2>/dev/null

for _f in "$MODPATH"/*.sh; do
    [ -e "$_f" ] && set_perm "$_f" 0 0 0755
done
# DRMID 二进制、注入器与适配脚本统一 0755。
set_perm_recursive "$MODPATH/bin/drmid" 0 0 0755 0755
chmod 0600 "$BASE/settings.conf" 2>/dev/null

ui_print "- 配置目录：$BASE"
ui_print "- WebUI：游戏助手模块页面"
if [ -d /data/adb/modules/CC_XC ]; then
    ui_print "! 检测到旧 CC_XC 模块，建议先卸载，避免两套清理服务同时运行"
fi
ui_print "- 安装完成，重启后生效"
