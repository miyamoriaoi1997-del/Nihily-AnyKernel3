#!/system/bin/sh
# 卸载清理：恢复原厂 smart_cache、zram0 disksize 权限与 lmkd 默认属性
echo 0 > /sys/kernel/mm/lru_gen/enabled 2>/dev/null || true
if [ -e /sys/kernel/smart_cache/enable ]; then
  chmod 0644 /sys/kernel/smart_cache/enable 2>/dev/null || true
  chown system:system /sys/kernel/smart_cache/enable 2>/dev/null || true
  echo 1 > /sys/kernel/smart_cache/enable 2>/dev/null || true
fi
if [ -e /sys/block/zram0/disksize ]; then
  chmod 0644 /sys/block/zram0/disksize 2>/dev/null || true
fi
setprop persist.device_config.lmkd_native.swap_free_low_percentage "" 2>/dev/null || true
rm -rf /data/adb/nihilys_retention
