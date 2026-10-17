# vps-maintenance 2.0.0 预览版（尚未通过生产环境验证）

> **重要提示：本项目当前为预览版本，不建议直接安装在承载重要业务的 VPS 上。** 尚未完成六种发行版的虚拟机测试、真实重启测试及旧版完整回滚验证。

## 一、项目简介

本工具面向使用 systemd 的 Debian / Ubuntu VPS，使用 APT、systemd 定时器和 flock 实现自动维护。源代码、注释、提示信息和本文档均采用 **UTF-8 编码的简体中文**；命令、路径、配置键和 systemd 指令保持原始英文语法，以确保 Linux 正常解析。

拟支持系统：Debian 11（Bullseye）、12（Bookworm）、13（Trixie）；Ubuntu 20.04（Focal）、22.04（Jammy）、24.04（Noble）。当前仅实现系统识别与基础维护逻辑，**并不代表已完成这些系统的兼容性认证**。旧版 Debian 和 Ubuntu 可能需要延长安全维护服务。

## 二、安装与旧版原地迁移

请先备份 VPS 或创建云平台快照，并确认能够通过云厂商控制台访问服务器。下载可信来源的发布压缩包并验证其真实性，解压后执行：

安装前需准备依赖：
```bash
sudo apt-get update
sudo apt-get install util-linux unattended-upgrades
```

首次安装
```bash
git clone https://github.com/AntonyCyrus/vps-maintenance.git vps-maintenance
cd vps-maintenance
sudo bash install.sh
```

覆盖更新
```bash
cd vps-maintenance
sudo bash install.sh --upgrade
sudo vps-maintenance doctor
sudo vps-maintenance status
```

安装器会保留已有 `/etc/vps-maintenance/config.conf`，复用原定时器名称，并备份部分旧配置到 `/var/backups/vps-maintenance/`。**目前迁移失败后的回滚不完整**：在覆盖 systemd 单元后失败，可能需要人工从备份恢复。因此不能宣称生产环境无损覆盖升级。

## 三、配置说明

使用 root 权限编辑 `/etc/vps-maintenance/config.conf`。该文件采用严格的 `KEY=value` 格式，不要添加引号、空格或 Bash 表达式。

| 配置项 | 默认值 | 作用 |
| --- | --- | --- |
| `AUTO_SECURITY_UPDATE` | `yes` | 每日执行安全更新 |
| `AUTO_PACKAGE_UPGRADE` | `yes` | 定期常规升级 |
| `AUTO_FULL_UPGRADE` | `no` | 是否允许定期执行禁止删除软件包的 `full-upgrade` |
| `AUTO_CLEANUP` | `yes` | 清理 APT 过期缓存和归档日志 |
| `AUTO_AUTOREMOVE` | `no` | 即使设为 `yes`，当前也**只模拟并报告**候选删除包 |
| `AUTO_REBOOT` | `no` | 是否允许在维护窗口内按需重启 |
| `ALLOW_THIRD_PARTY_UPGRADES` | `no` | 是否允许启用第三方源时执行常规/全面升级 |
| `REQUIRE_BOOT_VERIFICATION` | `yes` | 预留参数；目前尚未实现完整的启动后健康证明 |
| `TIMEZONE` | `Asia/Shanghai` | 重启窗口的时区 |
| `REBOOT_WINDOW` | `05:00-05:30` | 允许重启的时间窗口 |
| `JOURNAL_RETENTION_DAYS` | `30` | systemd 日志保留天数 |
| `KERNEL_KEEP_COUNT` | `3` | 预留参数；**尚未实现旧内核自动清理** |

注意：systemd 定时器使用宿主机的时区，而重启判断使用配置的时区。若希望按东八区执行全部定时任务，应单独配置系统时区，并通过 `systemctl list-timers` 核实实际触发时间。

## 四、管理命令

```bash
sudo vps-maintenance doctor          # 检查系统和 APT 状态
sudo vps-maintenance status          # 查看定时器
sudo vps-maintenance logs            # 查看维护日志
sudo vps-maintenance version         # 查看工具版本
sudo vps-maintenance run security    # 执行安全更新
sudo vps-maintenance run packages    # 执行常规升级
sudo vps-maintenance run full        # 执行全面升级（需要开启配置）
sudo vps-maintenance run cleanup     # 执行缓存和日志清理
sudo vps-maintenance run reboot      # 按需重启检查（需要开启配置）
```

**特别提醒：** 手动执行 `run security`、`run packages` 或 `run full` 会实际运行 APT 更新命令，不是模拟演练。

## 五、维护计划

| 任务 | 默认时间（宿主机时区） |
| --- | --- |
| 安全更新 | 每日 02:00 |
| 常规升级 | 每月 4、11、18、25 日 02:00 |
| 全面升级 | 每月 8、22 日 02:00，默认关闭 |
| 缓存和日志清理 | 每月 28 日 03:30 |
| 按需重启检查 | 每日 05:00，默认不重启 |

## 六、自动清理与内核保留的当前限制

本版本执行 `apt-get autoclean` 和 `journalctl --vacuum-time`。即使启用 `AUTO_AUTOREMOVE=yes`，也仅执行 `apt-get -s autoremove` 并输出候选列表，**不会自动删除旧软件包**。

旧内核清理、新版成功启动确认、业务健康检查、保留当前内核及两个回退内核等功能尚未实现。请勿将 `KERNEL_KEEP_COUNT=3` 理解为已经生效的内核保留规则。

## 七、安全更新来源与兼容性风险

安全更新任务使用 `unattended-upgrades` 和临时 APT 配置，但尚未针对所有目标发行版验证有效的仓库来源过滤。Ubuntu Pro/ESM 也尚未专门适配。生产环境部署前必须验证实际来源、APT pinning 和候选升级软件包。

不会自动进行 Debian/Ubuntu 跨发行版升级。常规及全面升级使用 `--no-remove`，避免升级事务自动移除软件包，但不保证服务零中断。

## 八、工具自身升级与卸载

```bash
sudo vps-maintenance update --check
sudo bash install.sh --upgrade
sudo bash uninstall.sh
```

当前 `update --check` 仅提示人工检查发布渠道；`update` 尚未实现可信远程下载。离线升级请使用经验证的正式版本包。卸载器会保留配置、历史版本、备份和日志；恢复旧版自定义配置仍可能需要人工处理。

## 九、中文与 SSH 终端编码

全部文本文件使用 UTF-8（不带 BOM），Shell 脚本保持 Unix LF 换行。推荐在 SSH 终端启用 UTF-8，并使用具有中文字形的字体，例如 Windows Terminal 中的微软雅黑或支持中文的等宽字体。字体属于终端显示设置，不需要也不应该打包到项目中。

如果 SSH 终端显示乱码，可检查：

```bash
locale
locale -a
```

终端应配置 UTF-8 字符编码；如果服务器未安装中文 locale，通常不影响 Bash 执行 UTF-8 注释，但可能影响部分命令的本地化输出。

## 十、发布状态

**预览版，不具备六发行版生产认证、完整迁移回滚、自动旧内核清理、自动旧包健康验证、可信远程更新能力。** 请先在隔离的测试 VPS 中验证后再考虑正式使用。
