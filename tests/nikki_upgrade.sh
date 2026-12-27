#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
BASE_PATH="$ROOT/wrt_core"
BUILD_DIR="$WORK/build"
source "$BASE_PATH/modules/lib/common.sh"
source "$BASE_PATH/modules/target_fixes.sh"
source "$BASE_PATH/modules/default_settings.sh"
source "$BASE_PATH/modules/source_sync.sh"

image="$BUILD_DIR/package/base-files/files"
mkdir -p "$image/etc"
touch "$image/etc/sysupgrade.conf"
fix_default_set
add_backup_info_to_sysupgrade
conf="$image/etc/sysupgrade.conf"
grep -Fxq '/etc/tailscale/' "$conf"
grep -Fxq '/root/' "$conf"
grep -Fxq '/etc/nikki/' "$conf"

# The same hook filters the preview and the archive before sysupgrade strips leading slashes.
(
    sysupgrade_init_conffiles=collect
    append() { [[ $1 == sysupgrade_init_conffiles ]]; sysupgrade_init_conffiles+=" $2"; }
    source "$image/lib/upgrade/nikki.sh"
    [[ $sysupgrade_init_conffiles == 'collect nikki_filter_backup' ]]
    printf '%s\n' /root/.profile /root/scripts/test.sh /etc/nikki/mixin.yaml \
        /etc/nikki/nftables/geoip_cn.nft /etc/nikki/profiles/scripts/custom.yaml \
        /etc/nikki/.custom/rules.txt /etc/nikki/ucode-local/test.uc /etc/nikki/scripts.bak >"$WORK/keep"
    cp "$WORK/keep" "$WORK/list"
    printf '%s\n' /etc/nikki/ucode/include.uc /etc/nikki/scripts/include.sh \
        /etc/nikki/scripts/sub/.local /etc/nikki/ucode /etc/nikki//scripts/old.sh >>"$WORK/list"
    nikki_filter_backup "$WORK/list"
    cmp "$WORK/keep" "$WORK/list"
)
echo 'PASS: only Nikki ucode/ and scripts/ are excluded from the upgrade backup'

# Redirect the installed first-boot script to a disposable router filesystem.
sed "s|^\([a-z_]*\)=/|\1=$image/|" "$image/etc/uci-defaults/98-nikki-upgrade" >"$WORK/migrate"
mkdir -p "$image"/{lib/upgrade/keep.d,etc/nikki/ucode,rom/etc/nikki/ucode,usr/share/rpcd/ucode}
lib="$image/etc/nikki/ucode/include.uc"
rom="$image/rom/etc/nikki/ucode/include.uc"
rpc="$image/usr/share/rpcd/ucode/luci.nikki"
printf '%s\n' '/etc/nikki/custom.yaml' >>"$conf"
cp "$conf" "$WORK/sysupgrade.conf"
printf '%s\n' 'user mixin' >"$image/etc/nikki/mixin.yaml"
printf '%s\n' 'export function get_users() {}' >"$lib"
printf '%s\n' "import { get_users, shellquote } from '/etc/nikki/ucode/include.uc';" >"$rpc"
printf '#!/bin/sh\nexit 0\n' >"$WORK/logger"
chmod +x "$WORK/logger"
export PATH="$WORK:$PATH"

sh "$WORK/migrate"
printf '%s\n' '/etc/nikki/profiles/' '/etc/nikki/subscriptions/' >"$image/lib/upgrade/keep.d/nikki"
cp "$lib" "$rom"
sh "$WORK/migrate"
cmp "$lib" "$rom"
if compgen -G "$lib.pre-upgrade.*" >/dev/null; then exit 1; fi

printf '%s\n' 'export function shellquote(s) {}' >>"$rom"
sh "$WORK/migrate"
cmp "$lib" "$rom"
cmp "$conf" "$WORK/sysupgrade.conf"
grep -Fxq 'user mixin' "$image/etc/nikki/mixin.yaml"
printf '%s\n' '// local customization' >>"$lib"
sh "$WORK/migrate"
grep -Fxq '// local customization' "$lib"
backups=("$lib".pre-upgrade.*)
[[ ${#backups[@]} == 1 ]]
grep -Fxq 'export function get_users() {}' "${backups[0]}"
echo 'PASS: Nikki upgrades preserve user data and repair only the mismatched RPC helper'

mkdir -p "$WORK/tailscale/files"
init="$WORK/tailscale/files/tailscale.init"
cat >"$init" <<'EOF'
start_service() {
    procd_set_param env TS_DEBUG_FIREWALL_MODE="$fw_mode"
    procd_append_param env TS_NO_LOGS_NO_SUPPORT=true
}
EOF
fix_tailscale_nikki_tproxy "$WORK/tailscale"
fix_tailscale_nikki_tproxy "$WORK/tailscale"
sh -n "$init"
[[ $(grep -Fc 'TS_DEBUG_DISABLE_SRC_VALID_MARK=true' "$init") == 1 ]]
sed "s|/etc/init.d/nikki|$WORK/nikki|" "$init" >"$WORK/run-init"
source "$WORK/run-init"
fw_mode=nftables
procd_set_param() { printf '%s\n' "$*"; }
procd_append_param() { printf '%s\n' "$*"; }
uci() {
    case "$3" in
        nikki.proxy.tcp_mode) echo "$tcp" ;;
        nikki.proxy.udp_mode) echo "$udp" ;;
        *) return 1 ;;
    esac
}
check_env() {
    local tcp=$1 udp=$2 expected=$3 env_lines
    env_lines=$(start_service)
    grep -Fxq 'env TS_DEBUG_FIREWALL_MODE=nftables' <<< "$env_lines"
    grep -Fxq 'env TS_NO_LOGS_NO_SUPPORT=true' <<< "$env_lines"
    [[ $(grep -Fxc 'env TS_DEBUG_DISABLE_SRC_VALID_MARK=true' <<< "$env_lines") == "$expected" ]]
}
check_env tproxy tproxy 0
printf '#!/bin/sh\n' >"$WORK/nikki"
chmod +x "$WORK/nikki"
check_env tproxy tproxy 1
check_env tproxy tun 1
check_env redirect tproxy 1
check_env redirect tun 0
echo 'PASS: Tailscale preserves src_valid_mark for Nikki TCP and UDP TProxy'
