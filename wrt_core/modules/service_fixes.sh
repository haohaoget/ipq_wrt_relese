#!/usr/bin/env bash
# 已安装服务包与运行配置修正。

update_script_priority() {
    local qca_drv_path="$BUILD_DIR/package/feeds/nss_packages/qca-nss-drv/files/qca-nss-drv.init"
    if [ -d "${qca_drv_path%/*}" ] && [ -f "$qca_drv_path" ]; then
        sed -i 's/START=.*/START=88/g' "$qca_drv_path"
    fi

    local pbuf_path="$BUILD_DIR/package/kernel/mac80211/files/qca-nss-pbuf.init"
    if [ -d "${pbuf_path%/*}" ] && [ -f "$pbuf_path" ]; then
        sed -i 's/START=.*/START=89/g' "$pbuf_path"
    fi

    local mosdns_path="$(get_custom_feed_package_dir)/luci-app-mosdns/root/etc/init.d/mosdns"
    if [ -d "${mosdns_path%/*}" ] && [ -f "$mosdns_path" ]; then
        sed -i 's/START=.*/START=94/g' "$mosdns_path"
    fi
}

update_geoip() {
    local geodata_path="$(get_custom_feed_package_dir)/v2ray-geodata/Makefile"
    if [ -d "${geodata_path%/*}" ] && [ -f "$geodata_path" ]; then
        local GEOIP_VER=$(awk -F"=" '/GEOIP_VER:=/ {print $NF}' $geodata_path | grep -oE "[0-9]{1,}")
        if [ -n "$GEOIP_VER" ]; then
            local base_url="https://github.com/v2fly/geoip/releases/download/${GEOIP_VER}"
            local old_SHA256
            if ! old_SHA256=$(wget_retry -qO- "$base_url/geoip.dat.sha256sum" | awk '{print $1}'); then
                echo "错误：从 $base_url/geoip.dat.sha256sum 获取旧的 geoip.dat 校验和失败" >&2
                return 1
            fi
            local new_SHA256
            if ! new_SHA256=$(wget_retry -qO- "$base_url/geoip-only-cn-private.dat.sha256sum" | awk '{print $1}'); then
                echo "错误：从 $base_url/geoip-only-cn-private.dat.sha256sum 获取新的 geoip-only-cn-private.dat 校验和失败" >&2
                return 1
            fi
            if [ -n "$old_SHA256" ] && [ -n "$new_SHA256" ]; then
                if grep -q "$old_SHA256" "$geodata_path"; then
                    sed -i "s|=geoip.dat|=geoip-only-cn-private.dat|g" "$geodata_path"
                    sed -i "s/$old_SHA256/$new_SHA256/g" "$geodata_path"
                fi
            fi
        fi
    fi
}

fix_easytier_firewall() {
    local package_dir="$(get_custom_feed_package_dir)/luci-app-easytier"
    local helper_path="$BASE_PATH/patches/easytier-no-offload.sh"
    local init_path=""
    local candidate
    local patched_init

    # small-package 保存整个上游仓库，官方单包目录则直接包含 root/。
    for candidate in "$package_dir" "$package_dir/luci-app-easytier"; do
        if [ -f "$candidate/root/etc/init.d/easytier" ]; then
            init_path="$candidate/root/etc/init.d/easytier"
            package_dir="$candidate"
            break
        fi
    done

    if [ -z "$init_path" ] || [ ! -f "$helper_path" ]; then
        echo "错误：缺少 EasyTier 启动脚本或 PPE 防火墙修复脚本" >&2
        return 1
    fi

    if ! grep -Fq '/bin/sh /usr/share/easytier/firewall-offload.sh start' "$init_path" || \
       ! grep -Fq '/bin/sh /usr/share/easytier/firewall-offload.sh stop' "$init_path"; then
        if grep -Fq '/bin/sh /usr/share/easytier/firewall-offload.sh' "$init_path"; then
            echo "错误：EasyTier PPE 防火墙修复钩子不完整，请检查启动脚本" >&2
            return 1
        fi
        if [ "$(grep -Ec '^start_service\(\)[[:space:]]*\{' "$init_path")" != "1" ] || \
           [ "$(grep -Ec '^stop_service\(\)[[:space:]]*\{' "$init_path")" != "1" ]; then
            echo "错误：EasyTier 启动/停止函数已变更，无法安装 PPE 防火墙修复" >&2
            return 1
        fi

        patched_init=$(mktemp) || return 1
        if ! awk '
            { print }
            /^start_service\(\)[[:space:]]*\{/ {
                print "\t/bin/sh /usr/share/easytier/firewall-offload.sh start"
            }
            /^stop_service\(\)[[:space:]]*\{/ {
                print "\t/bin/sh /usr/share/easytier/firewall-offload.sh stop"
            }
        ' "$init_path" >"$patched_init" || ! sh -n "$patched_init"; then
            rm -f "$patched_init"
            return 1
        fi
        if ! cat "$patched_init" >"$init_path"; then
            rm -f "$patched_init"
            return 1
        fi
        rm -f "$patched_init"
    fi

    install -Dm755 "$helper_path" "$package_dir/root/usr/share/easytier/firewall-offload.sh" || return 1
    echo "已安装 EasyTier PPE 防火墙修复：$package_dir"
}

install_pbr_cmcc() {
    local pbr_pkg_dir="$BUILD_DIR/package/feeds/packages/pbr"
    [[ -d "$pbr_pkg_dir" ]] || return 0

    local makefile="$pbr_pkg_dir/Makefile"
    local config="$pbr_pkg_dir/files/etc/config/pbr"
    local source rule
    for source in "$BASE_PATH/files/pbr/pbr.user.cmcc6" "$BASE_PATH/files/pbr/pbr.user.cmcc" \
                  "$BASE_PATH/patches/pbr.user.fwmark"; do
        rule=${source##*/}
        install -Dm644 "$source" "$pbr_pkg_dir/files/usr/share/pbr/$rule" || return 1

        if [[ -f "$makefile" ]] && ! grep -Fq "./files/usr/share/pbr/$rule " "$makefile"; then
            sed -i "/pbr\\.user\\.netflix.*\\\$(1)/a\\\t\$(INSTALL_DATA) ./files/usr/share/pbr/$rule \$(1)/usr/share/pbr/$rule" "$makefile" || return 1
            if ! grep -Fq "./files/usr/share/pbr/$rule " "$makefile"; then
                echo "错误：未能在 PBR Makefile 中定位 pbr.user.netflix 安装锚点" >&2
                return 1
            fi
        fi

        if [[ -f "$config" ]] && ! grep -Fq "option path '/usr/share/pbr/$rule'" "$config"; then
            sed -i "/option path '\\/usr\\/share\\/pbr\\/pbr\\.user\\.netflix\\(\\.uc\\)\\?'/,/option enabled '0'/{
                /option enabled '0'/a\\
\\nconfig include\\n\\toption path '/usr/share/pbr/$rule'\\n\\toption enabled '0'
            }" "$config" || return 1
            if ! grep -Fq "option path '/usr/share/pbr/$rule'" "$config"; then
                echo "错误：未能在 PBR 默认配置中定位 pbr.user.netflix(.uc) 锚点" >&2
                return 1
            fi
        fi
    done
}

fix_quectel_cm() {
    local makefile_path="$BUILD_DIR/package/feeds/packages/quectel-cm/Makefile"
    local cmake_patch_path="$BUILD_DIR/package/feeds/packages/quectel-cm/patches/020-cmake.patch"

    if [ -f "$makefile_path" ]; then
        echo "正在修复 quectel-cm Makefile..."

        sed -i '/^PKG_SOURCE:=/d' "$makefile_path"
        sed -i '/^PKG_SOURCE_URL:=@IMMORTALWRT/d' "$makefile_path"
        sed -i '/^PKG_HASH:=/d' "$makefile_path"

        sed -i '/^PKG_RELEASE:=/a\
\
PKG_SOURCE_PROTO:=git\
PKG_SOURCE_URL:=https://github.com/Carton32/quectel-CM.git\
PKG_SOURCE_VERSION:=$(PKG_VERSION)\
PKG_MIRROR_HASH:=skip' "$makefile_path"

        sed -i 's/^PKG_RELEASE:=2$/PKG_RELEASE:=3/' "$makefile_path"

        echo "quectel-cm Makefile 修复完成。"
    fi

    if [ -f "$cmake_patch_path" ]; then
        sed -i 's/-cmake_minimum_required(VERSION 2\.4)$/-cmake_minimum_required(VERSION 2.4) /' "$cmake_patch_path"
        sed -i 's/project(quectel-CM)$/project(quectel-CM) /' "$cmake_patch_path"
    fi
}

set_nginx_default_config() {
    local nginx_config_path="$BUILD_DIR/feeds/packages/net/nginx-util/files/nginx.config"
    if [ -f "$nginx_config_path" ]; then
        cat >"$nginx_config_path" <<EOF
config main 'global'
        option uci_enable 'true'

config server '_lan'
        list listen '443 ssl default_server'
        list listen '[::]:443 ssl default_server'
        option server_name '_lan'
        list include 'restrict_locally'
        list include 'conf.d/*.locations'
        option uci_manage_ssl 'self-signed'
        option ssl_certificate '/etc/nginx/conf.d/_lan.crt'
        option ssl_certificate_key '/etc/nginx/conf.d/_lan.key'
        option ssl_session_cache 'shared:SSL:32k'
        option ssl_session_timeout '64m'
        option access_log 'off; # logd openwrt'

config server 'http_only'
        list listen '80'
        list listen '[::]:80'
        option server_name 'http_only'
        list include 'conf.d/*.locations'
        option access_log 'off; # logd openwrt'
EOF
    fi

    local nginx_template="$BUILD_DIR/feeds/packages/net/nginx-util/files/uci.conf.template"
    if [ -f "$nginx_template" ]; then
        if ! grep -q "client_body_in_file_only clean;" "$nginx_template"; then
            sed -i "/client_max_body_size 128M;/a\\
\tclient_body_in_file_only clean;\\
\tclient_body_temp_path /mnt/tmp;" "$nginx_template"
        fi
    fi

    local luci_support_script="$BUILD_DIR/feeds/packages/net/nginx/files-luci-support/60_nginx-luci-support"

    if [ -f "$luci_support_script" ]; then
        if ! grep -q "client_body_in_file_only off;" "$luci_support_script"; then
            echo "正在为 Nginx ubus location 配置应用修复..."
            sed -i "/ubus_parallel_req 2;/a\\        client_body_in_file_only off;\\n        client_max_body_size 1M;" "$luci_support_script"
        fi
    fi
}

update_uwsgi_limit_as() {
    local cgi_io_ini="$BUILD_DIR/feeds/packages/net/uwsgi/files-luci-support/luci-cgi_io.ini"
    local webui_ini="$BUILD_DIR/feeds/packages/net/uwsgi/files-luci-support/luci-webui.ini"

    if [ -f "$cgi_io_ini" ]; then
        sed -i 's/^limit-as = .*/limit-as = 8192/g' "$cgi_io_ini"
    fi

    if [ -f "$webui_ini" ]; then
        sed -i 's/^limit-as = .*/limit-as = 8192/g' "$webui_ini"
    fi
}

update_nginx_ubus_module() {
    local makefile_path="$BUILD_DIR/feeds/packages/net/nginx/Makefile"
    local source_date="2024-03-02"
    local source_version="564fa3e9c2b04ea298ea659b793480415da26415"
    local mirror_hash="92c9ab94d88a2fe8d7d1e8a15d15cfc4d529fdc357ed96d22b65d5da3dd24d7f"

    if [ -f "$makefile_path" ]; then
        sed -i "s/SOURCE_DATE:=2020-09-06/SOURCE_DATE:=$source_date/g" "$makefile_path"
        sed -i "s/SOURCE_VERSION:=b2d7260dcb428b2fb65540edb28d7538602b4a26/SOURCE_VERSION:=$source_version/g" "$makefile_path"
        sed -i "s/MIRROR_HASH:=515bb9d355ad80916f594046a45c190a68fb6554d6795a54ca15cab8bdd12fda/MIRROR_HASH:=$mirror_hash/g" "$makefile_path"
        echo "已更新 nginx-mod-ubus 模块的 SOURCE_DATE, SOURCE_VERSION 和 MIRROR_HASH。"
    else
        echo "错误：未找到 $makefile_path 文件，无法更新 nginx-mod-ubus 模块。" >&2
    fi
}

remove_dhcp_lan() {
    # 定义目标文件路径
    local conf_file="$BUILD_DIR/package/network/services/dnsmasq/files/dhcp.conf"

    # 检查文件是否存在，防止路径错误导致报错
    if [ -f "$conf_file" ]; then
        # 使用 sed 进行正则匹配并原地修改 (-i)
        # 使用 | 作为 sed 的分隔符，避免和路径中的 / 冲突
        # ^[[:space:]]* 匹配行首可能存在的任意空格或制表符（Tab）
        # #& 表示在匹配到的完整内容前加上 #

        sed -i "s|^[[:space:]]*option local[[:space:]]*'/lan/'|#&|" "$conf_file"
        sed -i "s|^[[:space:]]*option domain[[:space:]]*'lan'|#&|" "$conf_file"

        echo "✅ 成功注释 $conf_file 中的 local 和 domain 选项"
    fi
}

fix_nikki() {
    local NIKKI_DIR="$(get_custom_feed_source_dir)/nikki"
    local MAKEFILE="${NIKKI_DIR}/Makefile"

    # 检查 Makefile 是否存在
    if [ ! -f "${MAKEFILE}" ]; then
        echo "❌ 错误: 未找到 ${MAKEFILE}"
        return 1
    fi

    sed -i '/PKG_BUILD_DEPENDS:=golang\/host/d' "${MAKEFILE}"
    sed -i '/^PKG_BUILD_TIME:=/d' "${MAKEFILE}"
    sed -i '/^GO_PKG/d' "${MAKEFILE}"
    sed -i '/golang-package\.mk/d' "${MAKEFILE}"
    sed -i 's/\$(GO_ARCH_DEPENDS) //g' "${MAKEFILE}"
    sed -i 's/ firewall4 / +firewall4 /g' "${MAKEFILE}"
    sed -i '/call GoBinPackage/d' "${MAKEFILE}"
    echo "✅ nikki Makefile 修复完成!"
}
