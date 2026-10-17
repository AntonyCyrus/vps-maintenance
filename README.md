from pathlib import Path
import pypandoc

content = r"""# vps-maintenance 2.2.0（简体中文）

面向 **Debian / Ubuntu VPS** 的自动维护工具。基于 APT、systemd 定时器及 `flock`，提供安全更新、常规升级、可选全面升级、自动清理、按需重启、健康检查、维护日志和工具自身版本管理。

本项目脚本、注释、运行提示及文档使用**简体中文、UTF-8（无 BOM）、Unix LF**。Linux 命令、文件路径、配置键、软件包名称和 systemd 指令保持英文，确保 Bash 和 SSH 终端能够正确处理。

> **发布与测试声明**

> 本工具的部署回滚**不等于** APT 软件包升级回滚；普通软件包升级通常直接替换旧版本，无法保证自动回退。

## 一、项目简介与功能范围

本项目以系统级自动维护为目标，尽量减少日常人工操作，但保留对高风险行为的配置控制。主要能力如下：

- 每日检查并安装符合安全更新策略的软件包。
- 每月在指定日期执行常规软件包升级。
- 经管理员开启后，在指定日期执行 `full-upgrade`，并限制升级事务删除软件包。
- 协调同一天的升级任务，避免有意重复执行两次成功升级；广泛升级失败时尝试补偿安全更新。
- 清理 APT 过期缓存、超期归档日志，以及通过检查的自动安装依赖包。
- 在符合条件时清理 APT 管理的旧内核，保护当前运行内核和回退版本。
- 在配置授权且满足维护窗口时按需重启。
- 在开机后执行系统级健康检查，并支持自定义业务健康检查脚本。
- 保存维护日志、执行历史、模拟升级与删除计划。
- 支持从旧版执行覆盖安装、部署备份及工具层回滚。
- 为可信签名发布包的在线或离线更新提供接口。

**明确不保证的能力：** 自动跨发行版升级、任意业务零中断、自动恢复所有已升级软件包、自动证明所有网站或代理业务完全健康、对全部云厂商内核实施无条件删除。

## 二、支持系统与兼容性边界

| 发行版 | 版本 | 代号 | 说明 |
| --- | --- | --- | --- |
| Debian | 11 | Bullseye | 基础识别与兼容目标；须确认延长安全维护来源 |
| Debian | 12 | Bookworm | 基础识别与兼容目标 |
| Debian | 13 | Trixie | 基础识别与兼容目标 |
| Ubuntu LTS | 20.04 | Focal | 基础识别与兼容目标；须确认 Ubuntu Pro/ESM 等安全维护来源 |
| Ubuntu LTS | 22.04 | Jammy | 基础识别与兼容目标 |
| Ubuntu LTS | 24.04 | Noble | 基础识别与兼容目标 |

项目通过 `/etc/os-release` 识别发行版、版本及代号。使用 systemd、APT 和 dpkg 的常规 VPS 是主要适用场景。

Debian 11、Ubuntu 20.04 的标准支持期已结束，不能把 `apt update` 成功等同于仍有完整安全支持。Ubuntu Pro/ESM、HWE 内核、snap、cloud-init、netplan、云厂商定制内核及第三方软件源需要单独验证。Debian testing、Ubuntu 非 LTS 版本不在此表列出的兼容目标内。

## 三、部署前准备

首次安装、覆盖升级或测试自动重启前，请先完成：

1. 创建云平台磁盘快照，或至少备份关键配置与业务数据。
2. 确认云厂商控制台、救援模式或其他独立管理通道可用。
3. 检查系统是否正在执行其他 APT/dpkg 操作。
4. 核实系统时间、APT 仓库、磁盘空间和关键服务状态。
5. 从可信来源取得源码或发布压缩包，并核实发布文件真实性。
6. 优先在测试 VPS 上完成安装、升级、清理与重启演练。

可以预先安装基础依赖：

```bash
sudo apt-get update
sudo apt-get install util-linux unattended-upgrades
```

安装器可能还需要其源码规定的其他工具或依赖。不要把上述两条命令理解为所有环境中唯一需要的依赖。

## 四、首次安装与旧版原地覆盖升级

### 4.1 从 GitHub 获取源码

将以下地址中的 `用户名` 替换为真实 GitHub 用户名或组织名：

```bash
git clone https://github.com/AntonyCyrus/vps-maintenance.git vps-maintenance
cd vps-maintenance
```

也可以下载可信 ZIP 包，解压后进入**包含 `install.sh` 的目录**。

### 4.2 首次安装

```bash
sudo bash install.sh
sudo vps-maintenance doctor
sudo vps-maintenance status
```

### 4.3 已安装旧版的 VPS 覆盖升级

无需先执行卸载程序：

```bash
cd vps-maintenance
sudo bash install.sh --upgrade
sudo vps-maintenance doctor
sudo vps-maintenance status
```

2.2.0 的迁移流程旨在获取维护锁、备份受管理文件和定时器状态、合并旧配置、准备新版本目录、校验并切换。部署备份路径记录于：

```text
/var/lib/vps-maintenance/last-backup
```

早期预览版 README 曾使用 `/var/backups/vps-maintenance/` 作为部分备份目录说明；不能假设所有旧版都采用 2.2.0 的路径。升级前应检查实际安装器与现有文件。

旧版的 `maintenance-*` 兼容入口可能仍保留在磁盘上；迁移后旧定时器应停用。**不要手动调用遗留脚本**，以免绕过新版调度和日志机制。

> **迁移风险：** 覆盖安装和工具层回滚不等于业务无损保证。不同旧版、人工修改过的 systemd 单元或 APT 配置可能需要人工恢复；首次升级前应保存快照并核实安装器的实际备份结果。

## 五、配置文件

主要配置文件：

```text
/etc/vps-maintenance/config.conf
```

编辑命令：

```bash
sudo nano /etc/vps-maintenance/config.conf
```

完整默认值以发布包内的 `config/defaults.conf` 为准。配置文件采用严格键值格式，**不要将其写成任意可执行的 Bash 脚本**。具体是否允许引号、空格及哪些配置键可用，应以当前版本配置解析器和默认文件为准。

### 5.1 主要配置项

| 配置项 | 作用 | 说明 |
| --- | --- | --- |
| `AUTO_SECURITY_UPDATE` | 自动安全更新 | 早期版本默认 `yes` |
| `AUTO_PACKAGE_UPGRADE` | 自动常规升级 | 早期版本默认 `yes` |
| `AUTO_FULL_UPGRADE` | 自动全面升级 | 早期版本默认 `no`，由管理员主动开启 |
| `AUTO_CLEANUP` | 自动清理 | 清理缓存、日志等 |
| `AUTO_AUTOREMOVE` | 清理自动安装的无用依赖包 | 早期预览版仅模拟；2.2.0 文档描述为满足安全条件后可执行 |
| `AUTO_REBOOT` | 按需自动重启 | 早期版本默认 `no` |
| `ALLOW_THIRD_PARTY_UPGRADES` | 第三方仓库升级控制 | 实际生效规则需验证 |
| `REQUIRE_BOOT_VERIFICATION` | 内核启动验证 | 2.2.0 文档描述了相关健康检查流程 |
| `TIMEZONE` | 维护窗口时区 | 早期版本默认 `Asia/Shanghai` |
| `REBOOT_WINDOW` | 自动重启窗口 | 早期版本默认 `05:00-05:30` |
| `JOURNAL_RETENTION_DAYS` | journald 日志保留天数 | 早期版本默认 `30` |
| `KERNEL_KEEP_COUNT` | 目标内核保留数量 | 早期版本默认 `3`；2.2.0 文档描述了基础清理逻辑 |

**重要：** 这张表合并了两个版本的配置说明，不代表每个键在任意旧版中都已生效。安装后应检查实际的 `config.conf`、`config/defaults.conf`、`doctor` 输出及脚本实现。尤其不要仅因配置中出现 `KERNEL_KEEP_COUNT=3` 就认定旧内核一定会被删除。

### 5.2 配置授权与自动执行

自动维护采用一次配置、后续按计划执行的模式。启用 `AUTO_FULL_UPGRADE`、`AUTO_AUTOREMOVE` 或 `AUTO_REBOOT` 后，任务不应在每次运行时要求交互式确认；但安全检查未通过时，相关操作可以跳过并写入日志。

开启自动重启前，应确认关键服务可在重启后自行恢复，并核实实际维护窗口。

## 六、默认自动维护计划

2.2.0 文档描述的默认调度为：

| 时间 | 任务 | 规则 |
| --- | --- | --- |
| 每天 02:00 | 统一升级调度 | 依日期和配置选择安全、常规或全面升级 |
| 每月 4、11、18、25 日 02:00 | 常规升级 | 取代当天独立安全更新的主要升级流程 |
| 每月 8、22 日 02:00 | 全面升级 | 仅在启用时执行；失败时尝试安全更新补偿 |
| 其他日期 02:00 | 安全更新 | 仅处理安全更新策略允许的内容 |
| 每月 28 日 03:30 | 系统清理 | 缓存、日志、合格的无用依赖与旧内核 |
| 每天 05:00 | 按需重启检查 | 仅在授权、需要重启且处于窗口内执行 |
| 每次系统启动后 | 健康检查 | 记录当前内核验证状态 |

上述时间按 2.2.0 文档中的**东八区**说明。早期预览版的定时器按宿主机时区运行，重启判断则单独读取配置时区，因此在具体 VPS 上务必核对：

```bash
timedatectl
systemctl list-timers --all
```

如需确定某个 systemd 定时器的实际下次执行时间，以目标系统中已安装单元和 `systemctl list-timers` 的结果为准。

### 6.1 同日升级去重

2.2.0 使用统一调度，目的是避免同一天重复执行两次成功升级：

- 常规升级日：优先执行常规升级。
- 全面升级日：启用时优先执行全面升级。
- 其他日期：执行安全更新。
- 广泛升级失败时：尝试补偿安全更新，避免因常规任务失败而遗漏安全补丁。

APT 元数据刷新仍可能发生多次；不应把“任务去重”理解为绝对只运行一次 `apt update`。安全更新来源和失败补偿应在真实 VPS 上验证。

## 七、安全更新与 APT 仓库

安全更新通过 `unattended-upgrades` 及相关 APT 配置处理。Debian 和 Ubuntu 的安全仓库命名不同，例如：

- Debian：`bookworm-security`、`trixie-security`。
- Ubuntu：`jammy-security`、`noble-security`。

仓库名称只是候选识别信息，不能替代对实际 APT Release 元数据、签名、优先级和待升级包来源的检查。

Ubuntu Pro/ESM、第三方仓库和云厂商镜像可能使用不同的安全更新来源。部署前应验证实际仓库过滤规则，避免错误地扩大或缩小更新范围。

常规与全面升级使用禁止升级事务自动删除软件包的保护策略（例如 `--no-remove`），但**不能保证软件包升级过程中服务零中断**。本工具不应自动执行 Debian 或 Ubuntu 的跨发行版升级。

## 八、自动清理与旧软件包管理

### 8.1 APT 缓存与旧日志

清理任务包括 APT 过期下载缓存和超期 journald 归档日志。典型底层命令包括：

```bash
sudo apt-get autoclean
sudo journalctl --vacuum-time=30d
```

这些命令是机制说明，不要求管理员在自动任务运行后再重复执行。`journalctl --vacuum-time` 主要作用于可清理的归档日志，实际回收空间可能受活动日志文件影响。

### 8.2 自动安装的无用依赖包

2.2.0 文档描述的策略是：

1. 升级后经过规定的观察期。
2. 系统级健康检查通过。
3. 先模拟 `autoremove`，保存候选删除计划。
4. 候选包全部符合 APT 自动安装及保护规则。
5. 不涉及受保护内核、关键包或其他无法证明安全的对象。
6. 条件满足才执行删除，否则保留并记录原因。

不使用 `--purge` 删除软件配置文件。不能把 `apt autoremove` 简单理解为“只删除旧版本”：它依据依赖关系及自动安装标记判断哪些包不再需要。

普通软件包升级通常会直接替换旧版，不会保留一份完整旧版本供本工具删除或回滚。

### 8.3 旧内核保留

目标是保留**当前运行内核及最近两个符合条件的已安装回退内核**，总目标至少三个版本。只有新内核已实际启动并通过规定的验证后，才考虑删除超额旧内核。

例如先后实际安装：

```text
6.1.0-20
6.1.0-21
6.1.0-23
```

若 `6.1.0-22` 从未安装，工具不会为了凑齐连续版本而安装它。后续成功启动 `6.1.0-24` 后，理论保留目标为 `6.1.0-24`、`6.1.0-23`、`6.1.0-21`；`6.1.0-20` 只有在通过所有保护检查后才可清理。

**清理边界：**

- 只考虑识别为 APT 管理的 `linux-image-*` 内核包。
- 不删除当前正在运行的内核。
- 不删除仍受依赖或其他保护规则约束的内核。
- 删除计划涉及额外软件包时跳过。
- 云厂商定制内核、HWE、特殊内核元包及第三方内核可能无法自动识别，按保守策略处理。
- `KERNEL_KEEP_COUNT=3` 是保留目标，不是对所有系统强制执行的绝对上限。

## 九、健康检查与按需重启

### 9.1 系统级健康检查

2.2.0 文档描述了开机后健康检查及当前运行内核状态记录。APT/dpkg 检查通过，只能证明系统包管理状态满足检查条件，**不能证明业务服务完全正常**。

可将自定义检查脚本放在：

```text
/etc/vps-maintenance/health.d/*.sh
```

按 2.2.0 文档要求，脚本应由 root 拥有，权限为 `700`、`750` 或 `755`，单个检查最长 90 秒。业务检查可针对 SSH、网站、代理、数据库等关键服务编写，但应先在测试 VPS 上验证。

### 9.2 自动重启

自动重启需要同时满足：

1. 管理员已启用 `AUTO_REBOOT`。
2. 系统检测到需要重启。
3. 当前时间位于允许的维护窗口。
4. 没有其他阻止重启的维护条件。

重启前应保存必要状态；启动后由健康检查记录运行内核及检查结果。错过窗口时，应核实目标系统实际的顺延与再次触发行为。

系统级健康检查无法替代外部可用性监控；如果 VPS 在重启后无法联网，服务器内部日志也可能无法被远程读取。

## 十、命令行管理

以下为两份 README 中列出的管理命令，使用前应以安装版本的 `--help` 或命令输出核对：

```bash
# 系统与配置自检
sudo vps-maintenance doctor

# 查看维护状态、定时器及相关信息
sudo vps-maintenance status

# 查看版本
sudo vps-maintenance version

# 查看最近维护日志
sudo vps-maintenance logs

# 列出日志文件
sudo vps-maintenance logs --files

# 模拟维护计划
sudo vps-maintenance dry-run

# 执行系统/业务健康检查
sudo vps-maintenance run health

# 手动执行安全更新
sudo vps-maintenance run security

# 手动执行常规升级
sudo vps-maintenance run packages

# 手动执行全面升级（受配置控制）
sudo vps-maintenance run full

# 手动执行清理
sudo vps-maintenance run cleanup

# 按需重启检查（受配置控制）
sudo vps-maintenance run reboot
```

> **注意：** `run security`、`run packages`、`run full` 可能执行真实 APT 更新，不是 dry-run。`run cleanup` 在启用对应策略且检查通过时也可能真实删除软件包；`run reboot` 可能触发真实重启。首次测试请优先使用 `dry-run`，并检查保存的计划。

## 十一、日志、历史记录与排查

2.2.0 文档列出的记录位置：

| 路径或命令 | 内容 |
| --- | --- |
| `/var/lib/vps-maintenance/logs/` | 维护任务详细日志 |
| `/var/lib/vps-maintenance/history.tsv` | 任务执行历史 |
| `/var/lib/vps-maintenance/plans/` | 升级与删除模拟计划 |
| `/var/lib/vps-maintenance/last-upgrade` | 最近升级记录（若当前构建生成） |
| `/var/lib/vps-maintenance/last-verified-kernel` | 最近通过验证的运行内核（若当前构建生成） |
| `journalctl -t vps-maintenance` | 带项目标识的系统日志 |
| `journalctl -u <服务名>` | 对应 systemd 服务的详细输出 |

常用排查命令：

```bash
sudo vps-maintenance logs
sudo vps-maintenance logs --files
sudo vps-maintenance status
sudo vps-maintenance doctor
journalctl -t vps-maintenance --no-pager
systemctl list-timers --all
```

日志与模拟计划可能包含仓库地址、软件包版本及服务信息，应限制目录访问权限，避免泄露环境细节。若日志中出现认证信息、访问令牌或密码，应立即调整记录方式并处理泄露风险。

发生错误时，建议先保存 `doctor`、`status`、最近一次任务日志、APT/dpkg 状态及删除模拟计划，再决定是否重试。不要在未知原因下反复强制执行升级或删除。

## 十二、工具自身更新与可信发布

### 12.1 检查远程版本

```bash
sudo vps-maintenance update --check
```

2.2.0 文档描述：该命令从以下文件指定的 HTTPS 地址获取发布清单：

```text
/etc/vps-maintenance/release-url
```

并使用以下可信公钥环验证独立签名：

```text
/etc/vps-maintenance/trusted-release-keyring.gpg
```

### 12.2 使用本地签名包更新

```bash
sudo vps-maintenance update --file /path/release.zip
```

2.2.0 文档要求对应的 `.asc` 签名有效后才允许安装。

**信任初始化要求：** 项目不应自动信任任意 GitHub 仓库；发布者必须建立发布签名机制、公布可通过独立可信渠道核对的公钥指纹，并完成可信密钥初始化。项目不附带开发者私钥。

早期预览版的 `update --check` 仅提示人工检查发布渠道；请勿将旧版行为与 2.2.0 的签名验证接口混为一谈。真正使用前必须核实当前构建的实现、密钥来源和发布文件格式。

### 12.3 源码覆盖更新

从可信仓库拉取并核对源码后，也可使用：

```bash
sudo bash install.sh --upgrade
```

这属于工具自身部署升级，不应被理解为自动升级整个 Debian/Ubuntu 发行版。

## 十三、工具层回滚与卸载

### 13.1 回滚最近一次部署

```bash
sudo vps-maintenance rollback
```

2.2.0 文档将其定义为恢复最近部署备份中的项目文件及调度状态。**不会撤销已经安装的 APT 软件包或内核更新。**

回滚前应检查备份是否存在、路径是否正确，以及当前维护任务是否正在运行。回滚后执行：

```bash
sudo vps-maintenance doctor
sudo vps-maintenance status
```

### 13.2 卸载

在源码目录中：

```bash
sudo bash uninstall.sh
```

早期 README 描述卸载器会保留配置、历史版本、备份及日志；具体保留和恢复范围以当前 `uninstall.sh` 为准。

卸载后应核对 Debian/Ubuntu 自带的 `apt-daily.timer`、`apt-daily-upgrade.timer` 等更新定时器是否恢复为安装前预期状态。**不要假设所有环境原本都启用了这些定时器。**

## 十四、测试与验收

### 14.1 本地静态检查

在源码根目录执行：

```bash
bash tests/check.sh
```

静态检查通过不等于生产安全。尤其不能证明真实网络、APT 软件源、内核启动、云厂商驱动、自动重启及回滚一定成功。

### 14.2 真实 VPS 建议测试顺序

1. 创建 VPS 快照，记录安装前的定时器、内核、APT 源及关键服务状态。
2. 执行安装或旧版覆盖升级。
3. 运行 `doctor`、`status` 和 `dry-run`。
4. 核对安全更新候选来源、APT pinning 与第三方软件源。
5. 手动测试安全更新及常规升级，检查日志。
6. 在测试机上启用并测试全面升级。
7. 查看 `plans/` 中的删除计划，确认不会删除关键软件包。
8. 在可恢复的测试环境中验证新内核启动、健康检查及旧内核保留。
9. 验证自动重启维护窗口及重启后的服务恢复。
10. 验证旧版原地迁移、失败恢复、工具回滚和卸载。
11. 对六个目标发行版分别记录结果，不能只用一个 Debian 版本的结果代表全部平台。

测试时应特别覆盖：Ubuntu Pro/ESM、云厂商定制内核、HWE、第三方仓库、网络/SSH 连接、APT 锁竞争、磁盘空间不足和中途失败场景。

## 十五、简体中文与 SSH 终端编码

- 文本文件统一使用 **UTF-8，无 BOM**。
- Shell 脚本使用 **Unix LF** 换行。
- 脚本注释、日志提示、README 使用简体中文。
- 命令、路径、参数、配置键保持 Linux 所需英文语法。
- SSH 客户端需使用 UTF-8，并选择具有简体中文字形的终端字体。

检查环境：

```bash
locale
locale -a
```

如果终端出现乱码，应检查本地 SSH 客户端字符编码、字体及服务器 locale。Bash 执行 UTF-8 注释通常不要求服务器安装中文字体；字体属于终端渲染设置，**不应打包到项目中**。

## 十六、安全原则与已知限制

1. **最小删除范围：** 无法证明可安全删除的包应保留，并写入日志。
2. **内核保护：** 不删除当前运行内核；对无法识别的云内核采取保守处理。
3. **明确授权：** 全面升级、旧包清理及自动重启遵循实际配置。
4. **APT 保护：** 常规/全面升级不应擅自删除现有软件包；第三方仓库来源需核实。
5. **业务健康：** 系统级检查不能证明业务完全正常，关键服务需独立健康检查。
6. **升级回滚边界：** 只能恢复工具层部署与部分配置状态，不能自动撤销 APT 更新。
7. **发行版兼容边界：** 六个目标版本是兼容范围，不是已完成真实 VPS 认证的声明。
8. **发布信任：** 在线更新需有可信签名和可验证的发布来源。
9. **生产部署：** 首次使用前创建快照并确保有云厂商救援入口。
10. **文档与代码一致性：** 本文档合并了两个版本的说明，涉及默认值、命令选项和自动行为时，最终以所安装版本的源码及测试结果为准。

## 十七、发布状态

**vps-maintenance 2.2.0 简体中文版本：代码实现与静态检查阶段，尚未完成六发行版生产级认证。**

可以用于源码审查、隔离环境测试和目标 VPS 的受控验证。正式用于长期无人值守的生产服务器之前，必须验证安全更新来源、旧内核清理、业务健康检查、重启恢复、旧版原地迁移及回滚行为。
"""
path=Path('/mnt/data/README.md')
pypandoc.convert_text(content,'md',format='md',outputfile=str(path),extra_args=['--standalone'])
print(path, path.stat().st_size, "bytes", len(path.read_text(encoding="utf-8").splitlines()), "lines")
