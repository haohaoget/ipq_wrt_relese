#!/usr/bin/env bash
# 系统默认设置与初始 distfeeds。

fix_default_set() {
    # 替换默认主题依赖，并注入系统设置和目标平台通用补丁。
    if [ -d "$BUILD_DIR/feeds/luci/collections/" ]; then
        find "$BUILD_DIR/feeds/luci/collections/" -type f -name "Makefile" -exec sed -Ei "s/luci-theme-(bootstrap|design)/luci-theme-$THEME_SET/g" {} \;
    fi

    if is_zwrt_build && [[ -d "$BUILD_DIR/target/linux/zte/image" ]]; then
        find "$BUILD_DIR/target/linux/zte/image" -name '*.mk' -exec sed -Ei \
            "s/luci-theme-bootstrap[[:space:]]+luci-theme-design/luci-theme-$THEME_SET/g; s/luci-theme-(bootstrap|design)/luci-theme-$THEME_SET/g" {} \;
        rm -f "$BUILD_DIR/target/linux/zte/zx279133/base-files/etc/uci-defaults/99-zx279133-theme"
    fi

    local config_generate="$BUILD_DIR/package/base-files/files/bin/config_generate"
    if [[ -f "$config_generate" ]]; then
        sed -i -e 's/LibWrt/OpenWrt/g' -e 's/ImmortalWrt/OpenWrt/g' "$config_generate"
    fi
    install -Dm644 "$BASE_PATH/files/nftables.d/ios-loopback.rules" "$BUILD_DIR/package/base-files/files/etc/nftables.d/ios-loopback.rules" || return 1
    install -Dm544 "$BASE_PATH/files/uci-defaults/98-ios-loopback" "$BUILD_DIR/package/base-files/files/etc/uci-defaults/98-ios-loopback" || return 1
    install -Dm544 "$BASE_PATH/files/uci-defaults/98-nikki-upgrade" "$BUILD_DIR/package/base-files/files/etc/uci-defaults/98-nikki-upgrade"
    install -Dm544 "$BASE_PATH/files/uci-defaults/991_custom_settings" "$BUILD_DIR/package/base-files/files/etc/uci-defaults/991_custom_settings"
    if [[ -f "$BUILD_DIR/package/emortal/autocore/files/tempinfo" && -f "$BASE_PATH/files/misc/tempinfo" ]]; then
        cp -f "$BASE_PATH/files/misc/tempinfo" "$BUILD_DIR/package/emortal/autocore/files/tempinfo"
    fi
}

install_apk_distfeeds() {
    local emortal_def_dir="$BUILD_DIR/package/emortal/default-settings"
    local distfeeds_list="$emortal_def_dir/files/99-distfeeds.list"
    local customfeeds_list="$emortal_def_dir/files/99-customfeeds.list"
    local default_settings_file="$emortal_def_dir/files/99-default-settings"

    if [ -d "$emortal_def_dir" ]; then
        # 1. 生成官方源列表 (带 aarch64_cortex-a53 占位符，首次开机会被动态替换)
        cat <<'EOF' >"$distfeeds_list"
# openwrt_base
https://mirrors.vsean.net/openwrt/snapshots/packages/aarch64_cortex-a53/base/packages.adb
# openwrt_luci
https://mirrors.vsean.net/openwrt/snapshots/packages/aarch64_cortex-a53/luci/packages.adb
# openwrt_packages
https://mirrors.vsean.net/openwrt/snapshots/packages/aarch64_cortex-a53/packages/packages.adb
# openwrt_routing
https://mirrors.vsean.net/openwrt/snapshots/packages/aarch64_cortex-a53/routing/packages.adb
# openwrt_telephony
https://mirrors.vsean.net/openwrt/snapshots/packages/aarch64_cortex-a53/telephony/packages.adb
EOF

        # 2. 生成第三方扩展源列表
        cat <<'EOF' >"$customfeeds_list"
https://fantastic-packages.github.io/releases/25.12/packages/aarch64_cortex-a53/packages/packages.adb
EOF

        # 3. 下载第三方源的公钥证书并重命名为 pem 格式，放入 files 目录
        local pubkey_url="https://fantastic-packages.github.io/releases/25.12/20241123170031.pub"
        local dest_pem="$emortal_def_dir/files/fantastic-packages.pem"
        echo "正在下载 fantastic-packages 公钥..."
        if command -v curl >/dev/null 2>&1; then
            # 利用 curl 自身的重试机制辅助下载
            curl -fsSL --retry 3 -o "$dest_pem" "$pubkey_url" || return 1
        else
            wget -qO "$dest_pem" "$pubkey_url" || return 1
        fi

        if [[ ! -s "$dest_pem" ]]; then
            echo "错误：APK 软件源公钥为空：$dest_pem" >&2
            return 1
        fi

        # 4. 修改 Makefile，将文件拷贝到构建镜像的临时和对应目录
        # 公钥直接安装到 /etc/apk/keys/；源列表暂时放在 /etc/ 防止编译冲突
        sed -i "/define Package\/default-settings\/install/a\\
\\t\$(INSTALL_DIR) \$(1)/etc \$(1)/etc/apk/keys\\n\
\\t\$(INSTALL_DATA) ./files/99-distfeeds.list \$(1)/etc/99-distfeeds.list\\n\
\\t\$(INSTALL_DATA) ./files/99-customfeeds.list \$(1)/etc/99-customfeeds.list\\n\
\\t\$(INSTALL_DATA) ./files/fantastic-packages.pem \$(1)/etc/apk/keys/fantastic-packages.pem\\n" "$emortal_def_dir/Makefile"

        # 5. 在 99-default-settings (首次启动脚本) 中注入动态架构替换逻辑
        # 读取 /etc/apk/arch，将占位符替换为真实架构，然后覆盖到 APK 的配置目录
        sed -i "/exit 0/i\\
[ -f '/etc/apk/arch' ] && APK_ARCH=\$(cat /etc/apk/arch)\\n\
mkdir -p /etc/apk/repositories.d\\n\
if [ -f '/etc/99-distfeeds.list' ]; then\\n\
\\tsed \"s/aarch64_cortex-a53/\${APK_ARCH}/g\" '/etc/99-distfeeds.list' > '/etc/apk/repositories.d/distfeeds.list'\\n\
\\trm -f '/etc/99-distfeeds.list'\\n\
fi\\n\
if [ -f '/etc/99-customfeeds.list' ]; then\\n\
\\tsed \"s/aarch64_cortex-a53/\${APK_ARCH}/g\" '/etc/99-customfeeds.list' > '/etc/apk/repositories.d/customfeeds.list'\\n\
\\trm -f '/etc/99-customfeeds.list'\\n\
fi\\n" "$default_settings_file"
    fi
}
