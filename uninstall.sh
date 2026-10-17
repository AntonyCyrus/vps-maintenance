#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID == 0 ]] || exit 1
for t in vps-daily-security vps-weekly-packages vps-fortnightly-full-upgrade vps-monthly-cleanup vps-reboot-if-needed; do systemctl disable --now "$t.timer" 2>/dev/null || :; rm -f "/etc/systemd/system/$t.timer"; done
rm -f /etc/systemd/system/vps-maintenance@.service /etc/systemd/system/vps-reboot-if-needed.service /usr/local/sbin/vps-maintenance
systemctl daemon-reload
systemctl enable --now apt-daily.timer apt-daily-upgrade.timer 2>/dev/null || :
echo '已移除本工具的 systemd 单元；配置、版本、备份和日志仍予保留。'
