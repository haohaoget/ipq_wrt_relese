#!/usr/bin/env bash
# make defconfig 前后独立调用的配置修正。

config_value() {
    awk -F= -v key="$1" '
        { sub(/[[:space:]]+$/, "") }
        $1 == key { value = $2 }
        $0 == "# " key " is not set" { value = "n" }
        END { print value }
    ' "$BUILD_ROOT/.config"
}

sync_x86_64_distfeeds() {
    local distfeeds_path="$BUILD_ROOT/package/emortal/default-settings/files/99-distfeeds.conf"
    if grep -qE "^CONFIG_TARGET_x86_64=y" "$CONFIG_FILE"; then
        if [ -d "${distfeeds_path%/*}" ] && [ -f "$distfeeds_path" ]; then
            sed -i 's/aarch64_cortex-a53/x86_64/g' "$distfeeds_path"
        fi
    fi
}
