### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers

### AnyKernel setup
# global properties
properties() { '
kernel.string=Nihilys 6.12.120 R10.2 (Xiaomi 17 · MEMCOMP Dynamic Fusion + WebUI v2.8.3)
do.devicecheck=0
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
do.check_boot_version=0
device.name1=
device.name2=
device.name3=
device.name4=
device.name5=
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
keycheck.timeout=10
'; } # end properties


### AnyKernel install
## boot shell variables
block=boot
is_slot_device=auto
ramdisk_compression=auto
patch_vbmeta_flag=auto
no_magisk_check=1

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh

# GKI check
kernel_version=$(cat /proc/version | awk -F '-' '{print $1}' | awk '{print $3}')
case $kernel_version in
    5.10*) ksu_supported=true ;;
    5.15*) ksu_supported=true ;;
    6.1*) ksu_supported=true ;;
    6.6*) ksu_supported=true ;;
    6.12*) ksu_supported=true ;;
    *) ksu_supported=false ;;
esac

ui_print " " "  -> GKI Supported: $ksu_supported ($kernel_version)"
$ksu_supported || abort "  -> Non-GKI device, abort."

# boot install
split_boot

if [ -f "$SPLITIMG/ramdisk.cpio" ]; then
    unpack_ramdisk
    write_boot
else
    flash_boot
fi

# 内置伴生模块自动安装（刷完内核后自动刷入，失败绝不影响内核刷写结果）
install_companion_module() {
    local mod_zip=""
    for _cand in "$PWD"/companion/nihilys-xiaomi17-*.zip; do
        if [ -f "$_cand" ]; then
            mod_zip="$_cand"
            break
        fi
    done
    local installed=0
    local tmp_zip="/data/local/tmp/_nihilys_companion_install.zip"
    local tmp_log="/tmp/_nihilys_mod_install.log"
    [ -d /tmp ] || tmp_log="$PWD/_nihilys_mod_install.log"

    if [ ! -f "$mod_zip" ]; then
        return 0
    fi

    ui_print " "
    ui_print "=========================================="
    ui_print "  正在自动安装内置伴生调优模块 (WebUI v2.8.3 · R10.2 动态融合 + 4路黄金护栏 + UMMSv2 防误杀)"
    ui_print "=========================================="

    # 路径 1：KernelSU / SukiSU-Nova 运行态正式安装（联动 NoMount 等元模块）
    if [ -x /data/adb/ksu/bin/ksud ] && [ -d /data/adb/modules ] && [ -w /data/adb/modules ]; then
        if cp -f "$mod_zip" "$tmp_zip" 2>/dev/null; then
            if /data/adb/ksu/bin/ksud module install "$tmp_zip" >"$tmp_log" 2>&1; then
                installed=1
                ui_print "  -> ✅ 已通过 ksud 自动安装伴生模块 (重启后即可在模块页打开 WebUI)"
            else
                ui_print "  -> ! ksud 离线调用未成功，尝试直接写入模块目录..."
            fi
            rm -f "$tmp_zip" 2>/dev/null || true
        fi
    fi

    # 路径 2：APatch 运行态安装
    if [ "$installed" -eq 0 ] && [ -x /data/adb/apd ] && [ -d /data/adb/modules ] && [ -w /data/adb/modules ]; then
        if cp -f "$mod_zip" "$tmp_zip" 2>/dev/null; then
            if /data/adb/apd module install "$tmp_zip" >"$tmp_log" 2>&1; then
                installed=1
                ui_print "  -> ✅ 已通过 apd 自动安装伴生模块"
            fi
            rm -f "$tmp_zip" 2>/dev/null || true
        fi
    fi

    # 路径 3：Recovery（已解密 /data）或管理器回退直接写入
    if [ "$installed" -eq 0 ] && [ -d /data/adb/modules ] && [ -w /data/adb/modules ]; then
        local dst="/data/adb/modules/nihilys_lz4p_retention"
        rm -rf "$dst" 2>/dev/null || true
        mkdir -p "$dst"
        if unzip -qo "$mod_zip" -d "$dst" 2>/dev/null; then
            chmod 0755 "$dst" "$dst/webroot" "$dst/service.sh" "$dst/action.sh" "$dst/apply_tuning.sh" "$dst/status_json.sh" "$dst/uninstall.sh" 2>/dev/null || true
            chmod 0644 "$dst/module.prop" "$dst/skip_mount" "$dst/webroot/"* 2>/dev/null || true
            rm -f "$dst/customize.sh" 2>/dev/null || true
            installed=1
            ui_print "  -> ✅ 已直接展开伴生模块至 /data/adb/modules/nihilys_lz4p_retention"
        fi
    fi

    if [ "$installed" -eq 0 ]; then
        ui_print "  -> ! 当前环境未挂载可写的 /data/adb/modules，已跳过自动装模块"
        ui_print "  ->   开机后可随时在 SukiSU-Nova 手动刷入独立模块包"
    fi

    rm -f "$tmp_log" 2>/dev/null || true
    return 0
}

install_companion_module || true

ui_print " "
ui_print "Nihilys 6.12.120 R10.2 [动态融合引擎] (Xiaomi 17) 刷入完成！"
ui_print "- 内核特性: MEMCOMP 无块设备压缩 + R10.2 动态融合(LZ4P/NEON/ZSTD-L1) + 并发护栏 + KPM + NoMount + BBG + SFI4 + BBR/FQ-CoDel"
ui_print "- 伴生模块: WebUI v2.8.3（默认 4 路黄金护栏 + 开机自动取代 zram0 + UMMSv2 深度防误杀调优）"
ui_print " "
