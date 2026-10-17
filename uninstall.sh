#!/usr/bin/env bash
set -Eeuo pipefail
[[ ${EUID:-$(id -u)} -eq 0 ]] || { echo '请使用 sudo bash uninstall.sh。' >&2; exit 1; }
echo '本卸载程序仅停用本工具定时器并移除本工具安装的 systemd 单元。'
echo '配置、日志、备份、版本目录及旧版脚本会保留。'
read -r -p '输入 UNINSTALL 确认：' answer
[[ "$answer" == UNINSTALL ]] || { echo '已取消。'; exit 0; }
timers=(vps-daily-security vps-weekly-packages vps-fortnightly-full-upgrade vps-monthly-cleanup vps-reboot-if-needed vps-boot-health)
for t in "${timers[@]}"; do systemctl disable --now "$t.timer" 2>/dev/null || :; rm -f "/etc/systemd/system/$t.timer"; done
rm -f /etc/systemd/system/vps-maintenance@.service /etc/systemd/system/vps-reboot-if-needed.service /etc/systemd/system/vps-boot-health.service /usr/local/sbin/vps-maintenance
systemctl disable vps-boot-health.service 2>/dev/null || :
systemctl daemon-reload
echo '已移除本工具的入口及 systemd 单元；配置、版本、备份、日志和旧版维护脚本均予保留。'
echo '请根据安装前状态自行决定是否恢复 apt-daily.timer 和 apt-daily-upgrade.timer。'
