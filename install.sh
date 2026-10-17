#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID == 0 ]] || { echo '请使用 root 权限运行' >&2; exit 1; }
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
[[ -f "$ROOT/VERSION" && -f "$ROOT/bin/vps-maintenance" ]] || exit 1
. "$ROOT/lib/common.sh"
load_os
for f in "$ROOT"/*.sh "$ROOT"/bin/* "$ROOT"/lib/*.sh; do bash -n "$f"; done
command -v flock >/dev/null || { echo '缺少 util-linux/flock，请先安装' >&2; exit 1; }
exec 9>/run/lock/vps-maintenance.lock
flock -w 1800 9 || exit 1
version=$(cat "$ROOT/VERSION")
release="/opt/vps-maintenance/releases/$version"
backup="/var/backups/vps-maintenance/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$backup" /opt/vps-maintenance/releases /etc/vps-maintenance /var/lib/vps-maintenance
# 备份受管理文件及原有定时器状态，包括旧版安装。
for name in vps-daily-security vps-weekly-packages vps-fortnightly-full-upgrade vps-monthly-cleanup vps-reboot-if-needed; do
 systemctl is-enabled "$name.timer" 2>/dev/null > "$backup/$name.enabled" || :
done
for path in /etc/vps-maintenance/config.conf /etc/apt/apt.conf.d/52vps-maintenance-periodic /etc/apt/apt.conf.d/52vps-maintenance-unattended-upgrades /etc/apt/apt.conf.d/52vps-maintenance-kernels /etc/needrestart/conf.d/52vps-maintenance.conf /etc/systemd/journald.conf.d/99-vps-maintenance.conf; do
 if [[ -f "$path" ]]; then mkdir -p "$backup$(dirname "$path")"; cp -a "$path" "$backup$path"; fi
done
oldlink=$(readlink /opt/vps-maintenance/current || :)
rollback(){
 echo '安装失败：正在尝试恢复原程序入口及定时器配置' >&2
 if [[ -n "$oldlink" ]]; then ln -sfn "$oldlink" /opt/vps-maintenance/current.tmp; mv -Tf /opt/vps-maintenance/current.tmp /opt/vps-maintenance/current; else rm -f /opt/vps-maintenance/current; fi
 for t in vps-daily-security vps-weekly-packages vps-fortnightly-full-upgrade vps-monthly-cleanup vps-reboot-if-needed; do
  if [[ -f "$backup/$t.enabled" && $(cat "$backup/$t.enabled") == enabled ]]; then systemctl enable "$t.timer" 2>/dev/null || :; fi
 done
 systemctl daemon-reload || :
}
trap rollback ERR
for t in vps-daily-security vps-weekly-packages vps-fortnightly-full-upgrade vps-monthly-cleanup vps-reboot-if-needed; do systemctl stop "$t.timer" 2>/dev/null || :; done
[[ ! -e "$release" ]] || { echo "版本 $version 已存在，将重新部署"; }
stage=$(mktemp -d /opt/vps-maintenance/releases/.stage.XXXXXX)
cp -a "$ROOT"/{VERSION,lib,bin,config,systemd,README.md,install.sh,upgrade.sh,uninstall.sh} "$stage/"
chmod 755 "$stage/bin/vps-maintenance" "$stage"/*.sh
rm -rf "$release"; mv "$stage" "$release"
[[ -f /etc/vps-maintenance/config.conf ]] || install -m 0644 "$ROOT/config/defaults.conf" /etc/vps-maintenance/config.conf
# 激活新版前验证配置文件。
( . "$ROOT/lib/common.sh"; load_conf )
for f in "$ROOT"/systemd/*; do systemd-analyze verify "$f" 2>/dev/null || :; done
ln -sfn "releases/$version" /opt/vps-maintenance/current.tmp
mv -Tf /opt/vps-maintenance/current.tmp /opt/vps-maintenance/current
ln -sfn /opt/vps-maintenance/current/bin/vps-maintenance /usr/local/sbin/vps-maintenance
for f in "$ROOT"/systemd/*; do install -m 0644 "$f" "/etc/systemd/system/$(basename "$f")"; done
# 移走旧版自定义 APT 配置，改由维护任务独立控制更新策略。
for f in /etc/apt/apt.conf.d/52vps-maintenance-periodic /etc/apt/apt.conf.d/52vps-maintenance-unattended-upgrades /etc/apt/apt.conf.d/52vps-maintenance-kernels /etc/needrestart/conf.d/52vps-maintenance.conf /etc/systemd/journald.conf.d/99-vps-maintenance.conf; do
 [[ -f "$f" ]] && mv "$f" "$backup$(echo "$f" | tr / _)" || :
done
systemctl daemon-reload
for t in vps-daily-security vps-weekly-packages vps-fortnightly-full-upgrade vps-monthly-cleanup vps-reboot-if-needed; do systemctl enable --now "$t.timer"; done
printf '%s\n' "$version" > /var/lib/vps-maintenance/version
printf '%s\n' "$backup" > /var/lib/vps-maintenance/last-backup
trap - ERR
echo "已安装 $version；备份目录：$backup"
echo '开启全面升级或自动重启前，请检查 /etc/vps-maintenance/config.conf。'
