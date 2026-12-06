#!/system/bin/sh
# 卸载清理：恢复原厂 smart_cache 权限与开关，并删除配置与日志目录，重启后所有内核参数恢复出厂默认
echo 0 > /sys/kernel/mm/lru_gen/enabled 2>/dev/null || true
if [ -e /sys/kernel/smart_cache/enable ]; then
  chmod 0644 /sys/kernel/smart_cache/enable 2>/dev/null || true
  chown system:system /sys/kernel/smart_cache/enable 2>/dev/null || true
  echo 1 > /sys/kernel/smart_cache/enable 2>/dev/null || true
fi
rm -rf /data/adb/nihilys_retention
