#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
echo "Runtime fixture: $WORK"
BASE_PATH="$ROOT/wrt_core"
BUILD_DIR="$WORK/build"
REPO_URL=https://example.invalid/source.git
REPO_BRANCH=main
THEME_SET=argon
source "${COMMON_MODULE_PATH:-$BASE_PATH/modules/lib/common.sh}"
source "$BASE_PATH/modules/default_settings.sh"
source "$BASE_PATH/modules/target_fixes.sh"
source "${SERVICE_FIXES_MODULE:-$BASE_PATH/modules/service_fixes.sh}"
validate_runtime_files

check_install() {
    cmp "$BASE_PATH/files/$1" "$BUILD_DIR/$2"
    [[ $(stat -c %a "$BUILD_DIR/$2") == "$3" ]]
}

mkdir -p "$BUILD_DIR/target/linux/qualcommax" "$BUILD_DIR/target/linux/mediatek"
mkdir -p "$BUILD_DIR/package/kernel/mac80211/files"
mkdir -p "$BUILD_DIR/package/feeds/packages/pbr"
mkdir -p "$BUILD_DIR/package/emortal/autocore/files"
touch "$BUILD_DIR/package/kernel/mac80211/files/nss_diag.sh"
touch "$BUILD_DIR/package/emortal/autocore/files/tempinfo"
chmod 600 "$BUILD_DIR/package/emortal/autocore/files/tempinfo"
fix_default_set
change_cpuusage
update_nss_diag
install_pbr_cmcc
check_install uci-defaults/991_custom_settings package/base-files/files/etc/uci-defaults/991_custom_settings 544
check_install uci-defaults/98-nikki-upgrade package/base-files/files/etc/uci-defaults/98-nikki-upgrade 544
check_install uci-defaults/98-ios-loopback package/base-files/files/etc/uci-defaults/98-ios-loopback 544
check_install nftables.d/ios-loopback.rules package/base-files/files/etc/nftables.d/ios-loopback.rules 644
[[ ! -e "$BUILD_DIR/package/base-files/files/etc/uci-defaults/992_set-wifi-uci.sh" ]]
[[ ! -e "$BUILD_DIR/target/linux/qualcommax/base-files/sbin/cpuusage" ]]
[[ ! -e "$BUILD_DIR/target/linux/mediatek/filogic/base-files/sbin/cpuusage" ]]
check_install sbin/nss_diag.sh package/kernel/mac80211/files/nss_diag.sh 755
check_install pbr/pbr.user.cmcc package/feeds/packages/pbr/files/usr/share/pbr/pbr.user.cmcc 644
check_install pbr/pbr.user.cmcc6 package/feeds/packages/pbr/files/usr/share/pbr/pbr.user.cmcc6 644
cmp "$BASE_PATH/patches/pbr.user.fwmark" "$BUILD_DIR/package/feeds/packages/pbr/files/usr/share/pbr/pbr.user.fwmark"
check_install misc/tempinfo package/emortal/autocore/files/tempinfo 600
echo "PASS: system defaults, NSS diagnostics and PBR files are installed"

(
    image="$BUILD_DIR/package/base-files/files"
    defaults="$image/etc/uci-defaults/98-ios-loopback"
    bash "$ROOT/tests/fixtures/uci_stub.sh" "$WORK/uci"
    export PATH="$WORK:$PATH" FAKE_UCI_STATE="$WORK/firewall.json" FAKE_UCI_LOG="$WORK/uci.log"
    sh "$defaults"
    [[ $(uci get firewall.ios_loopback) == include ]]
    [[ $(uci get firewall.ios_loopback.type) == nftables ]]
    [[ $(uci get firewall.ios_loopback.position) == table-prepend ]]
    [[ $(uci get firewall.ios_loopback.enabled) == 0 ]]
    rules=$(uci get firewall.ios_loopback.path)
    [[ -s "$image$rules" && "$rules" != *.nft ]]
    uci set firewall.ios_loopback.enabled=1
    uci commit firewall
    sh "$defaults"
    [[ $(uci get firewall.ios_loopback.enabled) == 1 ]]
    [[ $(grep -cx 'commit:firewall' "$WORK/uci.log") == 2 ]]
)
echo "PASS: iOS loopback is opt-in and preserves its setting across upgrades"

PBR124_DIR="$WORK/build-pbr-124"
mkdir -p "$PBR124_DIR/package/feeds/packages/pbr/files/etc/config"
cp "$ROOT/tests/fixtures/pbr-1.2.4.Makefile" "$PBR124_DIR/package/feeds/packages/pbr/Makefile"
cp "$ROOT/tests/fixtures/pbr-1.2.4.config" "$PBR124_DIR/package/feeds/packages/pbr/files/etc/config/pbr"
(
    BUILD_DIR="$PBR124_DIR"
    install_pbr_cmcc
    install_pbr_cmcc
)
[[ $(grep -Fc "pbr.user.cmcc " "$PBR124_DIR/package/feeds/packages/pbr/Makefile") == 1 ]]
[[ $(grep -Fc "pbr.user.cmcc6 " "$PBR124_DIR/package/feeds/packages/pbr/Makefile") == 1 ]]
[[ $(grep -Fc "option path '/usr/share/pbr/pbr.user.cmcc'" "$PBR124_DIR/package/feeds/packages/pbr/files/etc/config/pbr") == 1 ]]
[[ $(grep -Fc "option path '/usr/share/pbr/pbr.user.cmcc6'" "$PBR124_DIR/package/feeds/packages/pbr/files/etc/config/pbr") == 1 ]]
[[ $(grep -Fc "pbr.user.fwmark " "$PBR124_DIR/package/feeds/packages/pbr/Makefile") == 1 ]]
[[ $(grep -Fc "option path '/usr/share/pbr/pbr.user.fwmark'" "$PBR124_DIR/package/feeds/packages/pbr/files/etc/config/pbr") == 1 ]]
echo "PASS: install_pbr_cmcc injects idempotently into real pbr 1.2.4-2 Makefile and .uc config"

PBR122_DIR="$WORK/build-pbr-122"
mkdir -p "$PBR122_DIR/package/feeds/packages/pbr/files/etc/config"
sed 's/pbr\.user\.netflix\.uc/pbr.user.netflix/g' "$ROOT/tests/fixtures/pbr-1.2.4.config" \
    >"$PBR122_DIR/package/feeds/packages/pbr/files/etc/config/pbr"
(
    BUILD_DIR="$PBR122_DIR"
    install_pbr_cmcc
)
[[ $(grep -Fc "option path '/usr/share/pbr/pbr.user.cmcc'" "$PBR122_DIR/package/feeds/packages/pbr/files/etc/config/pbr") == 1 ]]
echo "PASS: install_pbr_cmcc preserves legacy non-.uc netflix config anchor compatibility"

PBR_DRIFT_DIR="$WORK/build-pbr-drift"
mkdir -p "$PBR_DRIFT_DIR/package/feeds/packages/pbr/files/etc/config"
grep -v "pbr.user.netflix" "$ROOT/tests/fixtures/pbr-1.2.4.config" \
    >"$PBR_DRIFT_DIR/package/feeds/packages/pbr/files/etc/config/pbr"
if (BUILD_DIR="$PBR_DRIFT_DIR" install_pbr_cmcc) >"$WORK/pbr-drift.log" 2>&1; then
    echo "FAIL: missing netflix config anchor was accepted silently" >&2
    exit 1
fi
grep -q '未能在 PBR 默认配置中定位' "$WORK/pbr-drift.log"
echo "PASS: install_pbr_cmcc fails fast when config anchor is missing"

REPO_URL=https://github.com/VIKINGYFY/immortalwrt.git
REPO_BRANCH=owrt
HOTPLUG="$BUILD_DIR/package/network/config/wifi-scripts/files/etc/hotplug.d/ieee80211/10-wifi-detect"
MAC80211_UC="$BUILD_DIR/package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc"
mkdir -p "$(dirname "$HOTPLUG")" "$(dirname "$MAC80211_UC")"
cp "$ROOT/tests/fixtures/vikingyfy-owrt-10-wifi-detect" "$HOTPLUG"
cp "$ROOT/tests/fixtures/vikingyfy-owrt-mac80211.uc" "$MAC80211_UC"
BUILD_DEVICE=jdcloud_ipq60xx_immwrt fix_default_set
cmp "$ROOT/tests/fixtures/vikingyfy-owrt-10-wifi-detect" "$HOTPLUG"
cmp "$ROOT/tests/fixtures/vikingyfy-owrt-mac80211.uc" "$MAC80211_UC"
[[ ! -e "$BUILD_DIR/package/base-files/files/usr/libexec/992_set-wifi-uci.sh" ]]
[[ ! -e "$BUILD_DIR/package/base-files/files/etc/uci-defaults/992_set-wifi-uci.sh" ]]
nowifi="$WORK/nowifi"
BUILD_DIR="$nowifi" BUILD_DEVICE=jdcloud_ipq60xx_immwrt_nowifi fix_default_set
[[ -f "$nowifi/package/base-files/files/etc/uci-defaults/991_custom_settings" ]]
[[ ! -e "$nowifi/package/base-files/files/etc/uci-defaults/992_set-wifi-uci.sh" ]]

dts="$nowifi/target/linux/qualcommax/dts"
mkdir -p "$dts"
for file in ipq6000-re-ss-01.dts ipq6010-re-cs.dtsi ipq6000-xiaomi.dtsi unrelated.dts; do
    printf '#include "ipq6018.dtsi"\n' >"$dts/$file"
done
printf '#include "ipq6010-re-cs.dtsi"\n' >"$dts/ipq6010-re-cs-07.dts"
cp "$dts/ipq6010-re-cs-07.dts" "$dts/ipq6010-re-cs-02.dts"
printf '#include "ipq6000-xiaomi.dtsi"\n' >"$dts/ipq6000-ax5-jdcloud.dts"
for board in ipq6000-re-ss-01 ipq6010-re-cs-02 ipq6000-ax5-jdcloud; do
    printf '&wifi { status = "okay"; };\n' >>"$dts/$board.dts"
done
cat >>"$dts/ipq6010-re-cs-02.dts" <<'EOF'
&pcie0 {
    status = "okay";
    pcie@0 {
        wifi@0,0 {
            status = "okay";
        };
    };
};
EOF
printf '#include "ipq6018.dtsi"\n' >"$dts/ipq6018-nowifi.dtsi"
BUILD_DIR="$nowifi" set_qualcommax_nowifi jdcloud_ipq60xx_immwrt
grep -Fxq '#include "ipq6018.dtsi"' "$dts/ipq6000-re-ss-01.dts"
grep -A1 -F 'wifi@0,0 {' "$dts/ipq6010-re-cs-02.dts" | grep -Fq 'status = "okay";'
BUILD_DIR="$nowifi" set_qualcommax_nowifi jdcloud_ipq60xx_immwrt_nowifi
BUILD_DIR="$nowifi" set_qualcommax_nowifi jdcloud_ipq60xx_immwrt_nowifi
for file in ipq6000-re-ss-01.dts ipq6010-re-cs.dtsi ipq6000-xiaomi.dtsi; do
    grep -Fxq '#include "ipq6018-nowifi.dtsi"' "$dts/$file"
done
grep -Fxq '#include "ipq6018.dtsi"' "$dts/ipq6018-nowifi.dtsi"
grep -Fxq '#include "ipq6018.dtsi"' "$dts/unrelated.dts"
for board in ipq6000-re-ss-01 ipq6010-re-cs-02 ipq6010-re-cs-07 ipq6000-ax5-jdcloud; do
    [[ $(grep -Fxc '&wifi { status = "disabled"; };' "$dts/$board.dts") == 1 ]]
    [[ $(tail -n 1 "$dts/$board.dts") == '&q6v5_wcss { status = "disabled"; };' ]]
done
grep -A1 -F 'wifi@0,0 {' "$dts/ipq6010-re-cs-02.dts" | grep -Fq 'status = "disabled";'
grep -A1 -F '&pcie0 {' "$dts/ipq6010-re-cs-02.dts" | grep -Fq 'status = "okay";'
echo "PASS: all four nowifi device trees disable their radios"

rpc="$BUILD_DIR/feeds/luci/modules/luci-base/root/usr/share/rpcd/ucode/luci"
mkdir -p "$(dirname "$rpc")"
printf "%s\n" "const fd = popen('top -n1 | awk ...');" >"$WORK/native-rpc"
for device in supergateway_s20_immwrt jdcloud_ipq60xx_immwrt_nowifi jdcloud_ipq60xx_immwrt; do
    cp "$WORK/native-rpc" "$rpc"
    BUILD_DEVICE="$device" change_cpuusage
    BUILD_DEVICE="$device" change_cpuusage
    [[ $(wc -l <"$rpc") == 1 ]]
    if [[ $device != supergateway_s20_immwrt ]]; then
        grep -Fq "'/sbin/cpuusage --ppe-nss'" "$rpc"
        check_install sbin/cpuusage target/linux/qualcommax/base-files/sbin/cpuusage 755
    else
        grep -Fq "? '/sbin/cpuusage' :" "$rpc"
        [[ ! -e "$BUILD_DIR/target/linux/qualcommax/base-files/sbin/cpuusage" ]]
    fi
    [[ ! -e "$BUILD_DIR/target/linux/mediatek/filogic/base-files/sbin/cpuusage" ]]
done
echo "PASS: Qualcomm Wi-Fi and nowifi profiles both report wired PPE flows"

bash "$ROOT/tests/nikki_upgrade.sh"
bash "$BASE_PATH/../tests/wifi_defaults.sh"
mkdir "$WORK/core"
cp -a "$BASE_PATH/modules" "$WORK/core/modules"
cp "$BASE_PATH/update.sh" "$WORK/core/update.sh"
if bash "$WORK/core/update.sh" "$REPO_URL" "$REPO_BRANCH" "$WORK/never-cloned" none >"$WORK/missing.log" 2>&1; then
    echo "FAIL: missing runtime source accepted" >&2
    exit 1
fi
grep -q '运行时源文件不存在' "$WORK/missing.log"
[[ ! -e "$WORK/never-cloned" ]]
echo "PASS: missing runtime source fails before repository checkout"
