# vps-maintenance 2.1.0（简体中文）

Debian / Ubuntu VPS 自动维护框架。提供每日安全更新、定期常规升级、可选全面升级、保守清理、按需重启、日志、健康检查、GitHub 仓库更新和旧版原地覆盖安装。

> **验证声明：** 本版本基于上传的 2.0.0 源码重建，并包含静态测试。当前环境未在六个目标发行版的真实 VPS 上执行端到端升级、重启和回滚测试；请先在可恢复的测试 VPS 上验收。不要把静态测试通过视为生产认证。

## 1. 支持范围

- Debian 11 Bullseye、Debian 12 Bookworm、Debian 13 Trixie
- Ubuntu 20.04 LTS Focal、Ubuntu 22.04 LTS Jammy、Ubuntu 24.04 LTS Noble
- 需要 systemd、APT、dpkg；拒绝容器环境。
- Debian 11 与 Ubuntu 20.04 的常规支持已结束，需自行确认是否具备有效的扩展安全维护来源。
- 不支持发行版跨版本升级；不支持 Debian testing 和 Ubuntu 非 LTS。

## 2. 目录结构

```text
vps-maintenance/
├── VERSION
├── install.sh
├── upgrade.sh
├── uninstall.sh
├── README.md
├── bin/vps-maintenance
├── lib/common.sh
├── config/defaults.conf
├── systemd/
└── tests/check.sh
```

## 3. 安装和覆盖升级

### 首次安装

```bash
apt update && apt install -y git
git clone https://github.com/AntonyCyrus/vps-maintenance.git
cd vps-maintenance
sudo bash install.sh
```

将 `OWNER` 替换为真实 GitHub 用户名或组织名。安装器会备份受管理入口、配置和定时器状态；使用独立版本目录，不删除已有 release；配置已存在时不覆盖；systemd 校验失败时中止并尝试回滚。

### 已安装旧版的 VPS

先备份重要数据及云平台快照，然后在旧仓库目录执行：

```bash
cd /root/vps-maintenance
git fetch origin
git pull --ff-only origin main
bash tests/check.sh
sudo bash install.sh --upgrade
```

`git pull` 只更新源码；只有新安装器确实具备迁移能力时，`install.sh --upgrade` 才会完成部署。升级失败时检查终端输出、`/var/backups/vps-maintenance/` 和原有定时器状态。**不要在生产机上连续重复执行失败的安装器。**

### 通过已安装工具拉取 GitHub

如果安装时的源码目录是 Git 仓库，安装器会在满足 HTTPS GitHub URL 校验时记录其 `origin`。也可以显式指定仓库：

```bash
sudo vps-maintenance update --check \
  --repo https://github.com/AntonyCyrus/vps-maintenance.git --branch main
sudo vps-maintenance update \
  --repo https://github.com/AntonyCyrus/vps-maintenance.git --branch main
```

更新程序会克隆指定仓库、检查文件结构和 Bash 语法，再调用仓库中的安装器。`--check` 只检查远端源码与版本号，不安装。HTTPS 传输不等于开发者签名验证；必须确认仓库所有者、分支和内容可信。不要执行来源不明的仓库。

## 4. 配置

配置路径：`/etc/vps-maintenance/config.conf`

```bash
sudo nano /etc/vps-maintenance/config.conf
```

默认配置：

| 项 | 默认值 | 说明 |
|---|---|---|
| `AUTO_SECURITY_UPDATE` | `yes` | 每日安全更新 |
| `AUTO_PACKAGE_UPGRADE` | `yes` | 常规升级 |
| `AUTO_FULL_UPGRADE` | `no` | 全面升级，默认关闭 |
| `AUTO_CLEANUP` | `yes` | 清理 APT 缓存和 journald 旧日志 |
| `AUTO_AUTOREMOVE` | `yes` | 在成功升级记录与健康检查通过后才清理；遇到内核或不确定删除计划时跳过 |
| `AUTO_REBOOT` | `no` | 自动重启，默认关闭 |
| `ALLOW_THIRD_PARTY_UPGRADES` | `no` | 未审核的第三方仓库会阻止常规/全面升级 |
| `REQUIRE_BOOT_VERIFICATION` | `yes` | 保留该策略开关；实际业务健康需额外检查 |
| `TIMEZONE` | `Asia/Shanghai` | 重启窗口时区 |
| `REBOOT_WINDOW` | `05:00-05:30` | 允许重启窗口 |
| `JOURNAL_RETENTION_DAYS` | `30` | journald 归档日志保留天数 |
| `KERNEL_KEEP_COUNT` | `3` | 内核保留策略目标；未知/第三方内核按保守策略不自动删除 |

不要随意将 `ALLOW_THIRD_PARTY_UPGRADES` 设为 `yes`。先检查 `/etc/apt/sources.list` 和 `/etc/apt/sources.list.d/` 的来源及签名。

## 5. 调度

| 时间（Asia/Shanghai） | 任务 |
|---|---|
| 每天 02:00 | 安全更新；每月常规/全面升级日跳过，避免同日重复升级 |
| 每月 4、11、18、25 日 02:00 | 常规升级 |
| 每月 8、22 日 02:00 | 全面升级；默认关闭 |
| 每月 28 日 03:30 | 清理 |
| 每天 05:00 | 检查是否需要重启；默认关闭自动重启 |
| 开机 3 分钟后及之后每天 | 执行系统级健康检查 |

定时器使用 `Persistent=false`，避免首次启用或升级后立即补跑错过的全面升级/清理任务。首次安装完成后请核对：

```bash
systemctl list-timers --all 'vps-*' --no-pager
```

## 6. 命令

```bash
sudo vps-maintenance version
sudo vps-maintenance status
sudo vps-maintenance doctor
sudo vps-maintenance logs
sudo vps-maintenance logs --files
sudo vps-maintenance dry-run

sudo vps-maintenance run security
sudo vps-maintenance run packages
sudo vps-maintenance run full
sudo vps-maintenance run cleanup
sudo vps-maintenance run reboot
sudo vps-maintenance run health
```

`run packages`、`run full` 和 `run cleanup` 可能实际更改系统。先运行 `dry-run` 并查看计划。全面升级只有配置为 `AUTO_FULL_UPGRADE=yes` 才会执行。

## 7. 更新和删除保护

- 安全更新调用 `unattended-upgrades`，使用按发行版生成的临时安全来源配置。
- 常规升级使用 `apt-get upgrade --with-new-pkgs --no-remove`。
- 全面升级使用 `apt-get full-upgrade --no-remove`。
- 清理只自动执行 `apt-get autoclean` 和 `journalctl --vacuum-time=...`。
- `AUTO_AUTOREMOVE=yes` 时，只有存在成功升级记录且系统健康检查通过才考虑清理；若模拟删除涉及未审核的内核/内核元包则跳过。执行前计划会写入日志目录。旧内核镜像清理会保留当前运行内核，并按 `KERNEL_KEEP_COUNT` 目标保留最近的已安装内核；若无法精确匹配当前内核包、模拟删除包含非目标包或包名不明确，则跳过并记录。
- 不使用 `autoremove --purge`。本版本不会无条件删除旧内核；内核包名、元包、云厂商内核和 HWE 处理存在差异，检测不确定时保留并要求人工审核。
- 系统健康检查不能证明业务服务正常。可在 `/etc/vps-maintenance/health.d/*.sh` 放置 root 拥有且不可被组/其他用户写入的自定义健康检查；脚本单次超时 90 秒。

## 8. 日志和备份

- 详细日志：`/var/lib/vps-maintenance/logs/`
- 执行历史：`/var/lib/vps-maintenance/history.tsv`
- 模拟计划：`/var/lib/vps-maintenance/plans/`
- 最近部署备份路径：`/var/lib/vps-maintenance/last-backup`
- 部署备份目录：`/var/backups/vps-maintenance/`
- systemd 日志：`journalctl -t vps-maintenance --no-pager`

常见排查：

```bash
sudo vps-maintenance doctor
sudo vps-maintenance status
systemctl --failed --no-pager
journalctl -t vps-maintenance -n 200 --no-pager
```

## 9. 原地升级和回滚边界

安装器把新版本部署到独立的带时间戳目录，再切换 `/opt/vps-maintenance/current`。不删除现有 release。升级前备份管理入口、配置和 systemd 单元；失败时尝试恢复这些文件及定时器原有 enabled/active 状态。

这是**部署层回滚**，不等于 APT 软件包回滚；已完成的系统软件升级无法由本工具自动撤销。安装器若遇到回滚失败，应从 `/var/backups/vps-maintenance/` 及云平台快照恢复。

## 10. 卸载

```bash
sudo bash uninstall.sh
```

卸载器会要求输入 `UNINSTALL` 确认，并移除本工具定时器和入口；配置、日志、备份、版本目录和旧版维护脚本会保留。是否恢复系统自带 APT 定时器需依据安装前状态人工确认。

## 11. 测试与验收

在源码根目录运行：

```bash
bash tests/check.sh
```

该测试检查 Bash 语法、版本格式、systemd 单元基本结构及关键危险模式。真实部署前还必须在可恢复测试 VPS 上验证：

1. 首次安装和旧版覆盖升级；
2. 现有配置保留与配置格式错误时拒绝升级；
3. systemd 校验失败时回滚；
4. 旧版定时器状态迁移；
5. 安全更新来源是否正确；
6. 第三方源检测；
7. `dry-run` 与清理候选计划；
8. 内核更新、启动验证及重启恢复；
9. Debian 11/12/13 与 Ubuntu 20.04/22.04/24.04 的分别测试。

## 12. 安全声明

本项目不会保证所有云厂商内核或所有业务应用都能自动健康验证。遇到不确定的软件源、内核包、依赖删除或系统状态时，优先跳过危险操作并记录原因。生产使用前务必保留云平台快照和独立救援入口。
