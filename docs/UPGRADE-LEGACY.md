# 旧版原地迁移说明

## 迁移前

1. 创建云平台快照，确认可以通过云控制台或救援模式访问 VPS。
2. 备份业务数据、SSH 配置、网络配置、证书和应用配置。
3. 保留 `/root/vps-maintenance` 的源码、现有 `/usr/local/sbin/maintenance-*` 脚本和 systemd 单元。
4. 先在测试 VPS 验证，不要连续重试失败的安装器。

## 覆盖升级

在新的完整源码目录中运行：

```bash
sudo bash install.sh --upgrade
```

安装器会保存它管理的现有入口、配置、旧版脚本、systemd 单元及定时器状态；新版本写入独立 release 目录。旧版脚本不会被主动删除。新定时器使用新的任务标识，并设置 `Persistent=false`，避免部署时自动补跑错过的全面升级和清理。

## 失败时

安装器会尝试恢复入口、配置、systemd 文件以及定时器此前的 enabled/active 状态。该恢复是尽力而为，不等于事务级系统快照。如果终端提示回滚失败：

1. 不要再次执行安装器。
2. 检查 `/var/backups/vps-maintenance/` 中最新备份。
3. 查看 `systemctl list-timers --all 'vps-*'` 和 `systemctl --failed`。
4. 必要时通过云平台快照恢复。

## 回滚边界

工具层回滚不能撤销已经由 APT 完成的软件包升级，也不能保证自动恢复所有业务数据或第三方配置。对无法识别的旧配置，优先保留并要求人工审核。
