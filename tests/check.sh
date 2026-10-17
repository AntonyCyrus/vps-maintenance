#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
fail(){ echo "失败：$*" >&2; exit 1; }
for f in "$ROOT/install.sh" "$ROOT/upgrade.sh" "$ROOT/uninstall.sh" "$ROOT/bin/vps-maintenance" "$ROOT/lib/common.sh"; do
    bash -n "$f" || fail "Bash 语法检查失败：$f"
done
[[ "$(cat "$ROOT/VERSION")" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail 'VERSION 格式无效'
for f in "$ROOT"/systemd/*; do
    grep -q '^\[Unit\]' "$f" || fail "缺少 [Unit]：$f"
    grep -q '^\[Install\]' "$f" || [[ "$f" == *'.service' ]] || fail "定时器缺少 [Install]：$f"
done
# 静态回归：禁止出现已发现的危险模式。
! grep -q 'rm -rf "\$release"' "$ROOT/install.sh" || fail '安装器仍会删除现有 release'
! grep -q 'systemd-analyze verify.*|| :' "$ROOT/install.sh" || fail 'systemd 校验错误仍被忽略'
! grep -q 'source.*common.sh.*load_conf' "$ROOT/install.sh" || fail '疑似重复加载 common.sh'
# 用默认配置实际运行公共配置解析器，不触碰系统配置。
bash -c 'set -Eeuo pipefail; VM_CONF="$1"; . "$2/lib/common.sh"; vm_load_conf; [[ "$AUTO_SECURITY_UPDATE" == yes && "$AUTO_FULL_UPGRADE" == no && "$AUTO_AUTOREMOVE" == yes && "$KERNEL_KEEP_COUNT" == 3 ]]' _ "$ROOT/config/defaults.conf" "$ROOT" || fail '默认配置解析器测试失败'
echo '通过：Bash 语法、版本格式、默认配置解析、systemd 单元基本结构和关键回归静态检查。'
echo '注意：该脚本不是六个发行版的真实端到端测试。'
