#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID == 0 ]] || exit 1
# 安全升级要求管理员提供已验证的发布压缩包；禁止直接拉取未经验证的 main 分支。
if [[ ${1:-} == --check ]]; then echo '请手动检查官方签名发布渠道；当前尚未配置远程更新源。'; exit 0; fi
echo '离线升级：下载并验证正式版本压缩包，解压后在目录内执行 sudo bash install.sh --upgrade。' >&2
exit 2
