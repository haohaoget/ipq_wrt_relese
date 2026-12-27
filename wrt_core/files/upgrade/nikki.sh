#!/bin/sh

# 只从备份清单排除 Nikki 的两个程序目录，升级后使用新固件中的版本。
nikki_filter_backup() {
    sed -i -E '/^\/etc\/nikki\/+(ucode|scripts)(\/|$)/d' "$1" || exit 1
}

if [ -n "${sysupgrade_init_conffiles:-}" ]; then
    append sysupgrade_init_conffiles nikki_filter_backup
fi
