# 游戏助手（Game Assistant）

版本：v2  
作者：凌空  
模块 ID：`game_assistant`

游戏助手是一个 KernelSU 模块，提供游戏残留清理、游戏选择、开机自动关闭 ADB 和 DRM ID 伪装功能。

## 首页运行状态

- 右上角显示模块服务运行状态：正常时为绿色“运行中”，异常时为红色“未运行”。
- 首页守护卡片显示已选游戏的图标和昵称，并标记“守护中 / 待选择 / 未运行”。
- 设备信息精简为设备、系统、运行环境 3 行。
- 运行状态依据 `service.pid` 与心跳文件判断；设备信息读取系统属性、`/proc/meminfo` 和当前内核版本。
- 首页可见时每 15 秒刷新一次，页面不可见时停止刷新。

## 清理

- 清理总开关：关闭后，开机清理、游戏退出清理、手动清理和模块操作按钮清理均不执行。
- 清理内容：
  - 多用户 `/data/user/<id>/<pkg>/files/ano_tmp`
  - 游戏 `/data/data/<pkg>/cache` 与 `/sdcard/Android/data/<pkg>/cache`
  - `dropbox`、`usagestats`、`appops.xml`、`ifw`、`ndebugsocket`
  - `anr`、`tombstones`、`logd`、`update_engine`、`bootstat`、`perfprofd`
  - `vendor/logs`、`persist/log`
  - inotify 上限设置
  - 自定义清理路径，默认包含 `/storage/emulated/0/Documents`
- 触发方式：
  - 开机后清理所有已选游戏；启动阶段不触发自定义路径清理
  - 常驻服务每 2 秒检测游戏进程，单个游戏退出后清理；同一轮检测到至少一个已选游戏退出时，额外清理一次自定义路径
  - WebUI 点击“立即清理”（清理已选游戏、设备痕迹，并执行一次自定义路径清理；若 `games.txt` 尚未生成，则只执行自定义路径清理）
  - 执行 `/data/adb/game_assistant/global_clean.sh`（同样会执行自定义路径清理）
  - 模块“操作”按钮：扫描游戏并执行全局清理（同样会执行自定义路径清理）
  - 执行 `/data/adb/game_assistant/scan_game.sh` 更新游戏列表

## 自定义清理路径

清理页可查看、添加或删除额外要清理的目录和文件。清单保存在 `/data/adb/game_assistant/clean_paths.txt`，每行一个路径，权限为 `0600`；文件不存在时默认写入一行 `/storage/emulated/0/Documents`，已存在的文件（包括空文件）不会被重新填入默认值。

- 仅允许 `/storage/emulated/0` 与 `/data/media/0` 下的条目；这两个根目录本身、`/`、空路径、相对路径、含 `.` / `..` 路径段、重复斜杠及换行/制表/控制字符的条目会被过滤，末尾斜杠会被去掉。
- `/sdcard` 与 `/storage/self/primary`（及其子路径）会映射到 `/storage/emulated/0`，子路径的相对部分保持不变。
- 清理前会校验真实路径（`readlink -f`）位于允许根内（兼容系统解析出的 canonical 根别名）；父目录经符号链接逃出允许根，或最终项真实路径越界时跳过。
- 目录：清理时连同目录本身及全部内容（含隐藏项、子目录、文件）递归删除，不保留空目录；包括 `jya2` 在内的子目录不做特殊保留。
- 文件与符号链接：文件删除该项本身；最终项是符号链接时只删除链接本身，不跟随链接目标，并校验父目录真实路径仍在允许根内。
- 路径当前可以不存在，便于预先添加后由游戏或应用创建；清理时跳过不存在的项。日志只记录处理数量，不记录具体路径。
- 添加会规范化并去重；删除按规范化后的路径精确匹配，删掉最后一项后保留空文件。
- 命令：

```sh
sh /data/adb/modules/game_assistant/ctl.sh cleanpaths
sh /data/adb/modules/game_assistant/ctl.sh cleanpaths list
sh /data/adb/modules/game_assistant/ctl.sh cleanpaths add '/storage/emulated/0/Movies'
sh /data/adb/modules/game_assistant/ctl.sh cleanpaths remove '/storage/emulated/0/Movies'
```

`list` 每行输出 `路径<TAB>类型`，类型为 `dir`、`file`、`link` 或 `missing`；添加和删除成功输出 `OK`，非法路径返回 `ERR:invalid_path`，重复添加返回 `ERR:exists`，删除不存在的条目返回 `ERR:not_found`，均以非零状态退出。

## 游戏选择

- 读取本机第三方应用，显示应用图标、名称和包名，支持搜索、多选、保存和移除。
- 已选游戏保存在 `/data/adb/game_assistant/games.txt`，重启设备或重新打开 WebUI 后仍然保留。
- `target.txt` 和 `external_pkg.txt` 分别作为初始列表和扫描结果保留。
- `scan_game.sh` 以及“操作”按钮会把扫描到的游戏合并进 `games.txt`，因此扫描可能重新加入已经移除的游戏。
- 应用名称缓存在 `/data/adb/game_assistant/app_labels.tsv`；缓存缺失时直接显示包名。

## 开机自动关闭 ADB

- 开机自动关闭 ADB：开启后，开机完成时关闭 ADB、关闭 ADB WiFi 并停止 `adbd`。
- “立即关闭 ADB”按钮立即执行关闭。
- 关闭失败时，失败原因写入 `/data/adb/game_assistant/state/adb_error`，WebUI 会显示原因。

## DRM ID 伪装

模块对 Widevine DRM 相关进程注入 hook，把设备对外提供的 DRM ID 伪装为模块配置的值。

- **开关**：配置键 `DRM_ENABLED`（`1` 开启，`0` 关闭），默认开启。WebUI 的“DRM ID”页面提供总开关。
- **方案**：配置键 `DRM_SCHEME`，默认 `A`。
  - 方案 A：AIDL 通道，需要目标环境提供 `libbinder_ndk`。
  - 方案 B：HIDL 通道，需要目标环境提供 `libwvhidl`。
  - 安装时自动探测：读取 VINTF manifest 中 `IDrmFactory/widevine` 的 `format`，或检查 `/vendor/lib64`、`/vendor/lib` 下的 `libwvaidl.so`、`libwvhidl.so`；探测到 HIDL 时写入 `DRM_SCHEME=B`，其余情况写入 `DRM_SCHEME=A`。
  - 可在 WebUI 切换，或执行 `scheme A` / `scheme B`。切换会结束已匹配的 DRM 进程、清空 `.hal_pids`，等待约 3 秒后按新方案重新设置属性并注入（开关关闭时不注入）。
- **DRM ID**：
  - 保存于 `/data/adb/game_assistant/drmid/DRMID`，同时写入系统属性 `persist.vendor.wvid`。
  - 安装时若 ID 文件不存在或为空，会生成 32 字节随机数据的十六进制串（64 位）并设置权限 `600`。
  - 自定义 ID：只接受 2–64 位、偶数长度的十六进制；`set` 与 WebUI“保存并应用”先写属性，再写 ID 文件和权限 `600`，不结束正在运行的 DRM 进程。
  - 随机 ID：执行 `random` 或 WebUI“随机生成”，重新生成 64 位十六进制，先写属性、再写文件和权限 `600`，同样不结束 DRM 进程。
  - 修改 ID、切换方案、重新注入、开启或关闭后，会执行 `am force-stop flar2.devcheck`，避免该检测应用缓存旧值（与源模块行为一致）。
- **注入状态**：扫描 cmdline 匹配 `*android.hardware.drm*widevine*` 或 `*mediadrmserver*` 的进程，检查其 `/proc/<pid>/maps` 是否包含 `DRMID_A_` 或 `DRMID_B_`。`INJECTED=1` 表示至少一个目标进程已注入，`INJECTED_SCHEME` 为该进程使用的方案。
- **注入流程**：`DRMID.sh` 把对应方案的 `DRMID-A.so` / `DRMID-B.so` 复制到 `/data/local/tmp/DRMID_<方案>_<pid>_<脚本pid>.so`，设置 `chcon u:object_r:shell_data_file:s0`，再通过 `DRMID-inject` 注入目标进程；成功后删除临时副本。
- **B 方案的显示差异**：B 方案不是把 `persist.vendor.wvid` 的 64 位十六进制文本直接塞进 DRM ID，而是先解码成 32 字节原始数据，再写入目标 DRM ID 字符串。检测软件如果以 Base64 或其它格式显示这段原始数据，显示文本不会等于属性中的 64 位十六进制串。应比较 `hex → 32 字节 → 检测软件编码` 后的值，而不是直接比较字符串。
- **开机与常驻**：
  - 开机完成后服务先做一次运行时 SELinux 规则补充（`drmid_ctl.sh sepolicy`，仅一次），同步一次 ID 属性（`drmid_ctl.sh sync`），再补一次 `tick`；三步都在后台执行，不阻塞心跳和清理主循环。
  - 常驻循环中每 10 个 2 秒循环调用一次 `drmid_ctl.sh tick`（约 20 秒）。`tick` 不再周期覆盖属性，避免与 WebUI 写入新 ID 竞争；属性由开机 `sync`、开关、随机/自定义 ID 和重新注入命令维护。
  - `tick` 在开关关闭或 ID 无效时直接退出；开启时若存在匹配目标进程则调用 `DRMID.sh`，不再重写 `persist.vendor.wvid`。
- **WebUI**：DRM ID 页面显示开关、注入状态、当前 ID/属性、方案、目标进程数量和 HAL，支持切换方案、保存自定义 ID、随机生成、重新注入；DRM 标签页可见时每 5 秒刷新一次状态。
- **命令**：

```sh
sh /data/adb/modules/game_assistant/drmid_ctl.sh status
sh /data/adb/modules/game_assistant/drmid_ctl.sh sync
sh /data/adb/modules/game_assistant/drmid_ctl.sh tick
sh /data/adb/modules/game_assistant/drmid_ctl.sh on
sh /data/adb/modules/game_assistant/drmid_ctl.sh off
sh /data/adb/modules/game_assistant/drmid_ctl.sh scheme A
sh /data/adb/modules/game_assistant/drmid_ctl.sh scheme B
sh /data/adb/modules/game_assistant/drmid_ctl.sh set 00112233445566778899aabbccddeeff
sh /data/adb/modules/game_assistant/drmid_ctl.sh random
sh /data/adb/modules/game_assistant/drmid_ctl.sh reinject
```

- **命令行为**：
  - `on`：打开配置开关，将 `persist.vendor.wvid` 设置为当前 ID，并立即尝试注入。
  - `off`：关闭配置开关，`kill -9` 所有匹配的 DRM 进程，清空 `.hal_pids`，清空 `persist.vendor.wvid`。
  - `set <hex>` / `random`：只更新 ID 文件和属性，不结束进程；需要刷新注入状态时使用 `reinject` 或切换方案。
  - `reinject`：开关关闭时返回 `ERR:disabled`；开启时同步属性并执行 `DRMID.sh`。
  - 失败时输出 `ERR:<原因>` 并以非 0 状态退出。
- **`status` 输出字段**（`KEY=value`，每行一项）：

```text
ENABLED=...
SCHEME=...
ID=...
PROP=...
INJECTED=0/1
INJECTED_SCHEME=...
TARGET_COUNT=...
HAL=...
```

- **依赖与限制**：
  - 仅支持 arm64，安装脚本会在非 arm64 设备上终止安装。
  - 需要设备具备 Widevine DRM HAL，并且目标进程正在运行；否则 `TARGET_COUNT=0`，不会发生注入。
  - 方案 A 需要 `libbinder_ndk`，方案 B 需要 `libwvhidl`。
  - SELinux：模块根目录的 `sepolicy.rule` 提供 8 条静态规则，允许 `vendor_hal_drm_widevine`、`hal_drm_default`、`hal_drm_widevine`、`mediadrmserver` 读取、映射、执行 `shell_data_file` 文件并搜索其目录。开机时另执行一次运行时兜底：用 `ksud`（或 `/data/adb/ksu/bin/ksud`）对 4 个域各执行 2 次 `sepolicy patch`（file 规则、dir 规则，单条规则作为一个 argv）；没有 `ksud` 时静默跳过，静态规则仍保留。该步骤只在开机执行一次，不进入 20 秒循环。
  - 注入依赖系统版本、ROM 的 DRM HAL 实现和 SELinux 策略；脚本若真机注入未成功，需以诊断结果与真机实测为准。
- **数据路径**：
  - ID 文件：`/data/adb/game_assistant/drmid/DRMID`
  - 进程缓存：`/data/adb/game_assistant/drmid/.hal_pids`
  - 注入脚本：`/data/adb/modules/game_assistant/bin/drmid/DRMID.sh`
  - 注入二进制：`/data/adb/modules/game_assistant/bin/drmid/DRMID-inject`、`DRMID-A.so`、`DRMID-B.so`
  - 临时注入副本：`/data/local/tmp/DRMID_<方案>_<pid>_<脚本pid>.so`（注入成功后删除，异常中断的残留由脚本兜底清理）

## 设置与数据目录

模块目录：`/data/adb/modules/game_assistant`  
数据目录：`/data/adb/game_assistant`

`settings.conf`：

```text
CLEAN_ENABLED=1
ADB_BOOT=1
DRM_ENABLED=1
DRM_SCHEME=A
```

- `CLEAN_ENABLED=0`：关闭清理功能。
- `ADB_BOOT=0`：关闭开机自动关闭 ADB。
- `DRM_ENABLED=0`：关闭 DRM ID 伪装，`off` 时同时结束已注入的 DRM 进程并清空属性。
- `DRM_SCHEME`：`A` 或 `B`，安装时按设备 HAL 自动探测写入。
- 修改配置文件后无需额外操作，常驻服务会在下一轮循环中读取新值。

运行数据：

```text
/data/adb/game_assistant/settings.conf
/data/adb/game_assistant/games.txt
/data/adb/game_assistant/clean_paths.txt
/data/adb/game_assistant/target.txt
/data/adb/game_assistant/external_pkg.txt
/data/adb/game_assistant/app_labels.tsv
/data/adb/game_assistant/run.log
/data/adb/game_assistant/state/heartbeat
/data/adb/game_assistant/state/service.pid
/data/adb/game_assistant/state/adb_error
/data/adb/game_assistant/state/running/
/data/adb/game_assistant/drmid/DRMID
/data/adb/game_assistant/drmid/.hal_pids
```

## 文件结构

```text
game_assistant/
├── module.prop
├── customize.sh
├── service.sh
├── ctl.sh
├── common.sh
├── drmid_ctl.sh
├── scan_game.sh
├── global_clean.sh
├── action.sh
├── uninstall.sh
├── emulated-soft-reboot.sh
├── sepolicy.rule
├── README.md
├── bin/
│   └── drmid/
│       ├── DRMID-inject
│       ├── DRMID-A.so
│       ├── DRMID-B.so
│       └── DRMID.sh
├── META-INF/
└── webroot/              # WebUI 页面资源
```

## 卸载

在 KernelSU Manager 中卸载模块并重启设备。卸载脚本会停止本模块常驻服务；仅当 `persist.vendor.wvid` 仍等于本模块保存的 DRM ID 时清空该属性；结束匹配的 Widevine/mediadrmserver 进程以退出已注入的 hook；最后删除 `/data/adb/game_assistant` 下的配置、游戏选择、日志、DRM ID 和运行状态，不会删除其它模块的数据。
