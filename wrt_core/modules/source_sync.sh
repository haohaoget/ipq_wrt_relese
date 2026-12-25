#!/usr/bin/env bash
# 上游源码与单包仓库同步。

update_golang() {
    if [[ -d ./feeds/packages/lang/golang ]]; then
        echo "正在更新 golang 软件包..."
        \rm -rf ./feeds/packages/lang/golang
        if ! git_retry clone --depth 1 -b "$GOLANG_BRANCH" "$GOLANG_REPO" ./feeds/packages/lang/golang; then
            echo "错误：克隆 golang 仓库 $GOLANG_REPO 失败" >&2
            exit 1
        fi
    fi
}

check_default_settings() {
    local settings_dir="$BUILD_DIR/package/emortal/default-settings"
    if [ -z "$(find "$BUILD_DIR/package" -type d -name "default-settings" -print -quit 2>/dev/null)" ]; then
        echo "在 $BUILD_DIR/package 中未找到 default-settings 目录，正在从 immortalwrt 仓库克隆..."
        local tmp_dir
        tmp_dir=$(mktemp -d)
        if git_retry clone --depth 1 --filter=blob:none --sparse https://github.com/immortalwrt/immortalwrt.git "$tmp_dir"; then
            pushd "$tmp_dir" >/dev/null
            git_retry sparse-checkout set package/emortal/default-settings
            mkdir -p "$(dirname "$settings_dir")"
            mv package/emortal/default-settings "$settings_dir"
            popd >/dev/null
            rm -rf "$tmp_dir"
            echo "default-settings 克隆并移动成功。"
        else
            echo "错误：克隆 immortalwrt 仓库失败" >&2
            rm -rf "$tmp_dir"
            exit 1
        fi
    fi
}

add_ax6600_led() {
    local athena_led_dir="$BUILD_DIR/package/emortal/luci-app-athena-led"
    local repo_url="https://github.com/NONGFAH/luci-app-athena-led.git"

    echo "正在添加 luci-app-athena-led..."
    rm -rf "$athena_led_dir" 2>/dev/null

    if ! git_retry clone --depth=1 "$repo_url" "$athena_led_dir"; then
        echo "错误：从 $repo_url 克隆 luci-app-athena-led 仓库失败" >&2
        exit 1
    fi

    if [ -d "$athena_led_dir" ]; then
        chmod +x "$athena_led_dir/root/usr/sbin/athena-led"
        chmod +x "$athena_led_dir/root/etc/init.d/athena_led"
    else
        echo "错误：克隆操作后未找到目录 $athena_led_dir" >&2
        exit 1
    fi
}

add_nf_deaf() {
    local nfdeaf_dir="$BUILD_DIR/package/kernel/nf_deaf"
    local repo_url="https://github.com/kob/nf_deaf-openwrt.git"

    echo "正在添加 nf_deaf..."
    rm -rf "$nfdeaf_dir" 2>/dev/null

    if ! git clone --depth=1 "$repo_url" "$nfdeaf_dir"; then
        echo "错误：从 $repo_url 克隆 nfdeaf 仓库失败" >&2
        exit 1
    fi

    # 对刚刚下载的 Makefile 进行自动化修改
    local makefile="$nfdeaf_dir/Makefile"
    if [ -f "$makefile" ]; then
        echo "正在修改 Makefile..."
        sed -i '/^PKG_SOURCE_DATE/d' "$makefile"
        sed -i 's/^PKG_SOURCE_VERSION:=.*/PKG_SOURCE_VERSION:=master/' "$makefile"
        echo "nf_deaf Makefile 修改完成！"
    else
        echo "警告：未找到 $makefile" >&2
    fi
}

fix_tailscale_nikki_tproxy() {
    local init="$1/files/tailscale.init"
    local anchor='^[[:space:]]*procd_set_param[[:space:]]+env[[:space:]]+TS_DEBUG_FIREWALL_MODE='

    # tailscaled 会将全局 src_valid_mark 置 1，导致 TProxy 的 IPv4 回程校验失败。
    # 在 tailscaled 启动前按 Nikki 的代理模式选择，避免依赖两项服务的启动顺序。
    if grep -Fq 'TS_DEBUG_DISABLE_SRC_VALID_MARK=true' "$init"; then
        return 0
    fi
    if [[ $(grep -Ec "$anchor" "$init") != 1 ]]; then
        echo "错误：无法定位 Tailscale 的 procd 环境变量设置：$init" >&2
        return 1
    fi
    sed -E -i "/$anchor/"'a\
  if [ -x /etc/init.d/nikki ]; then\
    case "$(uci -q get nikki.proxy.tcp_mode):$(uci -q get nikki.proxy.udp_mode)" in\
      tproxy:*|*:tproxy) procd_append_param env TS_DEBUG_DISABLE_SRC_VALID_MARK=true ;;\
    esac\
  fi' "$init"
}

update_tailscale() {
    # 处理 UPX 压缩工具依赖
    echo "正在检查并配置 UPX 压缩工具依赖..."
    local upx_dir="$BUILD_DIR/upx"
    local upx_path="$upx_dir/upx"

    if [ ! -x "$upx_path" ]; then
        mkdir -p "$upx_dir"

        # 检查系统全局是否已经安装了 upx
        if ! command -v upx &> /dev/null; then
            echo "系统未安装 upx, 正在尝试通过 apt-get 自动安装..."
            # 这里的 || true 是为了防止网络卡顿时 update 报错导致整个脚本退出
            sudo apt-get update -y || true
            sudo apt-get install -y upx-ucl
        fi

        # 找到系统 upx 的绝对路径，并建立 Makefile 需要的软链接
        local sys_upx=$(command -v upx)
        if [ -n "$sys_upx" ]; then
            ln -sf "$sys_upx" "$upx_path"
            echo "✔ 成功创建 UPX 软链接: $sys_upx -> $upx_path"
        else
            echo "❌ 警告: UPX 安装失败或未找到，稍后的编译可能仍然会报错！" >&2
        fi
    else
        echo "✔ UPX 工具已就绪 ($upx_path)"
    fi

    # 使用GuNanOvO/openwrt-tailscale的tailscale
    local repo_url="https://github.com/GuNanOvO/openwrt-tailscale.git"
    # tailscale 路径
    local target_dir="$BUILD_DIR/package/tailscale"
    # 源码在大仓库里的实际相对路径
    local sub_dir="package/tailscale"
    # 设置一个临时克隆目录
    local tmp_dir
    tmp_dir=$(mktemp -d)

    # 1. 如果存在旧的，先删掉
    if [ -d "$target_dir" ]; then
        echo "正在从 $target_dir 删除旧的 tailscale..."
        rm -rf "$target_dir"
    fi

    echo "正在使用稀疏克隆(sparse-checkout)拉取最新版 tailscale..."

    # 初始化并拉取仓库的骨架（不下载具体文件，极速）
    rm -rf "$tmp_dir"
    if ! git clone --depth 1 --filter=blob:none --sparse "$repo_url" "$tmp_dir"; then
        echo "错误：从 $repo_url 拉取仓库骨架失败" >&2
        exit 1
    fi

    # 告诉 Git 我们只需要 package/tailscale 这一个文件夹
    git -C "$tmp_dir" sparse-checkout set "$sub_dir"

    # 将下载好的子文件夹移动到我们真正需要的目标路径
    mv "$tmp_dir/$sub_dir" "$target_dir"
    # 修改 Makefile（删除包含 /builder 的行）
    if ! sed -i '/\/builder/d' "$target_dir/Makefile"; then
        echo "错误：修改 Makefile 失败" >&2
        exit 1
    fi
    # 清除临时文件夹的残留
    rm -rf "$tmp_dir"
    fix_tailscale_nikki_tproxy "$target_dir" || return 1

    echo "tailscale 更新完成！"
}

add_podman() {
    local podman_dir="$BUILD_DIR/package/luci-app-podman"
    local repo_url="https://github.com/Zerogiven-OpenWRT-Packages/luci-app-podman.git"
    rm -rf "$podman_dir" 2>/dev/null
    echo "正在添加 luci-app-podman..."
    if ! git clone --depth 1 "$repo_url" "$podman_dir"; then
        echo "错误：从 $repo_url 克隆 openwrt-podman 仓库失败" >&2
        exit 1
    fi
}

add_dufs() {
    local dufs_dir="$BUILD_DIR/package/luci-app-dufs"
    local repo_url="https://github.com/zouzonghao/luci-app-dufs.git"
    rm -rf "$dufs_dir" 2>/dev/null
    echo "正在添加 luci-app-dufs..."
    if ! git clone --depth 1 "$repo_url" "$dufs_dir"; then
        echo "错误：从 $repo_url 克隆 luci-app-dufs 仓库失败" >&2
        exit 1
    fi

}

add_qbittorrentstatic() {
    local qbittorrentstatic_dir="$BUILD_DIR/package/luci-app-qbittorrent-static"
    local repo_url="https://github.com/haohaoget/luci-app-qbittorrent-static.git"
    rm -rf "$qbittorrentstatic_dir" 2>/dev/null
    echo "正在添加 luci-app-qbittorrent-static..."
    if ! git clone --depth 1 "$repo_url" "$qbittorrentstatic_dir"; then
        echo "错误：从 $repo_url 克隆 luci-app-qbittorrent-static 仓库失败" >&2
        exit 1
    fi
}

add_open_nexttrace() (
    local repo_url="https://github.com/haohaoget/luci-app-open_nexttrace.git"
    local target_dir="$BUILD_DIR/package/open-nexttrace"
    local legacy_pkg="luci-app-open_nexttrace"
    local luci_pkg="luci-app-open-nexttrace"
    local tmp_dir pkg dir

    tmp_dir=$(mktemp -d) || return 1
    trap 'rm -rf "$tmp_dir"' EXIT
    echo "正在添加 $luci_pkg 和 open-nexttrace-core..."

    if ! git_retry clone --depth 1 --filter=blob:none --sparse -b main "$repo_url" "$tmp_dir"; then
        echo "错误：从 $repo_url 克隆仓库失败" >&2
        return 1
    fi
    if ! git_retry -C "$tmp_dir" sparse-checkout set "$legacy_pkg" "$luci_pkg" open-nexttrace-core; then
        echo "错误：稀疏检出 NextTrace 软件包失败" >&2
        return 1
    fi

    local app_dir="$tmp_dir/$luci_pkg"
    if [[ ! -d "$app_dir" && -d "$tmp_dir/$legacy_pkg" ]]; then
        mv "$tmp_dir/$legacy_pkg" "$app_dir" || return 1
    fi
    for pkg in "$luci_pkg" open-nexttrace-core; do
        if [ ! -f "$tmp_dir/$pkg/Makefile" ]; then
            echo "错误：NextTrace 仓库缺少 $pkg/Makefile" >&2
            return 1
        fi
    done

    # 保留上游仓库 URL 和 open_nexttrace 的 UCI、ubus、视图路径。
    sed -i "/^[[:space:]]*URL[[:space:]]*:=/!s/$legacy_pkg/$luci_pkg/g" "$app_dir/Makefile" || return 1
    for dir in "$app_dir/root/usr/share/luci/menu.d" "$app_dir/root/usr/share/rpcd/acl.d"; do
        if [[ -f "$dir/$legacy_pkg.json" ]]; then
            mv "$dir/$legacy_pkg.json" "$dir/$luci_pkg.json" || return 1
        fi
        if [[ -f "$dir/$luci_pkg.json" ]]; then
            sed -i "s/$legacy_pkg/$luci_pkg/g" "$dir/$luci_pkg.json" || return 1
        fi
    done

    mkdir -p "$target_dir" || return 1
    for pkg in "$luci_pkg" open-nexttrace-core; do
        rm -rf "$target_dir/$pkg" || return 1
        if ! mv "$tmp_dir/$pkg" "$target_dir/$pkg"; then
            echo "错误：无法安装 NextTrace 软件包 $pkg" >&2
            return 1
        fi
    done
    rm -rf "$target_dir/$legacy_pkg"
)

add_stuntman() {
    local repo_url="https://github.com/muink/openwrt-stuntman.git"
    local target_dir="$BUILD_DIR/package/stuntman"
    local tmp_dir

    tmp_dir=$(mktemp -d) || return 1
    echo "正在添加 stuntman-client..."

    if ! git_retry clone --depth 1 -b master "$repo_url" "$tmp_dir"; then
        echo "错误：从 $repo_url 克隆仓库失败" >&2
        rm -rf "$tmp_dir"
        return 1
    fi
    if [ ! -f "$tmp_dir/Makefile" ] || ! grep -q 'BuildPackage,\$(PKG_NAME)-client' "$tmp_dir/Makefile"; then
        echo "错误：Stuntman 仓库缺少 stuntman-client 软件包定义" >&2
        rm -rf "$tmp_dir"
        return 1
    fi

    rm -rf "$tmp_dir/.git"
    rm -rf "$target_dir"
    if ! mv "$tmp_dir" "$target_dir"; then
        echo "错误：无法安装 stuntman-client 软件包" >&2
        rm -rf "$tmp_dir"
        return 1
    fi
}

add_smart_srun() {
    local smart_srun_dir="$BUILD_DIR/package/smart-srun"
    local repo_url="https://github.com/matthewlu070111/smart-srun.git"
    local target_version="2.0.2"

    rm -rf "$smart_srun_dir" 2>/dev/null
    echo "正在添加 smart-srun..."
    if ! git clone --depth 1 "$repo_url" "$smart_srun_dir"; then
        echo "错误：从 $repo_url 克隆 smart-srun 仓库失败" >&2
        exit 1
    fi

    local makefile="$smart_srun_dir/Makefile"
    if [ -f "$makefile" ]; then
        if grep -q "PKG_VERSION:=" "$makefile"; then
            # 存在 PKG_VERSION，将其值为 0.0.0 的替换为目标版本号
            sed -i "s/PKG_VERSION:=0.0.0/PKG_VERSION:=${target_version}/g" "$makefile"
        else
            # 完全没有 PKG_VERSION，则在 PKG_NAME 下方追加一行
            sed -i "/PKG_NAME:=/a PKG_VERSION:=${target_version}" "$makefile"
        fi
        echo "已将 $makefile 中的 PKG_VERSION 校验并设置为 ${target_version}"
    fi
}

add_timecontrol() {
    local timecontrol_dir="$BUILD_DIR/package/luci-app-timecontrol"
    local repo_url="https://github.com/sirpdboy/luci-app-timecontrol.git"
    rm -rf "$timecontrol_dir" 2>/dev/null
    echo "正在添加 luci-app-timecontrol..."
    if ! git_retry clone --depth 1 "$repo_url" "$timecontrol_dir"; then
        echo "错误：从 $repo_url 克隆 luci-app-timecontrol 仓库失败" >&2
        exit 1
    fi
}

update_smartdns() {
    local SMARTDNS_REPO="https://github.com/ZqinKing/openwrt-smartdns.git"
    local SMARTDNS_DIR="$BUILD_DIR/feeds/packages/net/smartdns"
    local LUCI_APP_SMARTDNS_REPO="https://github.com/pymumu/luci-app-smartdns.git"
    local LUCI_APP_SMARTDNS_DIR="$BUILD_DIR/feeds/luci/applications/luci-app-smartdns"

    echo "正在更新 smartdns..."
    rm -rf "$SMARTDNS_DIR"
    if ! git_retry clone --depth=1 "$SMARTDNS_REPO" "$SMARTDNS_DIR"; then
        echo "错误：从 $SMARTDNS_REPO 克隆 smartdns 仓库失败" >&2
        exit 1
    fi

    # 新版 OpenWrt 把 Rust 构建规则移到了源码树的 include/，25.12 仍使用 packages feed。
    if [[ -f "$BUILD_DIR/include/rust-package.mk" ]] &&
        grep -Fxq 'include $(TOPDIR)/feeds/packages/lang/rust/rust-package.mk' "$SMARTDNS_DIR/Makefile"; then
        patch --batch --forward --fuzz=0 -d "$SMARTDNS_DIR" -p1 < "$BASE_PATH/patches/smartdns-rust-toolchain.patch" || return 1
    fi

    install -Dm644 "$BASE_PATH/patches/100-smartdns-optimize.patch" "$SMARTDNS_DIR/patches/100-smartdns-optimize.patch"
    sed -i '/define Build\/Compile\/smartdns-ui/,/endef/s/CC=\$(TARGET_CC)/CC="\$(TARGET_CC_NOCACHE)"/' "$SMARTDNS_DIR/Makefile"

    echo "正在更新 luci-app-smartdns..."
    rm -rf "$LUCI_APP_SMARTDNS_DIR"
    if ! git_retry clone --depth=1 "$LUCI_APP_SMARTDNS_REPO" "$LUCI_APP_SMARTDNS_DIR"; then
        echo "错误：从 $LUCI_APP_SMARTDNS_REPO 克隆 luci-app-smartdns 仓库失败" >&2
        exit 1
    fi
}

update_mwan3_fw4() {
    local mwan3_repo="https://github.com/dl12345/mwan3.git"
    local luci_app_mwan3_repo="https://github.com/dl12345/luci-app-mwan3.git"
    local mwan3_branch="openwrt-25.12"
    local mwan3_dir="$BUILD_DIR/feeds/packages/net/mwan3"
    local luci_app_mwan3_dir="$BUILD_DIR/feeds/luci/applications/luci-app-mwan3"

    echo "正在更新 mwan3 fw4 适配版本..."
    mkdir -p "$(dirname "$mwan3_dir")" "$(dirname "$luci_app_mwan3_dir")"
    rm -rf "$mwan3_dir" "$luci_app_mwan3_dir"

    if ! git_retry clone --depth 1 -b "$mwan3_branch" "$mwan3_repo" "$mwan3_dir"; then
        echo "错误：从 $mwan3_repo 克隆 mwan3 仓库失败" >&2
        exit 1
    fi

    echo "正在更新 luci-app-mwan3 fw4 适配版本..."
    if ! git_retry clone --depth 1 -b "$mwan3_branch" "$luci_app_mwan3_repo" "$luci_app_mwan3_dir"; then
        echo "错误：从 $luci_app_mwan3_repo 克隆 luci-app-mwan3 仓库失败" >&2
        exit 1
    fi
}

update_diskman() {
    local path="$BUILD_DIR/feeds/luci/applications/luci-app-diskman"
    local repo_url="https://github.com/lisaac/luci-app-diskman.git"
    if [ -d "$path" ]; then
        echo "正在更新 diskman..."
        cd "$BUILD_DIR/feeds/luci/applications" || return
        \rm -rf "luci-app-diskman"

        if ! git_retry clone --filter=blob:none --no-checkout "$repo_url" diskman; then
            echo "错误：从 $repo_url 克隆 diskman 仓库失败" >&2
            exit 1
        fi
        cd diskman || return

        git_retry sparse-checkout init --cone
        git_retry sparse-checkout set applications/luci-app-diskman || return

        git_retry checkout --quiet

        mv applications/luci-app-diskman ../luci-app-diskman || return
        cd .. || return
        \rm -rf diskman
        cd "$BUILD_DIR"

        sed -i 's/fs-ntfs /fs-ntfs3 /g' "$path/Makefile"
        sed -i '/ntfs-3g-utils /d' "$path/Makefile"
    fi
}

_sync_luci_lib_docker() {
    local lib_path="$BUILD_DIR/feeds/luci/libs/luci-lib-docker"
    local repo_url="https://github.com/lisaac/luci-lib-docker.git"

    if [ ! -d "$lib_path" ]; then
        echo "正在同步 luci-lib-docker..."
        mkdir -p "$BUILD_DIR/feeds/luci/libs" || return
        cd "$BUILD_DIR/feeds/luci/libs" || return

        if ! git_retry clone --filter=blob:none --no-checkout "$repo_url" luci-lib-docker-tmp; then
            echo "错误：从 $repo_url 克隆 luci-lib-docker 仓库失败" >&2
            exit 1
        fi
        cd luci-lib-docker-tmp || return

        git_retry sparse-checkout init --cone
        git_retry sparse-checkout set collections/luci-lib-docker || return

        git_retry checkout --quiet

        mv collections/luci-lib-docker ../luci-lib-docker || return
        cd .. || return
        sed -i 's/^PKG_VERSION:=v/PKG_VERSION:=/' "$lib_path/Makefile"
        \rm -rf luci-lib-docker-tmp
        cd "$BUILD_DIR"
        echo "luci-lib-docker 同步完成"
    fi
}

update_dockerman() {
    local path="$BUILD_DIR/feeds/luci/applications/luci-app-dockerman"
    local repo_url="https://github.com/lisaac/luci-app-dockerman.git"

    if [ -d "$path" ]; then
        echo "正在更新 dockerman..."
        _sync_luci_lib_docker || return

        cd "$BUILD_DIR/feeds/luci/applications" || return
        \rm -rf "luci-app-dockerman"

        if ! git_retry clone --filter=blob:none --no-checkout "$repo_url" dockerman; then
            echo "错误：从 $repo_url 克隆 dockerman 仓库失败" >&2
            exit 1
        fi
        cd dockerman || return

        git_retry sparse-checkout init --cone
        git_retry sparse-checkout set applications/luci-app-dockerman || return

        git_retry checkout --quiet

        mv applications/luci-app-dockerman ../luci-app-dockerman || return
        cd .. || return
        \rm -rf dockerman
        cd "$BUILD_DIR"

        sed -i 's/^PKG_VERSION:=v/PKG_VERSION:=/' "$path/Makefile"
        echo "dockerman 更新完成"
    fi
}

fix_miniupnpd() {
    local miniupnpd_dir="$BUILD_DIR/feeds/packages/net/miniupnpd"
    local patch_file="999-change-default-leaseduration.patch"
    local upstream_repo="https://github.com/immortalwrt/packages.git"
    local upstream_branch="openwrt-25.12"

    if [ -d "$miniupnpd_dir" ] && [ -f "$BASE_PATH/patches/$patch_file" ]; then
        if ! sync_sparse_packages_to_feed_dir \
            "$upstream_repo" \
            "$upstream_branch" \
            "$BUILD_DIR/feeds/packages" \
            "immortalwrt/packages" \
            "net/miniupnpd"; then
            echo "错误：同步 miniupnpd 到 $upstream_branch 分支失败" >&2
            return 1
        fi

        install -Dm644 "$BASE_PATH/patches/$patch_file" "$miniupnpd_dir/patches/$patch_file"
    fi
}

update_pbr() {
    local pbr_dir="$BUILD_DIR/feeds/packages/net/pbr"
    local luci_pbr_dir="$BUILD_DIR/feeds/luci/applications/luci-app-pbr"
    local pbr_repo="https://github.com/openwrt/packages.git"
    local luci_repo="https://github.com/openwrt/luci.git"
    local upstream_branch="master"

    if [ ! -d "$pbr_dir" ] && [ ! -d "$luci_pbr_dir" ]; then
        return 0
    fi

    echo "正在成对同步上游 OpenWrt master 最新快照版 PBR 与 LuCI 界面..."
    if ! sync_sparse_packages_to_feed_dir \
        "$pbr_repo" \
        "$upstream_branch" \
        "$BUILD_DIR/feeds/packages" \
        "openwrt/packages" \
        "net/pbr"; then
        echo "错误：同步 pbr 到 $upstream_branch 分支失败" >&2
        return 1
    fi

    if ! sync_sparse_packages_to_feed_dir \
        "$luci_repo" \
        "$upstream_branch" \
        "$BUILD_DIR/feeds/luci" \
        "openwrt/luci" \
        "applications/luci-app-pbr"; then
        echo "错误：同步 luci-app-pbr 到 $upstream_branch 分支失败" >&2
        return 1
    fi
}
