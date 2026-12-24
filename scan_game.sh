#!/system/bin/sh
# 扫描本机第三方游戏并追加到游戏选择列表，保留 CC_XC 的扫描规则。
if [ -f "${0%/*}/common.sh" ]; then
    MODDIR=${0%/*}
else
    MODDIR=/data/adb/modules/game_assistant
fi
. "$MODDIR/common.sh"

_tmp="$BASE/.gamescan.tmp"
_old="$BASE/.gamescan.old"
rm -f "$_tmp" "$_old"
grep -v '^#' "$EXTERNAL_FILE" 2>/dev/null | grep -v '^$' | sort -u > "$_old"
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
printf '# Auto scanned all game packages %s\n' "$(date)" > "$EXTERNAL_FILE"
cat "$BASE/.gamescan.merged" >> "$EXTERNAL_FILE" 2>/dev/null
_found=$(grep -c . "$BASE/.gamescan.merged" 2>/dev/null)
if [ -f "$_tmp" ]; then
    cat "$GAMES" "$TARGET_FILE" "$_tmp" 2>/dev/null | grep -v '^#' | grep -v '^$' | sort -u > "$GAMES.tmp.$$"
    mv -f "$GAMES.tmp.$$" "$GAMES" 2>/dev/null
    write_log "SCAN 完成，发现 ${_found:-0} 个游戏，已合并到游戏列表"
    echo "扫描完成：发现 ${_found:-0} 个游戏"
else
    write_log "SCAN 完成，没有新增匹配游戏"
    echo "扫描完成：没有新增匹配游戏"
fi
rm -f "$_tmp" "$_old" "$BASE/.gamescan.merged"
