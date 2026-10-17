#!/usr/bin/env bash
set -Eeuo pipefail
[[ ${EUID:-$(id -u)} -eq 0 ]] || { echo '请使用 sudo bash install.sh [--upgrade]。' >&2; exit 1; }
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
[[ -f "$ROOT/VERSION" && -f "$ROOT/bin/vps-maintenance" && -f "$ROOT/lib/common.sh" ]] || { echo '源码目录不完整。' >&2; exit 1; }
# shellcheck disable=SC1091
. "$ROOT/lib/common.sh"
vm_load_os
[[ "${1:-}" == "" || "${1:-}" == "--upgrade" ]] || { echo '用法：sudo bash install.sh [--upgrade]' >&2; exit 2; }
for f in "$ROOT/install.sh" "$ROOT/upgrade.sh" "$ROOT/uninstall.sh" "$ROOT/bin/vps-maintenance" "$ROOT/lib/common.sh"; do bash -n "$f"; done
command -v flock >/dev/null 2>&1 || { echo '缺少 flock，请安装 util-linux。' >&2; exit 1; }
exec 9>/run/lock/vps-maintenance.lock
flock --wait 1800 9 || { echo '等待维护锁超时。' >&2; exit 1; }

version="$(tr -d '\r\n' < "$ROOT/VERSION")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "版本号格式错误：$version" >&2; exit 1; }
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
backup="/var/backups/vps-maintenance/${stamp}-$$"
release="/opt/vps-maintenance/releases/${version}-${stamp}"
stage="/opt/vps-maintenance/releases/.stage-${stamp}-$$"
managed=(
  /opt/vps-maintenance/current
  /usr/local/sbin/vps-maintenance
  /etc/vps-maintenance/config.conf
  /etc/vps-maintenance/repository-url
  /etc/vps-maintenance/repository-branch
  /var/lib/vps-maintenance/version
  /var/lib/vps-maintenance/last-backup
  /var/lib/vps-maintenance/active-release
  /etc/systemd/system/vps-maintenance@.service
  /etc/systemd/system/vps-reboot-if-needed.service
  /etc/systemd/system/vps-daily-security.timer
  /etc/systemd/system/vps-weekly-packages.timer
  /etc/systemd/system/vps-fortnightly-full-upgrade.timer
  /etc/systemd/system/vps-monthly-cleanup.timer
  /etc/systemd/system/vps-reboot-if-needed.timer
  /etc/systemd/system/vps-boot-health.service
  /etc/systemd/system/vps-boot-health.timer
  /usr/local/sbin/maintenance-daily-security
  /usr/local/sbin/maintenance-weekly-packages
  /usr/local/sbin/maintenance-fortnightly-full-upgrade
  /usr/local/sbin/maintenance-monthly-cleanup
  /usr/local/sbin/maintenance-reboot-if-needed
)
timers=(vps-daily-security vps-weekly-packages vps-fortnightly-full-upgrade vps-monthly-cleanup vps-reboot-if-needed vps-boot-health)
install -d -o root -g root -m 0700 "$backup/files" "$backup/state"
for p in "${managed[@]}"; do
    dst="$backup/files/${p#/}"
    if [[ -e "$p" || -L "$p" ]]; then
        install -d -m 0700 "$(dirname "$dst")"
        cp -a -- "$p" "$dst"
    else
        marker="$backup/state/${p#/}"
        install -d -m 0700 "$(dirname "$marker")"
        printf '%s\n' absent > "$marker"
    fi
done
for t in "${timers[@]}"; do
    enabled_state="$(systemctl is-enabled "$t.timer" 2>/dev/null || :)"
    active_state="$(systemctl is-active "$t.timer" 2>/dev/null || :)"
    printf '%s\n' "${enabled_state:-disabled}" > "$backup/state/$t.enabled"
    printf '%s\n' "${active_state:-inactive}" > "$backup/state/$t.active"
done
old_target="$(readlink /opt/vps-maintenance/current 2>/dev/null || :)"
committed=0
rollback() {
    rc=$?
    trap - ERR
    echo "安装失败（退出码 $rc），正在恢复旧版入口、配置及定时器状态。" >&2
    for t in "${timers[@]}"; do systemctl stop "$t.timer" 2>/dev/null || :; done
    for p in "${managed[@]}"; do
        dst="$backup/files/${p#/}"
        if [[ -e "$dst" || -L "$dst" ]]; then
            rm -rf -- "$p"
            install -d -m 0755 "$(dirname "$p")"
            cp -a -- "$dst" "$p"
        elif [[ -f "$backup/state/${p#/}" ]]; then
            rm -rf -- "$p"
        fi
    done
    systemctl daemon-reload 2>/dev/null || :
    for t in "${timers[@]}"; do
        enabled_state="$(cat "$backup/state/$t.enabled")"
        case "$enabled_state" in
            enabled|enabled-runtime|linked|linked-runtime) systemctl enable "$t.timer" >/dev/null 2>&1 || :;;
            masked|masked-runtime) systemctl mask "$t.timer" >/dev/null 2>&1 || :;;
            *) systemctl disable "$t.timer" >/dev/null 2>&1 || :;;
        esac
        if [[ "$(cat "$backup/state/$t.active")" == active ]]; then
            systemctl start "$t.timer" >/dev/null 2>&1 || :
        else
            systemctl stop "$t.timer" >/dev/null 2>&1 || :
        fi
    done
    exit "$rc"
}
trap rollback ERR

# 先完成暂存，不覆盖或删除任何现有 release。
install -d -o root -g root -m 0755 /opt/vps-maintenance/releases /etc/vps-maintenance /var/lib/vps-maintenance
install -d -o root -g root -m 0750 /var/backups/vps-maintenance
install -d -o root -g root -m 0755 "$stage"
cp -a "$ROOT/VERSION" "$ROOT/README.md" "$ROOT/install.sh" "$ROOT/upgrade.sh" "$ROOT/uninstall.sh" "$stage/"
cp -a "$ROOT/bin" "$ROOT/lib" "$ROOT/config" "$ROOT/systemd" "$stage/"
chmod 0755 "$stage/install.sh" "$stage/upgrade.sh" "$stage/uninstall.sh" "$stage/bin/vps-maintenance"
for f in "$stage/install.sh" "$stage/upgrade.sh" "$stage/uninstall.sh" "$stage/bin/vps-maintenance" "$stage/lib/"*.sh; do bash -n "$f"; done

# 先建立或保留配置；绝不覆盖现有配置。对现有配置严格验证。
if [[ ! -e /etc/vps-maintenance/config.conf ]]; then
    install -o root -g root -m 0640 "$ROOT/config/defaults.conf" /etc/vps-maintenance/config.conf
fi
vm_load_conf /etc/vps-maintenance/config.conf

# 对同一 VERSION 也使用唯一 release 目录，避免 rm -rf 删除正在运行的版本。
mv -- "$stage" "$release"
# 切换前停止调度器，避免部署过程中触发任务。
for t in "${timers[@]}"; do systemctl stop "$t.timer" 2>/dev/null || :; done

ln -sfn "releases/$(basename "$release")" /opt/vps-maintenance/current.new
mv -Tf /opt/vps-maintenance/current.new /opt/vps-maintenance/current
ln -sfn /opt/vps-maintenance/current/bin/vps-maintenance /usr/local/sbin/vps-maintenance.new
mv -Tf /usr/local/sbin/vps-maintenance.new /usr/local/sbin/vps-maintenance
for f in "$release"/systemd/*; do install -o root -g root -m 0644 "$f" "/etc/systemd/system/$(basename "$f")"; done

# 校验必须成功；不能用 || : 吞掉错误。
systemd-analyze verify \
  /etc/systemd/system/vps-maintenance@.service \
  /etc/systemd/system/vps-reboot-if-needed.service \
  /etc/systemd/system/vps-boot-health.service \
  /etc/systemd/system/vps-boot-health.timer \
  /etc/systemd/system/vps-daily-security.timer \
  /etc/systemd/system/vps-weekly-packages.timer \
  /etc/systemd/system/vps-fortnightly-full-upgrade.timer \
  /etc/systemd/system/vps-monthly-cleanup.timer \
  /etc/systemd/system/vps-reboot-if-needed.timer
systemctl daemon-reload

# 定时器采用 Persistent=false，避免安装/迁移时补跑错过的全面升级或清理任务。
for t in "${timers[@]}"; do systemctl enable --now "$t.timer"; done
systemctl enable --now vps-boot-health.timer >/dev/null
printf '%s\n' "$version" > /var/lib/vps-maintenance/version
printf '%s\n' "$backup" > /var/lib/vps-maintenance/last-backup
printf '%s\n' "$release" > /var/lib/vps-maintenance/active-release
# 如果源目录是可信 GitHub HTTPS 仓库，则记录仓库地址，供后续 update 命令使用。
if command -v git >/dev/null 2>&1 && [[ -d "$ROOT/.git" ]]; then
    remote="$(git -C "$ROOT" remote get-url origin 2>/dev/null || :)"
    if [[ "$remote" =~ ^https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(\.git)?$ ]] && [[ "$remote" != *用户名* ]]; then
        printf '%s\n' "$remote" > /etc/vps-maintenance/repository-url
        printf 'main\n' > /etc/vps-maintenance/repository-branch
        chmod 0600 /etc/vps-maintenance/repository-url /etc/vps-maintenance/repository-branch
    fi
fi
trap - ERR
echo "已安装 vps-maintenance $version。"
echo "部署备份：$backup"
echo "当前版本目录：$release"
echo '下一步请运行：sudo vps-maintenance doctor && sudo vps-maintenance status'
echo '全面升级、自动依赖清理和自动重启默认按配置关闭/保守处理。'
