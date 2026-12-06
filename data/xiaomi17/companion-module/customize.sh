#!/system/bin/sh
ui_print "=========================================="
ui_print " Nihilys 满血 LZ4P & 后台留存 v2.2 (WebUI)"
ui_print "=========================================="
ui_print "- 设备: $(getprop ro.product.device) ($(getprop ro.product.model))"
ui_print "- 内核: $(cat /proc/version 2>/dev/null | cut -d' ' -f1-3)"

if [ -r /sys/block/zram0/comp_algorithm ]; then
  ui_print "- ZRAM 算法: $(cat /sys/block/zram0/comp_algorithm)"
fi
if [ -r /sys/module/lz4p_nova/parameters/batch_enabled ]; then
  ui_print "- Nova LZ4P 批量快路径: $(cat /sys/module/lz4p_nova/parameters/batch_enabled)"
fi
if [ -r /sys/kernel/smart_cache/enable ]; then
  ui_print "- 小米 smart_cache 节点: 已检测到（MGLRU 开关将自动安全联动）"
fi

if [ -f /data/adb/nihilys_retention/config.env ]; then
  ui_print "- 检测到已有配置，已自动保留 /data/adb/nihilys_retention/config.env"
fi

set_perm_recursive "$MODPATH" 0 0 0755 0644
chmod 0755 "$MODPATH/service.sh" "$MODPATH/action.sh" "$MODPATH/apply_tuning.sh" "$MODPATH/status_json.sh" "$MODPATH/uninstall.sh" 2>/dev/null
ui_print "- 安装完成！重启后可在 SukiSU-Nova 模块页打开 WebUI 实时调参。"
