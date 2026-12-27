#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
PROJECT="$WORK/project"
mkdir -p "$PROJECT/wrt_core" "$WORK/bin"
cp "$ROOT/build.sh" "$PROJECT/"
cp -a "$ROOT/wrt_core/compilecfg" "$ROOT/wrt_core/deconfig" "$ROOT/wrt_core/modules" "$PROJECT/wrt_core/"
export RECORD="$WORK/update-argument" MAKE_RECORD="$WORK/make-record"
export PATH="$WORK/bin:$PATH"
export GITHUB_ENV="$WORK/actions-env"

cat >"$PROJECT/wrt_core/update.sh" <<'EOF'
#!/usr/bin/env bash
set -e
printf '%s\n' "$3" >"$RECORD"
printf '%s\n' "${5:-}" >"$RECORD.device"
printf '%s\n' "$1" "$2" >"$RECORD.source"
build_dir=$3
[[ $build_dir == /* ]] || build_dir="$PWD/$build_dir"
mkdir -p "$build_dir/feeds/luci/collections/luci"
mkdir -p "$build_dir/package/emortal/default-settings/files"
printf 'LUCI_DEPENDS:=+luci-light\n' >"$build_dir/feeds/luci/collections/luci/Makefile"
settings="$build_dir/package/emortal/default-settings"
printf 'aarch64_cortex-a53\n' >"$settings/files/99-distfeeds.conf"
printf 'define Package/default-settings/install\nendef\n' >"$settings/Makefile"
printf '#!/bin/sh\nexit 0\n' >"$settings/files/99-default-settings"
EOF
chmod +x "$PROJECT/wrt_core/update.sh"
cat >"$WORK/bin/make" <<'EOF'
#!/usr/bin/env bash
set -e
[[ $1 == defconfig ]]
cp .config "$MAKE_RECORD.config"
cp feeds/luci/collections/luci/Makefile "$MAKE_RECORD.luci"
cp package/emortal/default-settings/files/99-distfeeds.conf "$MAKE_RECORD.distfeeds"
EOF
chmod +x "$WORK/bin/make"
cat >"$WORK/bin/curl" <<'EOF'
#!/usr/bin/env bash
set -eu
[[ ${!#} == https://fantastic-packages.github.io/releases/25.12/20241123170031.pub ]]
while [[ $1 != -o ]]; do shift; done
printf 'fixture key\n' >"$2"
EOF
chmod +x "$WORK/bin/curl"

run_debug() {
    (cd "$PROJECT" && bash ./build.sh "$1" debug) >"$WORK/build.log" 2>&1
}

count=0
for ini in "$PROJECT"/wrt_core/compilecfg/*.ini; do
    device=$(basename "$ini" .ini)
    [[ -f "$PROJECT/wrt_core/deconfig/$device.config" ]] || continue
    run_debug "$device"
    [[ $(<"$RECORD.device") == "$device" ]]
    settings="$(<"$RECORD")/package/emortal/default-settings"
    case "$device" in
        cudy_tr3000_immwrt|supergateway_s20m_immwrt)
            [[ $(tail -n 1 "$GITHUB_ENV") == PACKAGE_FORMAT=ipk ]]
            [[ ! -f "$settings/files/fantastic-packages.pem" ]]
            [[ ! -e "$settings/files/99-customfeeds.list" ]]
            ;;
        *)
            [[ $(tail -n 1 "$GITHUB_ENV") == PACKAGE_FORMAT=apk ]]
            for feed in base luci packages routing telephony; do
                grep -Fxq "https://mirrors.vsean.net/openwrt/snapshots/packages/aarch64_cortex-a53/$feed/packages.adb" "$settings/files/99-distfeeds.list"
            done
            grep -Fxq 'https://fantastic-packages.github.io/releases/25.12/packages/aarch64_cortex-a53/packages/packages.adb' "$settings/files/99-customfeeds.list"
            grep -Fq '$(1)/etc/apk/keys/fantastic-packages.pem' "$settings/Makefile"
            grep -Fq '/etc/apk/repositories.d/distfeeds.list' "$settings/files/99-default-settings"
            grep -Fq '/etc/apk/repositories.d/customfeeds.list' "$settings/files/99-default-settings"
            ;;
    esac
    if grep -E '^CONFIG_PACKAGE_[^=]*(quickfile|netwiz)[^=]*=[ym]$' "$MAKE_RECORD.config"; then
        echo "FAIL: $device selects a disabled package" >&2
        exit 1
    fi
    grep -Fxq 'CONFIG_PACKAGE_luci-app-passwall_INCLUDE_SmartDNS=n' "$MAKE_RECORD.config"
    if grep -Eq '^CONFIG_PACKAGE_(luci-app-)?(easytier|qbittorrent(-static)?)=[ym]$' "$MAKE_RECORD.config"; then
        grep -Fxq 'CONFIG_PACKAGE_luci-app-upnp=y' "$MAKE_RECORD.config"
        grep -Fxq 'CONFIG_PACKAGE_luci-i18n-upnp-zh-cn=y' "$MAKE_RECORD.config"
    fi
    # Compose must match both the build selection and the images that install Dockerman.
    diff -u <(sed -n 's/^CONFIG_PACKAGE_luci-app-dockerman=\([ym]\)$/\1/p' "$MAKE_RECORD.config") \
        <(sed -n 's/^CONFIG_PACKAGE_docker-compose=\([ym]\)$/\1/p' "$MAKE_RECORD.config")
    diff -u <(grep -E '^CONFIG_TARGET_DEVICE_PACKAGES_.*[ "]luci-app-dockerman[ "]' "$MAKE_RECORD.config" | cut -d= -f1) \
        <(grep -E '^CONFIG_TARGET_DEVICE_PACKAGES_.*[ "]docker-compose[ "]' "$MAKE_RECORD.config" | cut -d= -f1)
    case "$device" in
        cudy_tr3000_immwrt|linksys_mx4x00_immwrt|philips_ly1800_libwrt|zte_zx27913x_zwrt)
            grep -Fxq 'CONFIG_PACKAGE_luci-app-smartdns=y' "$MAKE_RECORD.config"
            ;;
        supergateway_s20_immwrt|jdcloud_ipq60xx_immwrt_nowifi|x64_immwrt)
            if grep -Eq '^CONFIG_PACKAGE_(luci-app-)?smartdns(-ui)?=[ym]$' "$MAKE_RECORD.config"; then
                echo "FAIL: $device unexpectedly selects SmartDNS" >&2
                exit 1
            fi
            ;;
    esac
    case "$device" in
        x64_immwrt)
            grep -Fxq 'CONFIG_PACKAGE_luci-app-transmission=y' "$MAKE_RECORD.config"
            grep -Fxq 'CONFIG_PACKAGE_luci-i18n-transmission-zh-cn=y' "$MAKE_RECORD.config"
            ;;
        jdcloud_ipq60xx_immwrt|jdcloud_ipq60xx_immwrt_nowifi|jdcloud_ipq60xx_libwrt)
            grep -Fxq 'CONFIG_PACKAGE_luci-app-transmission=m' "$MAKE_RECORD.config"
            grep -Fxq 'CONFIG_PACKAGE_luci-i18n-transmission-zh-cn=m' "$MAKE_RECORD.config"
            grep -Eq '^CONFIG_TARGET_DEVICE_PACKAGES_qualcommax_ipq60xx_DEVICE_jdcloud_re-cs-07=".*luci-app-transmission luci-i18n-transmission-zh-cn[ "]' "$MAKE_RECORD.config"
            [[ $(grep -c '^CONFIG_TARGET_DEVICE_PACKAGES_.*transmission' "$MAKE_RECORD.config") == 1 ]]
            ;;
    esac
    grep -Fxq 'LUCI_DEPENDS:=+luci-light' "$MAKE_RECORD.luci"
    if grep -Eq '^CONFIG_[A-Za-z0-9_-]+=[ymn]#' "$MAKE_RECORD.config"; then
        echo "FAIL: $device contains concatenated configuration lines" >&2
        grep -nE '^CONFIG_[A-Za-z0-9_-]+=[ymn]#' "$MAKE_RECORD.config" >&2
        exit 1
    fi
    count=$((count + 1))
done
echo "PASS: $count device configurations have valid append boundaries"
echo "PASS: PassWall leaves SmartDNS selection to the device configurations"
echo "PASS: Compose follows Dockerman per image, and EasyTier or qBittorrent builds include UPnP"
echo "PASS: Transmission and its translation are selected for x64 and RE-CS-07 in all three JDCloud builds"

check_config() {
    local key=$1 expected=$2 actual
    actual=$(sed -n "s/^${key}=//p" "$MAKE_RECORD.config" | tail -n 1)
    [[ "$actual" == "$expected" ]] || { echo "FAIL: $key expected '$expected', found '$actual'" >&2; return 1; }
}

run_debug jdcloud_ipq60xx_immwrt
check_config CONFIG_PACKAGE_qca-ppe-qos y
check_config CONFIG_PACKAGE_kmod-ath11k-pci m
check_config CONFIG_PACKAGE_luci-app-samba4 m
grep -E '^CONFIG_TARGET_DEVICE_PACKAGES_.*jdcloud_re-cs-07=.*luci-app-samba4' "$MAKE_RECORD.config" >/dev/null

run_debug jdcloud_ipq60xx_immwrt_nowifi
diff -u <(printf '%s\n' https://github.com/VIKINGYFY/immortalwrt.git owrt) "$RECORD.source"
check_config CONFIG_PACKAGE_qca-ppe-qos y
check_config CONFIG_PACKAGE_luci-app-qca-ppe-qos y
check_config CONFIG_ATH11K_NSS_WIFI n
for package in kmod-nss-wifi-drv kmod-mac80211 kmod-ath11k kmod-ath11k-ahb kmod-ath11k-pci \
    ath11k-firmware-ipq6018-ddwrt ath11k-firmware-qcn9074-ddwrt wpad-mesh-openssl; do
    check_config "CONFIG_PACKAGE_$package" n
done
device_packages=CONFIG_TARGET_DEVICE_PACKAGES_qualcommax_ipq60xx_DEVICE
check_config "${device_packages}_jdcloud_re-ss-01" '"-ipq-wifi-jdcloud_re-ss-01 zram-swap"'
check_config "${device_packages}_jdcloud_re-cs-02" '"-ipq-wifi-jdcloud_re-cs-02 -ath11k-firmware-qcn9074-ddwrt luci-app-athena-led luci-i18n-athena-led-zh-cn"'
check_config "${device_packages}_redmi_ax5-jdcloud" '"-ipq-wifi-redmi_ax5-jdcloud -kmod-ath11k-pci zram-swap"'
grep -Eq "^${device_packages}_jdcloud_re-cs-07=.*luci-app-samba4" "$MAKE_RECORD.config"

run_debug n1_immwrt
check_config CONFIG_TARGET_ROOTFS_PARTSIZE 1024
check_config CONFIG_PACKAGE_mii-tool y
check_config CONFIG_PACKAGE_luci-app-samba4 ""

run_debug link_nn6000v2_immwrt
check_config CONFIG_PACKAGE_luci-app-adguardhome y
for app in homebox hd-idle gowebdav qbittorrent-static; do
    check_config "CONFIG_PACKAGE_luci-app-$app" ""
done

run_debug x64_immwrt
diff -u <(printf '%s\n' https://github.com/immortalwrt/immortalwrt.git master) "$RECORD.source"
check_config CONFIG_TARGET_ROOTFS_PARTSIZE 2048
for app in homebox hd-idle gowebdav qbittorrent-static; do
    check_config "CONFIG_PACKAGE_luci-app-$app" y
done
echo "PASS: x64 uses ImmortalWrt master and selects HomeBox, HD-Idle, GoWebDAV and qBittorrent Static"

run_debug cmcc_rax3000m_immwrt
check_config CONFIG_PACKAGE_kmod-usb-storage y
(cd "$PROJECT" && REMOVE_CONFIG_FRAGMENTS=usb bash ./build.sh cmcc_rax3000m_immwrt debug) >"$WORK/rm-usb.log" 2>&1
check_config CONFIG_PACKAGE_kmod-usb-storage ""
check_config CONFIG_PACKAGE_sgdisk y
check_config CONFIG_PACKAGE_luci-app-samba4 y
echo "PASS: per-device packages, PPE, nowifi and shared storage fragment selection"

cat >"$PROJECT/wrt_core/compilecfg/fixture.ini" <<'EOF'
REPO_URL=https://example.invalid/source.git
REPO_BRANCH=main
BUILD_DIR=fixture-build
CONFIG_FRAGMENTS=fixture
EOF
printf 'CONFIG_TARGET_x86_64=y\nCONFIG_FIXTURE_OVERRIDE=n' >"$PROJECT/wrt_core/deconfig/fixture.config"
BASE="$PROJECT/wrt_core/deconfig/common/compile_base.config"
printf 'CONFIG_FIXTURE_BASE=y\nCONFIG_FIXTURE_OVERRIDE=y' >"$BASE"
printf 'CONFIG_FIXTURE_FRAGMENT=y' >"$PROJECT/wrt_core/deconfig/common/fixture.config"
run_debug fixture
grep -qx 'CONFIG_FIXTURE_BASE=y' "$MAKE_RECORD.config"
grep -qx 'CONFIG_FIXTURE_FRAGMENT=y' "$MAKE_RECORD.config"
base_override_line=$(grep -nx 'CONFIG_FIXTURE_OVERRIDE=y' "$MAKE_RECORD.config" | cut -d: -f1)
dev_override_line=$(grep -nx 'CONFIG_FIXTURE_OVERRIDE=n' "$MAKE_RECORD.config" | cut -d: -f1)
[[ -n $base_override_line && -n $dev_override_line && $base_override_line -lt $dev_override_line ]]
grep -qx 'aarch64_cortex-a53' "$MAKE_RECORD.distfeeds"
grep -qx 'x86_64' "$PROJECT/fixture-build/package/emortal/default-settings/files/99-distfeeds.conf"
echo "PASS: base-before-device override order, fragments without trailing newlines, and x86 distfeeds"

mkdir "$PROJECT/action_build"
(cd "$PROJECT/wrt_core" && bash ../build.sh fixture debug) >"$WORK/nested.log" 2>&1
[[ $(<"$RECORD") == "$PROJECT/action_build" ]]
[[ -f "$PROJECT/action_build/.config" ]]
echo "PASS: nested invocation resolves the root action_build directory"

ADD_CONFIG_FRAGMENTS=proxy REMOVE_CONFIG_FRAGMENTS=fixture \
    bash "$PROJECT/build.sh" fixture config_preview >"$WORK/preview.log"
grep -q 'Effective fragments: proxy' "$WORK/preview.log"
if (cd "$PROJECT" && ADD_CONFIG_FRAGMENTS=../invalid bash ./build.sh fixture config_preview) >"$WORK/invalid.log" 2>&1; then
    echo "FAIL: invalid fragment name accepted" >&2
    exit 1
fi
grep -q 'invalid config fragment name' "$WORK/invalid.log"
for mode_env in "ADD_CONFIG_FRAGMENTS=compile_base" "REMOVE_CONFIG_FRAGMENTS=compile_base"; do
    if (cd "$PROJECT" && env "$mode_env" bash ./build.sh fixture config_preview) >"$WORK/reserved.log" 2>&1; then
        echo "FAIL: reserved fragment compile_base accepted via $mode_env" >&2
        exit 1
    fi
    grep -q "'compile_base' is always applied and cannot be used as a config fragment" "$WORK/reserved.log"
done
echo "PASS: fragment override, reserved-name, and invalid-name boundaries"

rm -f "$RECORD"
mv "$BASE" "$BASE.saved"
for mode in config_preview container; do
    if (cd "$PROJECT" && bash ./build.sh fixture "$mode") >"$WORK/missing-$mode.log" 2>&1; then
        echo "FAIL: missing base configuration accepted in $mode mode" >&2
        exit 1
    fi
    grep -q 'Base config not found:' "$WORK/missing-$mode.log"
    [[ ! -e "$RECORD" ]]
done
echo "PASS: missing base configuration fails before preview or container work"
