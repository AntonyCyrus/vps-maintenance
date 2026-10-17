#!/usr/bin/env bash
set -Eeuo pipefail
[[ ${EUID:-$(id -u)} -eq 0 ]] || { echo '请使用 sudo vps-maintenance update。' >&2; exit 1; }
repo=''; branch=''; check=0
while (($#)); do
    case "$1" in
        --repo) (($# >= 2)) || { echo '--repo 需要 URL。' >&2; exit 2; }; repo="$2"; shift 2;;
        --branch) (($# >= 2)) || { echo '--branch 需要名称。' >&2; exit 2; }; branch="$2"; shift 2;;
        --check) check=1; shift;;
        -h|--help) echo '用法：vps-maintenance update [--check] [--repo https://github.com/OWNER/REPO.git] [--branch main]'; exit 0;;
        *) echo "未知参数：$1" >&2; exit 2;;
    esac
done
if [[ -z "$repo" && -r /etc/vps-maintenance/repository-url ]]; then repo="$(tr -d '\r\n' < /etc/vps-maintenance/repository-url)"; fi
if [[ -z "$branch" && -r /etc/vps-maintenance/repository-branch ]]; then branch="$(tr -d '\r\n' < /etc/vps-maintenance/repository-branch)"; fi
branch="${branch:-main}"
[[ "$repo" =~ ^https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(\.git)?$ ]] || {
    echo '未配置有效的 GitHub HTTPS 仓库。请执行：sudo vps-maintenance update --repo https://github.com/OWNER/REPO.git --branch main' >&2
    exit 2
}
[[ "$branch" =~ ^[A-Za-z0-9._/-]+$ && "$branch" != *..* ]] || { echo '分支名称格式无效。' >&2; exit 2; }
command -v git >/dev/null 2>&1 || { echo '缺少 git；请先安装 git。' >&2; exit 1; }
tmp="$(mktemp -d /var/tmp/vps-maintenance-update.XXXXXX)"
cleanup(){ rm -rf -- "$tmp"; }
trap cleanup EXIT
echo "正在获取仓库：$repo（分支：$branch）"
git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$branch" "$repo" "$tmp/repo"
[[ -f "$tmp/repo/VERSION" && -f "$tmp/repo/install.sh" && -f "$tmp/repo/lib/common.sh" ]] || { echo '远程仓库结构不完整，拒绝升级。' >&2; exit 1; }
version="$(tr -d '\r\n' < "$tmp/repo/VERSION")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "远程版本号无效：$version" >&2; exit 1; }
for f in "$tmp/repo/install.sh" "$tmp/repo/upgrade.sh" "$tmp/repo/uninstall.sh" "$tmp/repo/bin/vps-maintenance" "$tmp/repo/lib/common.sh"; do bash -n "$f"; done
current_version=''
if [[ -r /opt/vps-maintenance/current/VERSION ]]; then
    current_version="$(tr -d '\\r\\n' < /opt/vps-maintenance/current/VERSION)"
fi
if [[ -n "$current_version" ]] && dpkg --compare-versions "$version" lt "$current_version"; then
    echo "拒绝降级：远程版本 $version 低于当前版本 $current_version。" >&2
    exit 1
fi
if (( check )); then
    echo "当前版本：${current_version:-未安装}"
    echo "远程版本：$version"
    echo "提交：$(git -C "$tmp/repo" rev-parse HEAD)"
    echo "检查模式：没有安装或修改系统。"
    exit 0
fi
echo "将部署版本 $version。GitHub HTTPS 可验证传输，但这不等于发布者签名验证；请确认仓库所有者及分支可信。"
bash "$tmp/repo/install.sh" --upgrade
