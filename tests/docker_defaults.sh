#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
source "$ROOT/wrt_core/modules/docker.sh"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
pkg="$WORK/feeds/packages/utils/dockerd"
config="$pkg/files/etc/config/dockerd"
mkdir -p "$pkg/files/etc/"{config,sysctl.d}
touch "$pkg/Makefile" "$pkg/files/dockerd.init" "$pkg/files/etc/sysctl.d/sysctl-br-netfilter-ip.conf"

# 仅测试软件包的默认 UCI 配置。
_docker_stack_update_dockerd_depends_block() { :; }
_docker_stack_fix_dockerd_vendored_checks() { :; }
_docker_stack_ensure_nftables_init_support() { :; }

cat >"$config" <<'EOF'
config globals 'globals'
	option data_root '/opt/docker/'
#	list registry_mirrors 'https://example.invalid/'
	list registry_mirrors 'https://old.invalid/'
	list registry_mirrors 'https://another.invalid/'
config firewall 'firewall'
	list blocked_interfaces 'wan'
EOF

cp "$config" "$WORK/original"
docker_stack_sync_nftables_compat "$WORK" 1 >"$WORK/preview"
cmp "$config" "$WORK/original"
grep -Fq 'https://docker.1ms.run/' "$WORK/preview"
docker_stack_sync_nftables_compat "$WORK" 0 ""
grep -Fxq "	list registry_mirrors 'https://docker.1ms.run/'" "$config"
[[ $(grep -Ec '^[[:space:]]*(list|option) registry_mirrors ' "$config") == 1 ]]
grep -Fxq "	option firewall_backend 'nftables'" "$config"
grep -Fxq "#	list registry_mirrors 'https://example.invalid/'" "$config"
grep -Fxq "	list blocked_interfaces 'wan'" "$config"
cp "$config" "$WORK/first"
docker_stack_sync_nftables_compat "$WORK" 0 ""
cmp "$config" "$WORK/first"
echo "PASS: Docker mirror is set once, dry-run and repeated builds preserve defaults"
