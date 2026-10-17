#!/usr/bin/env bash
set -Eeuo pipefail
readonly BASE=/opt/vps-maintenance/current
readonly CONF=/etc/vps-maintenance/config.conf
log(){ printf '[vps-maintenance] %s %s\n' "$(date -Is)" "$*"; logger -t vps-maintenance -- "$*" 2>/dev/null || :; }
die(){ log "ERROR: $*" >&2; exit 1; }
require_root(){ (( EUID == 0 )) || die '需要 root 权限'; }
load_os(){
 [[ -r /etc/os-release ]] || die '缺少 /etc/os-release'
 . /etc/os-release
 OS_ID=${ID:-}; OS_VERSION=${VERSION_ID:-}; OS_CODE=${VERSION_CODENAME:-}
 case "$OS_ID:$OS_VERSION:$OS_CODE" in
 debian:11:bullseye|debian:12:bookworm|debian:13:trixie|ubuntu:20.04:focal|ubuntu:22.04:jammy|ubuntu:24.04:noble) :;;
 *) die "不支持的操作系统： $OS_ID $OS_VERSION $OS_CODE";; esac
 [[ -d /run/systemd/system ]] || die '需要 systemd'
 if systemd-detect-virt --quiet --container; then die '暂不支持容器环境'; fi
}
load_conf(){
 [[ -r "$CONF" ]] || die "缺少配置文件 $CONF"
 local line key val
 while IFS= read -r line || [[ -n "$line" ]]; do
  [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
  [[ "$line" =~ ^([A-Z_]+)=([a-zA-Z0-9_:./-]+)$ ]] || die "无效的配置行： $line"
  key=${BASH_REMATCH[1]}; val=${BASH_REMATCH[2]}
  case "$key" in
  AUTO_SECURITY_UPDATE|AUTO_PACKAGE_UPGRADE|AUTO_FULL_UPGRADE|AUTO_CLEANUP|AUTO_AUTOREMOVE|AUTO_REBOOT|ALLOW_THIRD_PARTY_UPGRADES|REQUIRE_BOOT_VERIFICATION)
   [[ "$val" == yes || "$val" == no ]] || die "配置值无效：$key";;
  TIMEZONE) [[ -f "/usr/share/zoneinfo/$val" ]] || die '无效的时区';;
  REBOOT_WINDOW) [[ "$val" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]-([01][0-9]|2[0-3]):[0-5][0-9]$ ]] || die '无效的重启窗口';;
  JOURNAL_RETENTION_DAYS|KERNEL_KEEP_COUNT) [[ "$val" =~ ^[0-9]+$ ]] || die "配置值无效：$key";;
  *) die "未知配置项 $key";; esac
  printf -v "$key" '%s' "$val"
 done < "$CONF"
 : "${AUTO_SECURITY_UPDATE:?}" "${AUTO_PACKAGE_UPGRADE:?}" "${AUTO_FULL_UPGRADE:?}" "${AUTO_CLEANUP:?}" "${AUTO_AUTOREMOVE:?}" "${AUTO_REBOOT:?}" "${TIMEZONE:?}" "${REBOOT_WINDOW:?}" "${JOURNAL_RETENTION_DAYS:?}" "${KERNEL_KEEP_COUNT:?}" "${ALLOW_THIRD_PARTY_UPGRADES:?}" "${REQUIRE_BOOT_VERIFICATION:?}"
 (( JOURNAL_RETENTION_DAYS >= 1 && JOURNAL_RETENTION_DAYS <= 3650 )) || die '日志保留天数超出范围'
 (( KERNEL_KEEP_COUNT >= 2 && KERNEL_KEEP_COUNT <= 10 )) || die '内核保留数量超出范围'
}
lock(){ mkdir -p /run/lock; exec 9>/run/lock/vps-maintenance.lock; flock -w 1800 9 || die '等待维护锁超时'; }
apt_check(){ dpkg --audit | grep -q . && die 'dpkg 存在未完成的操作'; apt-get check || die 'APT 依赖关系异常'; }
check_sources(){
 if [[ "$ALLOW_THIRD_PARTY_UPGRADES" == no ]]; then
  # 保守策略：检测到外部软件源时，不允许无人值守的常规或全面升级。
  local src
  src=$(grep -hE '^[[:space:]]*deb[[:space:]\[]|^[[:space:]]*URIs:' /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources 2>/dev/null || :)
  if printf '%s\n' "$src" | grep -Eiv '^[[:space:]]*(#|$)|deb.debian.org|security.debian.org|archive.ubuntu.com|security.ubuntu.com|[a-z0-9.-]+.archive.ubuntu.com|esm.ubuntu.com' | grep -q .; then
   die '检测到未识别的软件源；审核前禁止常规及全面升级'
  fi
 fi
}
