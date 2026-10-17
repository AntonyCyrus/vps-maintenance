#!/usr/bin/env bash
# vps-maintenance 公共函数。不得在安装器中重复 source 本文件。
set -Eeuo pipefail

VM_ROOT="${VM_ROOT:-/opt/vps-maintenance/current}"
VM_CONF="${VM_CONF:-/etc/vps-maintenance/config.conf}"
VM_STATE="${VM_STATE:-/var/lib/vps-maintenance}"
VM_LOG_DIR="${VM_LOG_DIR:-/var/lib/vps-maintenance/logs}"
VM_PLAN_DIR="${VM_PLAN_DIR:-/var/lib/vps-maintenance/plans}"
VM_LOCK="${VM_LOCK:-/run/lock/vps-maintenance.lock}"

vm_log() {
    local msg="$*"
    printf '[vps-maintenance] %s %s\n' "$(date -Is)" "$msg"
    if command -v logger >/dev/null 2>&1; then logger -t vps-maintenance -- "$msg" 2>/dev/null || :; fi
}
vm_die() { vm_log "错误：$*"; exit 1; }
vm_require_root() { [[ ${EUID:-$(id -u)} -eq 0 ]] || vm_die '请使用 root 权限运行。'; }

vm_load_os() {
    [[ -r /etc/os-release ]] || vm_die '无法读取 /etc/os-release。'
    # shellcheck disable=SC1091
    . /etc/os-release
    VM_OS_ID="${ID:-}"
    VM_OS_VERSION="${VERSION_ID:-}"
    VM_OS_CODE="${VERSION_CODENAME:-}"
    case "${VM_OS_ID}:${VM_OS_VERSION}:${VM_OS_CODE}" in
        debian:11:bullseye|debian:12:bookworm|debian:13:trixie|ubuntu:20.04:focal|ubuntu:22.04:jammy|ubuntu:24.04:noble) ;;
        *) vm_die "不支持的系统：${PRETTY_NAME:-${VM_OS_ID} ${VM_OS_VERSION}}。";;
    esac
    [[ -d /run/systemd/system ]] || vm_die '系统未运行 systemd。'
    if systemd-detect-virt --quiet --container 2>/dev/null; then
        vm_die '检测到容器环境；自动重启和内核管理不适用于共享宿主机内核的容器。'
    fi
}

vm_load_conf() {
    local file="${1:-$VM_CONF}" line key val
    [[ -r "$file" ]] || vm_die "无法读取配置文件：$file"
    # 先重置所有已知配置，避免同一 shell 重复解析时沿用旧值。
    AUTO_SECURITY_UPDATE= AUTO_PACKAGE_UPGRADE= AUTO_FULL_UPGRADE=
    AUTO_CLEANUP= AUTO_AUTOREMOVE= AUTO_REBOOT= ALLOW_THIRD_PARTY_UPGRADES=
    REQUIRE_BOOT_VERIFICATION= TIMEZONE= REBOOT_WINDOW=
    JOURNAL_RETENTION_DAYS= KERNEL_KEEP_COUNT=
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
        [[ "$line" =~ ^([A-Z_]+)=([a-zA-Z0-9_:./-]+)$ ]] || vm_die "配置格式无效：$file 中的行：$line"
        key="${BASH_REMATCH[1]}"; val="${BASH_REMATCH[2]}"
        case "$key" in
            AUTO_SECURITY_UPDATE|AUTO_PACKAGE_UPGRADE|AUTO_FULL_UPGRADE|AUTO_CLEANUP|AUTO_AUTOREMOVE|AUTO_REBOOT|ALLOW_THIRD_PARTY_UPGRADES|REQUIRE_BOOT_VERIFICATION)
                [[ "$val" == yes || "$val" == no ]] || vm_die "配置项 $key 只能是 yes 或 no。";;
            TIMEZONE)
                [[ -f "/usr/share/zoneinfo/$val" ]] || vm_die "无效时区：$val";;
            REBOOT_WINDOW)
                [[ "$val" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]-([01][0-9]|2[0-3]):[0-5][0-9]$ ]] || vm_die 'REBOOT_WINDOW 格式应为 HH:MM-HH:MM。';;
            JOURNAL_RETENTION_DAYS|KERNEL_KEEP_COUNT)
                [[ "$val" =~ ^[0-9]+$ ]] || vm_die "配置项 $key 必须为整数。";;
            *) vm_die "未知配置项：$key";;
        esac
        printf -v "$key" '%s' "$val"
    done < "$file"
    : "${AUTO_SECURITY_UPDATE:?缺少 AUTO_SECURITY_UPDATE}" "${AUTO_PACKAGE_UPGRADE:?缺少 AUTO_PACKAGE_UPGRADE}" \
      "${AUTO_FULL_UPGRADE:?缺少 AUTO_FULL_UPGRADE}" "${AUTO_CLEANUP:?缺少 AUTO_CLEANUP}" \
      "${AUTO_AUTOREMOVE:?缺少 AUTO_AUTOREMOVE}" "${AUTO_REBOOT:?缺少 AUTO_REBOOT}" \
      "${ALLOW_THIRD_PARTY_UPGRADES:?缺少 ALLOW_THIRD_PARTY_UPGRADES}" \
      "${REQUIRE_BOOT_VERIFICATION:?缺少 REQUIRE_BOOT_VERIFICATION}" "${TIMEZONE:?缺少 TIMEZONE}" \
      "${REBOOT_WINDOW:?缺少 REBOOT_WINDOW}" "${JOURNAL_RETENTION_DAYS:?缺少 JOURNAL_RETENTION_DAYS}" \
      "${KERNEL_KEEP_COUNT:?缺少 KERNEL_KEEP_COUNT}"
    (( JOURNAL_RETENTION_DAYS >= 1 && JOURNAL_RETENTION_DAYS <= 3650 )) || vm_die 'JOURNAL_RETENTION_DAYS 范围为 1–3650。'
    (( KERNEL_KEEP_COUNT >= 2 && KERNEL_KEEP_COUNT <= 10 )) || vm_die 'KERNEL_KEEP_COUNT 范围为 2–10。'
}

vm_lock() {
    install -d -m 0755 /run/lock
    exec 9>"$VM_LOCK"
    flock --wait 21600 9 || vm_die '等待维护锁超时。'
}
vm_apt_check() {
    if dpkg --audit | grep -q .; then vm_die 'dpkg 存在未完成的配置操作；请先人工修复。'; fi
    apt-get check || vm_die 'APT 依赖检查失败。'
}
vm_check_sources() {
    [[ "$ALLOW_THIRD_PARTY_UPGRADES" == yes ]] && return 0
    local src
    src="$(grep -hE '^[[:space:]]*deb[[:space:]\[]|^[[:space:]]*URIs:' \
      /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources 2>/dev/null || :)"
    if printf '%s\n' "$src" | grep -Eiv '^[[:space:]]*(#|$)|deb.debian.org|security.debian.org|archive.ubuntu.com|security.ubuntu.com|[a-z0-9.-]+\.archive\.ubuntu\.com|esm.ubuntu.com|ports.ubuntu.com' | grep -q .; then
        vm_die '检测到未列入白名单的软件源。由于 ALLOW_THIRD_PARTY_UPGRADES=no，已拒绝常规/全面升级；请审核软件源后再决定是否调整配置。'
    fi
}
vm_begin_log() {
    install -d -o root -g root -m 0750 "$VM_LOG_DIR" "$VM_PLAN_DIR" "$VM_STATE"
    local task="${1:-manual}" stamp logfile
    stamp="$(date -u +%Y%m%dT%H%M%SZ)"
    logfile="$VM_LOG_DIR/${stamp}-${task}.log"
    printf '%s\t%s\tSTART\n' "$(date -Is)" "$task" >> "$VM_STATE/history.tsv"
    exec > >(tee -a "$logfile") 2>&1
    vm_log "任务开始：$task；日志：$logfile"
}
vm_finish_log() {
    local task="${1:-manual}" status="${2:-0}"
    printf '%s\t%s\t%s\n' "$(date -Is)" "$task" "$status" >> "$VM_STATE/history.tsv"
    vm_log "任务结束：$task；退出状态：$status"
}

vm_cleanup_old_kernels() {
    [[ "$REQUIRE_BOOT_VERIFICATION" == yes ]] || { vm_log 'REQUIRE_BOOT_VERIFICATION=no；跳过旧内核清理。'; return 0; }
    [[ -s "$VM_STATE/last-upgrade-success" ]] || { vm_log '没有成功升级记录；跳过旧内核清理。'; return 0; }
    local running current_found pkg status base rel line sim package_rel allowed
    running="$(uname -r)"
    local -a image_packages=() releases=() keep=() candidates=() candidate_releases=()
    while IFS=$'\t' read -r pkg status; do
        [[ "$status" == ii* ]] || continue
        base="${pkg%%:*}"
        if [[ "$base" =~ ^linux-image(-unsigned)?-([0-9].*)$ ]]; then
            rel="${BASH_REMATCH[2]}"
            image_packages+=("$base")
            releases+=("$rel")
        fi
    done < <(dpkg-query -W -f='${binary:Package}\t${db:Status-Abbrev}\n' 'linux-image-*' 'linux-image-unsigned-*' 2>/dev/null | sort -u || :)
    # 去重并按版本排序；只处理能明确映射到 uname -r 的版本化镜像包。
    mapfile -t releases < <(printf '%s\n' "${releases[@]}" | sed '/^$/d' | sort -Vu)
    (( ${#releases[@]} > KERNEL_KEEP_COUNT )) || { vm_log "已安装的版本化内核数量不超过保留目标 $KERNEL_KEEP_COUNT；跳过清理。"; return 0; }
    current_found=0
    for rel in "${releases[@]}"; do [[ "$rel" == "$running" ]] && current_found=1; done
    (( current_found == 1 )) || { vm_log "未找到与当前运行内核 $running 精确匹配的 APT 内核包；为安全起见跳过旧内核清理。"; return 0; }
    keep=("$running")
    while IFS= read -r rel; do
        [[ -n "$rel" ]] || continue
        local seen=0 k
        for k in "${keep[@]}"; do [[ "$k" == "$rel" ]] && seen=1; done
        if (( seen == 0 && ${#keep[@]} < KERNEL_KEEP_COUNT )); then keep+=("$rel"); fi
    done < <(printf '%s\n' "${releases[@]}" | sort -Vr)
    for rel in "${releases[@]}"; do
        local protected=0 k
        for k in "${keep[@]}"; do [[ "$k" == "$rel" ]] && protected=1; done
        (( protected == 1 )) || candidate_releases+=("$rel")
    done
    (( ${#candidate_releases[@]} > 0 )) || { vm_log '没有超出保留数量的旧内核。'; return 0; }
    for pkg in "${image_packages[@]}"; do
        base="${pkg#linux-image-}"
        [[ "$pkg" == linux-image-unsigned-* ]] && base="${pkg#linux-image-unsigned-}"
        for rel in "${candidate_releases[@]}"; do
            [[ "$base" == "$rel" ]] && candidates+=("$pkg")
        done
    done
    (( ${#candidates[@]} > 0 )) || { vm_log '无法安全映射旧内核包名，跳过清理。'; return 0; }
    sim="$(mktemp)"
    if ! apt-get -s purge "${candidates[@]}" > "$sim" 2>&1; then
        cat "$sim"; rm -f "$sim"; vm_log '旧内核清理模拟失败，跳过。'; return 0
    fi
    # 模拟计划只能删除明确属于待淘汰内核版本的内核包；出现其他包时整批跳过。
    while IFS= read -r line; do
        [[ "$line" == Remv\ * ]] || continue
        package_rel="${line#Remv }"; package_rel="${package_rel%% *}"; package_rel="${package_rel%%:*}"
        [[ "$package_rel" =~ ^linux-(image(-unsigned)?|modules(-extra)?|headers)- ]] || {
            rm -f "$sim"; vm_log "旧内核模拟计划涉及非内核包 $package_rel，跳过删除。"; return 0;
        }
        allowed=0
        for rel in "${candidate_releases[@]}"; do [[ "$package_rel" == *"$rel"* ]] && allowed=1; done
        if (( allowed == 0 )); then
            rm -f "$sim"; vm_log "旧内核模拟计划涉及未列入淘汰名单的包 $package_rel，跳过删除。"; return 0
        fi
    done < "$sim"
    cp "$sim" "$VM_PLAN_DIR/$(date -u +%Y%m%dT%H%M%SZ)-kernel-cleanup.txt"
    cat "$sim"
    rm -f "$sim"
    vm_log "新内核/当前内核验证通过；准备清理超出保留数量的旧内核镜像：${candidates[*]}"
    DEBIAN_FRONTEND=noninteractive apt-get -y purge "${candidates[@]}"
    vm_log "旧内核镜像清理完成。"
}

vm_health_check() {
    local result=0 f
    vm_load_os
    vm_apt_check || result=1
    if command -v systemctl >/dev/null 2>&1; then
        local state
        state="$(systemctl is-system-running 2>/dev/null || :)"
        if [[ "$state" != running ]]; then vm_log "系统状态不是 running（当前：${state:-unknown}）；健康检查不通过。"; result=1; fi
    fi
    if [[ -d /etc/vps-maintenance/health.d ]]; then
        while IFS= read -r -d '' f; do
            mode="$(stat -c %a "$f")"
            if [[ "$(stat -c %u "$f")" != 0 ]] || (( (8#$mode & 0022) != 0 )); then
                vm_log "跳过权限不安全的健康检查脚本：$f"; result=1; continue
            fi
            if ! timeout 90 "$f"; then vm_log "业务健康检查失败：$f"; result=1; fi
        done < <(find /etc/vps-maintenance/health.d -maxdepth 1 -type f -name '*.sh' -print0 | sort -z)
    fi
    if (( result == 0 )); then
        uname -r > "$VM_STATE/last-verified-kernel"
        date +%s > "$VM_STATE/last-health-ok"
        vm_log "系统健康检查通过；运行内核：$(uname -r)"
    fi
    return "$result"
}
