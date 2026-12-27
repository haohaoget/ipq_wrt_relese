#!/usr/bin/env bash
# 目标平台与基础系统修正。

set_qualcommax_nowifi() {
    # 按设备配置名判断，兼容 CI 将 BUILD_DIR 改为 action_build。
    [[ "${1:-}" == "jdcloud_ipq60xx_immwrt_nowifi" ]] || return 0

    local dts_path="$BUILD_DIR/target/linux/qualcommax/dts"
    local kernel_dts_path="$BUILD_DIR/target/linux/qualcommax/files/arch/arm64/boot/dts/qcom"
    local board file override
    local boards=(ipq6000-re-ss-01 ipq6010-re-cs-02 ipq6010-re-cs-07 ipq6000-ax5-jdcloud)

    if [[ ! -f "$dts_path/ipq6018-nowifi.dtsi" && ! -f "$kernel_dts_path/ipq6018-nowifi.dtsi" ]]; then
        echo "错误：无 Wi-Fi 构建缺少 ipq6018-nowifi.dtsi，已检查：$dts_path 和 $kernel_dts_path" >&2
        return 1
    fi

    # SS-01 直接包含 SoC 定义，CS 系列和 AX5 分别通过公共 dtsi 引入。
    sed -i 's/"ipq6018\.dtsi"/"ipq6018-nowifi.dtsi"/' \
        "$dts_path/ipq6000-re-ss-01.dts" "$dts_path/ipq6010-re-cs.dtsi" "$dts_path/ipq6000-xiaomi.dtsi" || return 1

    # 在板级定义之后关闭片上无线及其协处理器，保留以太网和 PPE 节点。
    for board in "${boards[@]}"; do
        file="$dts_path/$board.dts"
        if [[ ! -f "$file" ]]; then
            echo "错误：无 Wi-Fi 构建缺少设备树：$file" >&2
            return 1
        fi
        for override in '&wifi { status = "disabled"; };' '&q6v5_wcss { status = "disabled"; };'; do
            if ! grep -Fxq "$override" "$file"; then
                printf '\n%s\n' "$override" >>"$file" || return 1
            fi
        done
    done

    # CS-02 另有一颗 PCIe QCN9074，只关闭这个端点。
    sed -i '/^[[:space:]]*wifi@0,0[[:space:]]*{/,/};/s/status = "okay";/status = "disabled";/' \
        "$dts_path/ipq6010-re-cs-02.dts" || return 1
    echo "已为 jdcloud_ipq60xx_immwrt_nowifi 切换 qualcommax 无 Wi-Fi 设备树。"
}

remove_tweaked_packages() {
    local target_mk="$BUILD_DIR/include/target.mk"
    if [ -f "$target_mk" ]; then
        if grep -q "^DEFAULT_PACKAGES += \$(DEFAULT_PACKAGES.tweak)" "$target_mk"; then
            sed -i 's/DEFAULT_PACKAGES += $(DEFAULT_PACKAGES.tweak)/# DEFAULT_PACKAGES += $(DEFAULT_PACKAGES.tweak)/g' "$target_mk"
        fi
    fi
}

change_dnsmasq2full() {
    if ! grep -q "dnsmasq-full" "$BUILD_DIR/include/target.mk"; then
        sed -i 's/dnsmasq/dnsmasq-full/g' "$BUILD_DIR/include/target.mk"
    fi
}

fix_mk_def_depends() {
    sed -i 's/libustream-mbedtls/libustream-openssl/g' $BUILD_DIR/include/target.mk 2>/dev/null
    if [ -f $BUILD_DIR/target/linux/qualcommax/Makefile ]; then
        sed -i 's/wpad-openssl/wpad-mesh-openssl/g' $BUILD_DIR/target/linux/qualcommax/Makefile
    fi
}

fix_kconfig_recursive_dependency() {
    local file="$BUILD_DIR/scripts/package-metadata.pl"
    if [ -f "$file" ]; then
        sed -i 's/<PACKAGE_\$pkgname/!=y/g' "$file"
        echo "已修复 package-metadata.pl 的 Kconfig 递归依赖生成逻辑。"
    fi
}

update_default_lan_addr() {
    local CFG_PATH="$BUILD_DIR/package/base-files/files/bin/config_generate"
    if [ -f $CFG_PATH ]; then
        sed -i 's/192\.168\.[0-9]*\.[0-9]*/'$LAN_ADDR'/g' $CFG_PATH
    fi
}

remove_something_nss_kmod() {
    local ipq_mk_path="$BUILD_DIR/target/linux/qualcommax/Makefile"
    local target_mks=("$BUILD_DIR/target/linux/qualcommax/ipq60xx/target.mk" "$BUILD_DIR/target/linux/qualcommax/ipq807x/target.mk")

    for target_mk in "${target_mks[@]}"; do
        if [ -f "$target_mk" ]; then
            sed -i 's/kmod-qca-nss-crypto//g' "$target_mk"
        fi
    done

    if [ -f "$ipq_mk_path" ]; then
        sed -i '/kmod-qca-nss-drv-eogremgr/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-gre/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-map-t/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-match/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-mirror/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-tun6rd/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-tunipip6/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-vxlanmgr/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-wifi-meshmgr/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-macsec/d' "$ipq_mk_path"

        sed -i 's/automount //g' "$ipq_mk_path"
        sed -i 's/cpufreq //g' "$ipq_mk_path"
    fi
}

update_ath11k_fw() {
    local makefile="$BUILD_DIR/package/firmware/ath11k-firmware/Makefile"
    local ipq60_target="$BUILD_DIR/target/linux/qualcommax/ipq60xx/target.mk"
    local ipq807_target="$BUILD_DIR/target/linux/qualcommax/ipq807x/target.mk"

    # The recipe is SoC-specific rather than PPE-specific; use the updated owrt source for all builds.
    local url="https://raw.githubusercontent.com/VIKINGYFY/immortalwrt/refs/heads/owrt/package/firmware/ath11k-firmware/Makefile"

    if [ -d "$(dirname "$makefile")" ]; then
        echo "正在更新 ath11k-firmware Makefile..."
        (
            new_mk=$(mktemp) || exit 1
            trap 'rm -f "$new_mk"' EXIT
            trap 'exit 1' HUP INT TERM
            if ! curl_retry -fsSL -o "$new_mk" "$url"; then
                echo "错误：从 $url 下载 ath11k-firmware Makefile 失败" >&2
                exit 1
            fi
            if [ ! -s "$new_mk" ]; then
                echo "错误：下载的 ath11k-firmware Makefile 为空文件" >&2
                exit 1
            fi
            chmod --reference="$makefile" "$new_mk" || exit 1
            mv -f "$new_mk" "$makefile" || exit 1
        ) || return 1

        if [ -f "$ipq60_target" ]; then
            sed -i 's/ath11k-firmware-ipq6018\([^-[:alnum:]_]\|$\)/ath11k-firmware-ipq6018-ddwrt\1/g' "$ipq60_target"
        fi

        if [ -f "$ipq807_target" ]; then
            sed -i 's/ath11k-firmware-ipq8074\([^-[:alnum:]_]\|$\)/ath11k-firmware-ipq8074-ddwrt\1/g' "$ipq807_target"
        fi

        if [ -f "$ipq60_target" ] || [ -f "$ipq807_target" ]; then
            echo "已同步 ipq60xx/ipq807x ath11k 固件依赖为 ddwrt 包名。"
        fi
    fi
}

change_cpuusage() {
    local luci_rpc_path="$BUILD_DIR/feeds/luci/modules/luci-base/root/usr/share/rpcd/ucode/luci"
    local cpu_command="/sbin/cpuusage"
    if is_vikingyfy_owrt_build &&
        [[ -f "$BASE_PATH/deconfig/${BUILD_DEVICE:-}.config" ]] &&
        grep -qx 'CONFIG_TARGET_qualcommax=y' "$BASE_PATH/deconfig/$BUILD_DEVICE.config"; then
        cpu_command="/sbin/cpuusage --ppe-nss"
        install -Dm755 "$BASE_PATH/files/sbin/cpuusage" "$BUILD_DIR/target/linux/qualcommax/base-files/sbin/cpuusage" || return 1
    fi

    if [[ -f "$luci_rpc_path" ]]; then
        sed -i "s@const fd = popen('top -n1 | awk @const fd = popen(access('/sbin/cpuusage') ? '$cpu_command' : 'top -n1 | awk @" "$luci_rpc_path"
    fi
    if [[ "$cpu_command" == *" --ppe-nss" ]] &&
        ! grep -Fq "popen(access('/sbin/cpuusage') ? '$cpu_command'" "$luci_rpc_path"; then
        echo "错误：LuCI getCPUUsage 未接入 PPE/NSS cpuusage 脚本：$luci_rpc_path" >&2
        return 1
    fi
}

update_nss_pbuf_performance() {
    local pbuf_path="$BUILD_DIR/package/kernel/mac80211/files/pbuf.uci"
    if [ -d "$(dirname "$pbuf_path")" ] && [ -f $pbuf_path ]; then
        sed -i "s/auto_scale '1'/auto_scale 'off'/g" $pbuf_path
        sed -i "s/scaling_governor 'performance'/scaling_governor 'schedutil'/g" $pbuf_path
    fi
}

update_nss_diag() {
    local file="$BUILD_DIR/package/kernel/mac80211/files/nss_diag.sh"
    if [ -d "$(dirname "$file")" ] && [ -f "$file" ]; then
        \rm -f "$file"
        install -Dm755 "$BASE_PATH/files/sbin/nss_diag.sh" "$file"
    fi
}

update_dnsmasq_conf() {
    local file="$BUILD_DIR/package/network/services/dnsmasq/files/dhcp.conf"
    if [ -d "$(dirname "$file")" ] && [ -f "$file" ]; then
        sed -i '/dns_redirect/d' "$file"
    fi
}

add_backup_info_to_sysupgrade() {
    local conf_path="$BUILD_DIR/package/base-files/files/etc/sysupgrade.conf"

    install -Dm644 "$BASE_PATH/files/upgrade/nikki.sh" "$BUILD_DIR/package/base-files/files/lib/upgrade/nikki.sh" || return 1
    if [ -f "$conf_path" ]; then
        cat >"$conf_path" <<'EOF'
/root/
/etc/nikki/
/etc/AdGuardHome.yaml
/etc/easytier
/etc/tailscale/
/etc/lucky/
/etc/cloudflared/
/etc/containers/
/etc/init.d/container-*
EOF
    fi
}

set_custom_task() {
    local sh_dir="$BUILD_DIR/package/base-files/files/etc/init.d"
    cat <<'EOF' >"$sh_dir/custom_task"
#!/bin/sh /etc/rc.common
START=99

boot() {
    sed -i '/drop_caches/d' /etc/crontabs/root
    echo "15 3 * * * sync && echo 3 > /proc/sys/vm/drop_caches" >>/etc/crontabs/root

    sed -i '/wireguard_watchdog/d' /etc/crontabs/root

    local wg_ifname=$(wg show | awk '/interface/ {print $2}')

    if [ -n "$wg_ifname" ]; then
        echo "*/15 * * * * /usr/bin/wireguard_watchdog" >>/etc/crontabs/root
        uci set system.@system[0].cronloglevel='9'
        uci commit system
        /etc/init.d/cron restart
    fi

    crontab /etc/crontabs/root
}
EOF
    chmod +x "$sh_dir/custom_task"
}

fix_openssl_ktls() {
    local config_in="$BUILD_DIR/package/libs/openssl/Config.in"
    if [ -f "$config_in" ] && grep -qE '^[[:space:]]*select PACKAGE_kmod-tls[[:space:]]*$' "$config_in"; then
        echo "正在更新 OpenSSL kTLS 配置..."
        sed -i 's/^\([[:space:]]*\)select PACKAGE_kmod-tls[[:space:]]*$/\1depends on PACKAGE_kmod-tls\n\1default y if PACKAGE_kmod-tls/' "$config_in"
    fi
}

fix_opkg_check() {
    local patch_file="$BASE_PATH/patches/001-fix-provides-version-parsing.patch"
    local opkg_dir="$BUILD_DIR/package/system/opkg"
    if [ -f "$patch_file" ]; then
        install -Dm644 "$patch_file" "$opkg_dir/patches/001-fix-provides-version-parsing.patch"
    fi
}
