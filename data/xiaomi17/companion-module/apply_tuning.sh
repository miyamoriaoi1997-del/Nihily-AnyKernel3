#!/system/bin/sh
# Nihilys Xiaomi 17 满血 LZ4P / MEMCOMP + 后台留存 核心调优引擎（支持 config.env 持久化参数）

MODDIR="${MODDIR:-${0%/*}}"
CFGDIR="/data/adb/nihilys_retention"
CFGFILE="$CFGDIR/config.env"
LOGFILE="$CFGDIR/status.log"
PROPFILE="$MODDIR/module.prop"
mkdir -p "$CFGDIR"

# 默认推荐参数（自动兼容 R8 ZRAM 与 R9-MC MEMCOMP 内核）
PRESET="balanced"
BATCH_ENABLED="Y"
MEMCOMP_BATCH="Y"
MEMCOMP_REPLACE_ZRAM="1"
MTHP_16K="always"
MTHP_32K="madvise"
MTHP_64K="always"
MTHP_2M="madvise"
ZRAM_READ_AHEAD_KB="0"
VM_PAGE_CLUSTER="0"
MGLRU_ENABLE="1"
MGLRU_MIN_TTL_MS="500"
VMA_RA_BOUNDARY="1"
VM_SWAPPINESS="160"
MEMCG_APP_SWAP="160"
MEMCG_FREEZE_SWAP="180"
MEMCG_CRIT_SWAP="130"
MEMCG_GAME_SWAP="100"
VM_VFS_CACHE_PRESSURE="60"
VM_WATERMARK_SCALE="50"
VM_WATERMARK_BOOST="0"
VM_DIRTY_WRITEBACK="1500"
VM_STAT_INTERVAL="10"
SDA_SCHEDULER="keep"

write_default_config() {
  cat > "$CFGFILE" <<'EOF'
PRESET=balanced
BATCH_ENABLED=Y
MEMCOMP_BATCH=Y
MEMCOMP_REPLACE_ZRAM=1
MTHP_16K=always
MTHP_32K=madvise
MTHP_64K=always
MTHP_2M=madvise
ZRAM_READ_AHEAD_KB=0
VM_PAGE_CLUSTER=0
MGLRU_ENABLE=1
MGLRU_MIN_TTL_MS=500
VMA_RA_BOUNDARY=1
VM_SWAPPINESS=160
MEMCG_APP_SWAP=160
MEMCG_FREEZE_SWAP=180
MEMCG_CRIT_SWAP=130
MEMCG_GAME_SWAP=100
VM_VFS_CACHE_PRESSURE=60
VM_WATERMARK_SCALE=50
VM_WATERMARK_BOOST=0
VM_DIRTY_WRITEBACK=1500
VM_STAT_INTERVAL=10
SDA_SCHEDULER=keep
EOF
}

if [ ! -f "$CFGFILE" ]; then
  write_default_config
fi

# 仅读取白名单 KEY=VALUE，防止配置文件注入
while IFS='=' read -r k v; do
  case "$k" in
    PRESET|BATCH_ENABLED|MEMCOMP_BATCH|MEMCOMP_REPLACE_ZRAM|MTHP_16K|MTHP_32K|MTHP_64K|MTHP_2M|ZRAM_READ_AHEAD_KB|VM_PAGE_CLUSTER|MGLRU_ENABLE|MGLRU_MIN_TTL_MS|VMA_RA_BOUNDARY|VM_SWAPPINESS|MEMCG_APP_SWAP|MEMCG_FREEZE_SWAP|MEMCG_CRIT_SWAP|MEMCG_GAME_SWAP|VM_VFS_CACHE_PRESSURE|VM_WATERMARK_SCALE|VM_WATERMARK_BOOST|VM_DIRTY_WRITEBACK|VM_STAT_INTERVAL|SDA_SCHEDULER)
      v=$(printf '%s' "$v" | tr -cd 'A-Za-z0-9_-')
      [ -n "$v" ] && eval "$k=\$v"
      ;;
  esac
done < "$CFGFILE"

clamp() {
  local val="$1" min="$2" max="$3" def="$4"
  case "$val" in
    ''|*[!0-9]*) echo "$def"; return ;;
  esac
  if [ "$val" -lt "$min" ]; then echo "$min"
  elif [ "$val" -gt "$max" ]; then echo "$max"
  else echo "$val"
  fi
}

check_thp() {
  case "$1" in
    always|madvise|inherit|never) echo "$1" ;;
    *) echo "$2" ;;
  esac
}

case "$BATCH_ENABLED" in Y|N) ;; *) BATCH_ENABLED="Y" ;; esac
case "$MEMCOMP_BATCH" in Y|N) ;; *) MEMCOMP_BATCH="Y" ;; esac
case "$MEMCOMP_REPLACE_ZRAM" in 0|1) ;; *) MEMCOMP_REPLACE_ZRAM="1" ;; esac
MTHP_16K=$(check_thp "$MTHP_16K" "always")
MTHP_32K=$(check_thp "$MTHP_32K" "madvise")
MTHP_64K=$(check_thp "$MTHP_64K" "always")
MTHP_2M=$(check_thp "$MTHP_2M" "madvise")
ZRAM_READ_AHEAD_KB=$(clamp "$ZRAM_READ_AHEAD_KB" 0 512 0)
VM_PAGE_CLUSTER=$(clamp "$VM_PAGE_CLUSTER" 0 4 0)
case "$MGLRU_ENABLE" in 0|1) ;; *) MGLRU_ENABLE="1" ;; esac
MGLRU_MIN_TTL_MS=$(clamp "$MGLRU_MIN_TTL_MS" 0 5000 500)
case "$VMA_RA_BOUNDARY" in 0|1) ;; *) VMA_RA_BOUNDARY="1" ;; esac
VM_SWAPPINESS=$(clamp "$VM_SWAPPINESS" 10 200 160)
MEMCG_APP_SWAP=$(clamp "$MEMCG_APP_SWAP" 10 200 160)
MEMCG_FREEZE_SWAP=$(clamp "$MEMCG_FREEZE_SWAP" 10 200 180)
MEMCG_CRIT_SWAP=$(clamp "$MEMCG_CRIT_SWAP" 10 200 130)
MEMCG_GAME_SWAP=$(clamp "$MEMCG_GAME_SWAP" 0 200 100)
VM_VFS_CACHE_PRESSURE=$(clamp "$VM_VFS_CACHE_PRESSURE" 10 200 60)
VM_WATERMARK_SCALE=$(clamp "$VM_WATERMARK_SCALE" 10 200 50)
VM_WATERMARK_BOOST=$(clamp "$VM_WATERMARK_BOOST" 0 15000 0)
VM_DIRTY_WRITEBACK=$(clamp "$VM_DIRTY_WRITEBACK" 100 6000 1500)
VM_STAT_INTERVAL=$(clamp "$VM_STAT_INTERVAL" 1 60 10)
case "$SDA_SCHEDULER" in keep|cpq|adios) ;; *) SDA_SCHEDULER="keep" ;; esac

log() {
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo boot)" "$*" >> "$LOGFILE"
}

write_node() {
  local val="$1" path="$2"
  if [ -w "$path" ] || [ -e "$path" ]; then
    printf '%s' "$val" > "$path" 2>/dev/null && return 0
  fi
  return 1
}

if [ -f "$LOGFILE" ] && [ "$(wc -l < "$LOGFILE" 2>/dev/null || echo 0)" -gt 200 ]; then
  tail -n 100 "$LOGFILE" > "$LOGFILE.tmp" && mv "$LOGFILE.tmp" "$LOGFILE"
fi

MC_PRESENT=0
if [ -r /sys/kernel/mm/memcomp/compressor ] && [ -r /sys/kernel/mm/memcomp/stat ]; then
  MC_PRESENT=1
fi

log "=== 应用配置 (preset=$PRESET, memcomp=$MC_PRESENT) ==="

# 1. MEMCOMP 取代 zram0 与 R8 Folio 批量编码
if [ "$MC_PRESENT" = "1" ]; then
  write_node "$MEMCOMP_BATCH" /sys/module/lz4p_nova/parameters/memcomp_batch_enabled
  if [ "$MEMCOMP_REPLACE_ZRAM" = "1" ]; then
    # 彻底下线原厂 zram0，避免双重压缩与带真实 swap 下的 4.8x 尾延迟退化
    if grep -q '/zram0' /proc/swaps 2>/dev/null; then
      swapoff /dev/block/zram0 2>/dev/null && log "memcomp: 已执行 swapoff /dev/block/zram0" || log "memcomp: swapoff zram0 返回非零（忽略继续）"
    fi
    if [ -e /sys/block/zram0/disksize ]; then
      chmod 0644 /sys/block/zram0/disksize 2>/dev/null || true
      write_node "1" /sys/block/zram0/reset
      chmod 0444 /sys/block/zram0/disksize 2>/dev/null || true
    fi
    # 卸载小米原厂 scene_swappiness：其 free_swap_threshold=25600 会在 SwapTotal=0 时将 swappiness 强行置 0，导致 kswapd/直接回收完全跳过匿名页
    if [ -d /sys/module/scene_swappiness ]; then
      for _try in 1 2 3; do
        rmmod scene_swappiness 2>/dev/null && break
        sleep 0.2
      done
      if [ ! -d /sys/module/scene_swappiness ]; then
        log "memcomp: 已卸载 scene_swappiness（解除 SwapTotal=0 强制置零 swappiness 限制）"
      else
        log "memcomp: 警告 scene_swappiness 卸载失败"
      fi
    fi
    # 防止 Android lmkd 因 SwapTotal=0 误判无交换空间而提前杀后台（仅在值非 0 时写入，避免重复触发 lmkd --reinit）
    if [ "$(getprop persist.device_config.lmkd_native.swap_free_low_percentage 2>/dev/null)" != "0" ]; then
      setprop persist.device_config.lmkd_native.swap_free_low_percentage 0 2>/dev/null || true
    fi
    if [ "$(getprop ro.lmk.swap_free_low_percentage 2>/dev/null)" != "0" ]; then
      setprop ro.lmk.swap_free_low_percentage 0 2>/dev/null || true
    fi
    write_node "N" /sys/module/lz4p_nova/parameters/batch_enabled
  else
    if [ -e /sys/block/zram0/disksize ]; then
      chmod 0644 /sys/block/zram0/disksize 2>/dev/null || true
    fi
    write_node "$BATCH_ENABLED" /sys/module/lz4p_nova/parameters/batch_enabled
  fi
else
  write_node "$BATCH_ENABLED" /sys/module/lz4p_nova/parameters/batch_enabled
fi

# 2. mTHP 16K/64K 批量快路径（同时喂给 R8 zram0 批处理与 R9-MC memcomp folio 批处理）
write_node "always" /sys/kernel/mm/transparent_hugepage/enabled
write_node "never" /sys/kernel/mm/transparent_hugepage/defrag
write_node "1" /sys/kernel/mm/transparent_hugepage/shrink_underused
write_node "$MTHP_16K" /sys/kernel/mm/transparent_hugepage/hugepages-16kB/enabled
write_node "$MTHP_32K" /sys/kernel/mm/transparent_hugepage/hugepages-32kB/enabled
write_node "$MTHP_64K" /sys/kernel/mm/transparent_hugepage/hugepages-64kB/enabled
write_node "$MTHP_2M" /sys/kernel/mm/transparent_hugepage/hugepages-2048kB/enabled
write_node "$ZRAM_READ_AHEAD_KB" /sys/block/zram0/queue/read_ahead_kb
write_node "$VM_PAGE_CLUSTER" /proc/sys/vm/page-cluster

# 3. MGLRU 与小米 smart_cache 无竞态安全联动 + VMA 边界预读
SC_NODE="/sys/kernel/smart_cache/enable"
if [ "$MGLRU_ENABLE" = "1" ]; then
  if [ -e "$SC_NODE" ]; then
    chmod 0644 "$SC_NODE" 2>/dev/null || true
    write_node "0" "$SC_NODE"
    chmod 0444 "$SC_NODE" 2>/dev/null || true
  fi
  write_node "$MGLRU_MIN_TTL_MS" /sys/kernel/mm/lru_gen/min_ttl_ms
  write_node "7" /sys/kernel/mm/lru_gen/enabled
else
  write_node "0" /sys/kernel/mm/lru_gen/enabled
  write_node "$MGLRU_MIN_TTL_MS" /sys/kernel/mm/lru_gen/min_ttl_ms
  if [ -e "$SC_NODE" ]; then
    chmod 0644 "$SC_NODE" 2>/dev/null || true
    chown system:system "$SC_NODE" 2>/dev/null || true
    write_node "1" "$SC_NODE"
  fi
fi
write_node "$VMA_RA_BOUNDARY" /sys/kernel/mm/vma_readahead_boundary/enabled

# 4. 全局 VM 与分层 /dev/memcg 参数
write_node "$VM_SWAPPINESS" /proc/sys/vm/swappiness
write_node "$VM_VFS_CACHE_PRESSURE" /proc/sys/vm/vfs_cache_pressure
write_node "$VM_WATERMARK_SCALE" /proc/sys/vm/watermark_scale_factor
write_node "$VM_WATERMARK_BOOST" /proc/sys/vm/watermark_boost_factor
write_node "$VM_DIRTY_WRITEBACK" /proc/sys/vm/dirty_writeback_centisecs
write_node "$VM_STAT_INTERVAL" /proc/sys/vm/stat_interval

write_node "$VM_SWAPPINESS" /dev/memcg/memory.swappiness
write_node "$MEMCG_APP_SWAP" /dev/memcg/apps/memory.swappiness
write_node "$MEMCG_APP_SWAP" /dev/memcg/mimd/memory.swappiness
write_node "$MEMCG_FREEZE_SWAP" /dev/memcg/freeze-app/memory.swappiness

for d in /dev/memcg/mimd/uid_*; do
  [ -f "$d/memory.swappiness" ] && write_node "$MEMCG_APP_SWAP" "$d/memory.swappiness"
done
for d in /dev/memcg/mimd/critical* /dev/memcg/protected-app /dev/memcg/protect_memcg_* /dev/memcg/system; do
  [ -f "$d/memory.swappiness" ] && write_node "$MEMCG_CRIT_SWAP" "$d/memory.swappiness"
done
for d in /dev/memcg/camera /dev/memcg/camera/* /dev/memcg/game; do
  [ -f "$d/memory.swappiness" ] && write_node "$MEMCG_GAME_SWAP" "$d/memory.swappiness"
done

# 5. 可选 sda 调度器调节
if [ "$SDA_SCHEDULER" != "keep" ] && [ -w /sys/block/sda/queue/scheduler ]; then
  if grep -qw "$SDA_SCHEDULER" /sys/block/sda/queue/scheduler 2>/dev/null; then
    write_node "$SDA_SCHEDULER" /sys/block/sda/queue/scheduler
  fi
fi

# 6. 回读汇总并刷新 module.prop 状态描述
MGLRU=$(cat /sys/kernel/mm/lru_gen/enabled 2>/dev/null || echo "N/A")
SWAP_G=$(cat /proc/sys/vm/swappiness 2>/dev/null || echo "N/A")
SWAP_F=$(cat /dev/memcg/freeze-app/memory.swappiness 2>/dev/null || echo "N/A")
THP64=$(sed -n 's/.*\[\([^]]*\)\].*/\1/p' /sys/kernel/mm/transparent_hugepage/hugepages-64kB/enabled 2>/dev/null)
SC_EN=$(cat /sys/kernel/smart_cache/enable 2>/dev/null | tr -d ' \r\n')
[ -z "$SC_EN" ] && SC_EN="N/A"
if [ "$MGLRU" != "0x0000" ] && [ "$MGLRU" != "N/A" ]; then
  LRU_TAG="MGLRU=${MGLRU}(sc=${SC_EN})"
else
  LRU_TAG="传统LRU(sc=${SC_EN})"
fi

if [ "$MC_PRESENT" = "1" ]; then
  MC_ALG=$(cat /sys/kernel/mm/memcomp/compressor 2>/dev/null | tr -d '\r\n')
  MC_B=$(cat /sys/module/lz4p_nova/parameters/memcomp_batch_enabled 2>/dev/null | tr -d '\r\n')
  Z_ACT="OFF"
  grep -q '/zram0' /proc/swaps 2>/dev/null && Z_ACT="ON"
  eval "$(awk '{
    orig=$1+0; comp=$2+0; pool=$3+0;
    printf "MC_ORIG_MB=%.0f MC_COMP_MB=%.0f MC_POOL_MB=%.0f MC_RATIO=%.2f\n",
           orig/1048576, comp/1048576, pool/1048576, (comp>0 ? orig/comp : 0);
  }' /sys/kernel/mm/memcomp/stat 2>/dev/null)"
  log "生效[MEMCOMP]: alg=$MC_ALG mc_batch=$MC_B zram0=$Z_ACT thp64=$THP64 $LRU_TAG swap=${SWAP_G}/${SWAP_F} memcomp=${MC_ORIG_MB}MB->${MC_COMP_MB}MB(pool=${MC_POOL_MB}MB,${MC_RATIO}x)"
  DESC="[✅ MEMCOMP(${MC_ALG}|folioBatch=${MC_B}|zram0=${Z_ACT}) | ${LRU_TAG} | swap=${SWAP_G}/${SWAP_F} | ${MC_ORIG_MB}MB→${MC_COMP_MB}MB(${MC_RATIO}x)] WebUI v2.3.1"
else
  ALG=$(sed -n 's/.*\[\([^]]*\)\].*/\1/p' /sys/block/zram0/comp_algorithm 2>/dev/null)
  [ -z "$ALG" ] && ALG="unknown"
  BATCH=$(cat /sys/module/lz4p_nova/parameters/batch_enabled 2>/dev/null || echo "N/A")
  ZSTAT=$(cat /sys/block/zram0/mm_stat 2>/dev/null)
  DISK_B=$(cat /sys/block/zram0/disksize 2>/dev/null || echo 0)
  eval "$(echo "$ZSTAT" | awk -v disk="$DISK_B" '{
    orig=$1+0; comp=$2+0;
    printf "ORIG_MB=%.0f COMP_MB=%.0f DISK_GB=%.0f RATIO=%.2f\n",
           orig/1048576, comp/1048576, disk/1073741824, (comp>0 ? orig/comp : 0);
  }')"
  log "生效[ZRAM]: alg=$ALG batch=$BATCH thp64=$THP64 $LRU_TAG swap=${SWAP_G}/${SWAP_F} zram=${ORIG_MB}MB->${COMP_MB}MB(${RATIO}x/${DISK_GB}G)"
  DESC="[✅ 满血${ALG}(batch=${BATCH}|mTHP16/64=${THP64}) | ${LRU_TAG} | swap=${SWAP_G}/${SWAP_F} | ZRAM ${ORIG_MB}MB→${COMP_MB}MB(${RATIO}x/${DISK_GB}G)] WebUI v2.3.1"
fi

if [ -f "$PROPFILE" ]; then
  awk -v d="$DESC" 'BEGIN{done=0} /^description=/{print "description=" d; done=1; next} {print} END{if(!done) print "description=" d}' "$PROPFILE" > "$PROPFILE.tmp" && mv "$PROPFILE.tmp" "$PROPFILE"
fi
