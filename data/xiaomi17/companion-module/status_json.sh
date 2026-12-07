#!/system/bin/sh
# 为 WebUI v2.3 提供单次高速 JSON 快照（同时支持 ZRAM 与 MEMCOMP 内核）

CFGFILE="/data/adb/nihilys_retention/config.env"

read_bracket() {
  sed -n 's/.*\[\([^]]*\)\].*/\1/p' "$1" 2>/dev/null | tr -d '\r\n'
}
read_val() {
  cat "$1" 2>/dev/null | head -n 1 | tr -d '\r\n'
}
json_esc() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

ALG=$(read_bracket /sys/block/zram0/comp_algorithm)
BATCH=$(read_val /sys/module/lz4p_nova/parameters/batch_enabled)
THP16=$(read_bracket /sys/kernel/mm/transparent_hugepage/hugepages-16kB/enabled)
THP32=$(read_bracket /sys/kernel/mm/transparent_hugepage/hugepages-32kB/enabled)
THP64=$(read_bracket /sys/kernel/mm/transparent_hugepage/hugepages-64kB/enabled)
THP2M=$(read_bracket /sys/kernel/mm/transparent_hugepage/hugepages-2048kB/enabled)
S16=$(read_val /sys/kernel/mm/transparent_hugepage/hugepages-16kB/stats/swpout); [ -z "$S16" ] && S16=0
S32=$(read_val /sys/kernel/mm/transparent_hugepage/hugepages-32kB/stats/swpout); [ -z "$S32" ] && S32=0
S64=$(read_val /sys/kernel/mm/transparent_hugepage/hugepages-64kB/stats/swpout); [ -z "$S64" ] && S64=0
F16=$(read_val /sys/kernel/mm/transparent_hugepage/hugepages-16kB/stats/swpout_fallback); [ -z "$F16" ] && F16=0
F32=$(read_val /sys/kernel/mm/transparent_hugepage/hugepages-32kB/stats/swpout_fallback); [ -z "$F32" ] && F32=0
F64=$(read_val /sys/kernel/mm/transparent_hugepage/hugepages-64kB/stats/swpout_fallback); [ -z "$F64" ] && F64=0
ZRA=$(read_val /sys/block/zram0/queue/read_ahead_kb); [ -z "$ZRA" ] && ZRA=0
PC=$(read_val /proc/sys/vm/page-cluster); [ -z "$PC" ] && PC=0

# MEMCOMP 状态与 R8 Folio Batch 统计
MC_PRESENT=false
MC_ALG=""
MC_BATCH="N"
MC_ORIG_MB=0; MC_COMP_MB=0; MC_POOL_MB=0; MC_RATIO=0; MC_POOL_EFF=0
MC_ELIG=0; MC_STARTED=0; MC_ENC=0; MC_COPIED=0; MC_COMMIT=0; MC_FB=0; MC_WALL_NS=0
MC_UFS_ACTIVE=false; MC_UFS_TOT_MB=0; MC_UFS_USED_MB=0; MC_WB_PAYLOADS=0
R10_PRESENT=false; R10_MODE=4; R10_TIER=0; R10_AVAIL_PCT=50
R10_LZ_RAW=0; R10_LZ_XF=0; R10_Z_RAW=0; R10_Z_XF=0; R10_RESCUED=0; R10_SKIP=0
R10_ENC_LZ_NS=0; R10_ENC_Z_NS=0; R10_DEC_LZ_NS=0; R10_DEC_Z_NS=0
C1_PRESENT=false; C1_DF=1; C1_CR=1; C1_G16=1; C1_AVAIL=22; C1_FAST=0
C1_G16_NEW=0; C1_G16_FB=0; C1_G16_BATCH=0; C1_G16_SINGLE=0
C1_RC_4K=0; C1_RC_16K=0; C1_RC_SAVED_MB=0
if [ -r /sys/kernel/mm/memcomp/c1_stats ]; then
  C1_PRESENT=true
  eval "$(awk '
    $1=="direct_fast_enable"    { df=$2+0 }
    $1=="cold_recomp_enable"    { cr=$2+0 }
    $1=="group16_enable"        { g16=$2+0 }
    $1=="recomp_avail_pct"      { av=$2+0 }
    $1=="fast_pages"            { fp=$2+0 }
    $1=="group16_created"       { gn=$2+0 }
    $1=="group16_fallback"      { gf=$2+0 }
    $1=="group16_batch_loads"   { gb=$2+0 }
    $1=="group16_single_loads"  { gs=$2+0 }
    $1=="recomp_upgraded_4k"    { r4=$2+0 }
    $1=="recomp_upgraded_16k"   { r16=$2+0 }
    $1=="recomp_saved_bytes"    { rs=$2+0 }
    END { printf "C1_DF=%d C1_CR=%d C1_G16=%d C1_AVAIL=%d C1_FAST=%.0f C1_G16_NEW=%.0f C1_G16_FB=%.0f C1_G16_BATCH=%.0f C1_G16_SINGLE=%.0f C1_RC_4K=%.0f C1_RC_16K=%.0f C1_RC_SAVED_MB=%.1f\n", df, cr, g16, av, fp, gn, gf, gb, gs, r4, r16, rs/1048576 }
  ' /sys/kernel/mm/memcomp/c1_stats 2>/dev/null)"
fi
if [ -r /sys/module/lz4p_nova/parameters/r10_stats ]; then
  R10_PRESENT=true
  eval "$(awk '
    $1=="mode"                 { m=$2+0 }
    $1=="auto_tier"            { t=$2+0 }
    $1=="avail_pct"            { ap=$2+0 }
    $1=="lz4p_raw_pages"       { lr=$2+0 }
    $1=="lz4p_xform_pages"     { lx=$2+0 }
    $1=="zstd_raw_pages"       { zr=$2+0 }
    $1=="zstd_xform_pages"     { zx=$2+0 }
    $1=="huge_rescued_pages"   { hr=$2+0 }
    $1=="high_entropy_skips"   { hs=$2+0 }
    $1=="enc_lz4p_avg_ns"      { el=$2+0 }
    $1=="enc_zstd_avg_ns"      { ez=$2+0 }
    $1=="dec_lz4p_avg_ns"      { dl=$2+0 }
    $1=="dec_zstd_avg_ns"      { dz=$2+0 }
    END { printf "R10_MODE=%d R10_TIER=%d R10_AVAIL_PCT=%d R10_LZ_RAW=%.0f R10_LZ_XF=%.0f R10_Z_RAW=%.0f R10_Z_XF=%.0f R10_RESCUED=%.0f R10_SKIP=%.0f R10_ENC_LZ_NS=%.0f R10_ENC_Z_NS=%.0f R10_DEC_LZ_NS=%.0f R10_DEC_Z_NS=%.0f\n", m, t, ap, lr, lx, zr, zx, hr, hs, el, ez, dl, dz }
  ' /sys/module/lz4p_nova/parameters/r10_stats 2>/dev/null)"
fi
ZRAM_ACTIVE=false
grep -q '/zram0' /proc/swaps 2>/dev/null && ZRAM_ACTIVE=true
if grep -q '/data/unencrypted/.nihilys_memcomp.swap' /proc/swaps 2>/dev/null; then
  MC_UFS_ACTIVE=true
  eval "$(awk '$1=="/data/unencrypted/.nihilys_memcomp.swap" { printf "MC_UFS_TOT_MB=%.0f MC_UFS_USED_MB=%.1f\n", $3/1024, $4/1024 }' /proc/swaps 2>/dev/null)"
fi
if [ -r /sys/kernel/mm/memcomp/packed_swap_events ]; then
  MC_WB_PAYLOADS=$(awk '{ for (i=1; i<=NF; i++) if ($i=="writeback_payloads") { print $(i+1)+0; exit } }' /sys/kernel/mm/memcomp/packed_swap_events 2>/dev/null)
  [ -z "$MC_WB_PAYLOADS" ] && MC_WB_PAYLOADS=0
fi

if [ -r /sys/kernel/mm/memcomp/compressor ] && [ -r /sys/kernel/mm/memcomp/stat ]; then
  MC_PRESENT=true
  MC_ALG=$(read_val /sys/kernel/mm/memcomp/compressor)
  MC_BATCH=$(read_val /sys/module/lz4p_nova/parameters/memcomp_batch_enabled)
  [ -z "$MC_BATCH" ] && MC_BATCH="N"
  eval "$(awk 'NF>=3 {
    orig=$1+0; comp=$2+0; pool=$3+0;
    printf "MC_ORIG_MB=%.1f MC_COMP_MB=%.1f MC_POOL_MB=%.1f MC_RATIO=%.2f MC_POOL_EFF=%.2f\n",
           orig/1048576, comp/1048576, pool/1048576,
           (comp>0 ? orig/comp : 0), (pool>0 ? orig/pool : 0);
  }' /sys/kernel/mm/memcomp/stat 2>/dev/null)"
  if [ -r /sys/module/lz4p_nova/parameters/memcomp_batch_stats ]; then
    eval "$(awk '
      $1=="eligible_batches"       { el=$2+0 }
      $1=="started_batches"        { st=$2+0 }
      $1=="encoded_pages"          { en=$2+0 }
      $1=="copied_pages"           { cp=$2+0 }
      $1=="committed_copied_pages" { cm=$2+0 }
      $1=="sync_fallback_pages"    { fb=$2+0 }
      $1=="encode_wall_ns"         { wn=$2+0 }
      END { printf "MC_ELIG=%.0f MC_STARTED=%.0f MC_ENC=%.0f MC_COPIED=%.0f MC_COMMIT=%.0f MC_FB=%.0f MC_WALL_NS=%.0f\n", el, st, en, cp, cm, fb, wn }
    ' /sys/module/lz4p_nova/parameters/memcomp_batch_stats 2>/dev/null)"
  fi
fi

MGLRU=$(read_val /sys/kernel/mm/lru_gen/enabled)
TTL=$(read_val /sys/kernel/mm/lru_gen/min_ttl_ms); [ -z "$TTL" ] && TTL=0
VMAB=$(read_val /sys/kernel/mm/vma_readahead_boundary/enabled); [ -z "$VMAB" ] && VMAB=0
SC_EN=$(read_val /sys/kernel/smart_cache/enable | tr -d ' '); [ -z "$SC_EN" ] && SC_EN=-1
SC_MODE=$(stat -c '%a' /sys/kernel/smart_cache/enable 2>/dev/null || echo "")
SC_LOCKED=$([ "$SC_MODE" = "444" ] && echo true || echo false)

SWAP_G=$(read_val /proc/sys/vm/swappiness); [ -z "$SWAP_G" ] && SWAP_G=100
VFS=$(read_val /proc/sys/vm/vfs_cache_pressure); [ -z "$VFS" ] && VFS=100
WSF=$(read_val /proc/sys/vm/watermark_scale_factor); [ -z "$WSF" ] && WSF=37
WBF=$(read_val /proc/sys/vm/watermark_boost_factor); [ -z "$WBF" ] && WBF=0
DWB=$(read_val /proc/sys/vm/dirty_writeback_centisecs); [ -z "$DWB" ] && DWB=1500
STI=$(read_val /proc/sys/vm/stat_interval); [ -z "$STI" ] && STI=10

MC_ROOT=$(read_val /dev/memcg/memory.swappiness); [ -z "$MC_ROOT" ] && MC_ROOT=100
MC_MIMD=$(read_val /dev/memcg/mimd/memory.swappiness); [ -z "$MC_MIMD" ] && MC_MIMD=100
MC_FRZ=$(read_val /dev/memcg/freeze-app/memory.swappiness); [ -z "$MC_FRZ" ] && MC_FRZ=60
MC_CRIT=$(read_val /dev/memcg/mimd/critical0/memory.swappiness); [ -z "$MC_CRIT" ] && MC_CRIT=100
MC_GAME=$(read_val /dev/memcg/game/memory.swappiness); [ -z "$MC_GAME" ] && MC_GAME=100
UID_TOTAL=$(find /dev/memcg/mimd -maxdepth 1 -name 'uid_*' -type d 2>/dev/null | wc -l | tr -d ' ')
UID_SYNC=$(grep -l "^${MC_MIMD}$" /dev/memcg/mimd/uid_*/memory.swappiness 2>/dev/null | wc -l | tr -d ' ')

SDA_SCH=$(read_bracket /sys/block/sda/queue/scheduler)
SDA_SFI=$(read_val /sys/block/sda/queue/sfi_tag_limit)
TCP_CC=$(read_val /proc/sys/net/ipv4/tcp_congestion_control)
QDISC=$(read_val /proc/sys/net/core/default_qdisc)
LSM=$(read_val /sys/kernel/security/lsm)
NM_VER=$(/data/adb/modules/nomount/bin/nm version 2>/dev/null | tr -d '\r\n')
[ -z "$NM_VER" ] && NM_VER="N/A"
KPM_HOST=$(/data/adb/ksu/bin/ksud kpm host 2>/dev/null | tr -d '\r\n')
[ -z "$KPM_HOST" ] && KPM_HOST="none"
KVER=$(cat /proc/version 2>/dev/null | awk '{print $3}')

Z_ORIG_MB=0; Z_COMP_MB=0; Z_POOL_MB=0; Z_DISK_GB=0; Z_RATIO=0; Z_POOL_EFF=0; Z_UTIL=0; Z_SAME=0
ZSTAT=$(cat /sys/block/zram0/mm_stat 2>/dev/null)
DISK_B=$(read_val /sys/block/zram0/disksize); [ -z "$DISK_B" ] && DISK_B=0
eval "$(echo "$ZSTAT" | awk -v disk="$DISK_B" 'NF>=6 {
  orig=$1+0; comp=$2+0; pool=$3+0; same=$6+0;
  printf "Z_ORIG_MB=%.1f Z_COMP_MB=%.1f Z_POOL_MB=%.1f Z_DISK_GB=%.2f Z_RATIO=%.2f Z_POOL_EFF=%.2f Z_UTIL=%.1f Z_SAME=%d\n",
         orig/1048576, comp/1048576, pool/1048576, disk/1073741824,
         (comp>0 ? orig/comp : 0), (pool>0 ? orig/pool : 0),
         (disk>0 ? orig*100.0/disk : 0), same;
}')"

M_TOT=0; M_AVAIL=0; M_ANON=0; M_CACHED=0
eval "$(awk '
  /^MemTotal:/     { mt=$2/1024 }
  /^MemAvailable:/ { ma=$2/1024 }
  /^AnonPages:/    { an=$2/1024 }
  /^Cached:/       { ca=$2/1024 }
  END { printf "M_TOT=%.1f M_AVAIL=%.1f M_ANON=%.1f M_CACHED=%.1f\n", mt, ma, an, ca }
' /proc/meminfo)"

eval "$(awk '
  $1=="pswpin" { pin=$2 }
  $1=="pswpout" { pout=$2 }
  $1=="workingset_refault_anon" { ra=$2 }
  $1=="workingset_refault_file" { rf=$2 }
  $1=="oom_kill" { oom=$2 }
  END { printf "V_PIN=%d V_POUT=%d V_RA=%d V_RF=%d V_OOM=%d\n", pin+0, pout+0, ra+0, rf+0, oom+0 }
' /proc/vmstat)"

CFG_PRESET="aggressive"
CFG_SDA="keep"
CFG_MC_REP="1"
CFG_UFS_SWAP="0"
CFG_UFS_GB="8"
if [ -f "$CFGFILE" ]; then
  while IFS='=' read -r k v; do
    case "$k" in
      PRESET) CFG_PRESET=$(printf '%s' "$v" | tr -cd 'A-Za-z0-9_-') ;;
      SDA_SCHEDULER) CFG_SDA=$(printf '%s' "$v" | tr -cd 'A-Za-z0-9_-') ;;
      MEMCOMP_REPLACE_ZRAM) CFG_MC_REP=$(printf '%s' "$v" | tr -cd '01') ;;
      MEMCOMP_UFS_SWAP) CFG_UFS_SWAP=$(printf '%s' "$v" | tr -cd '01') ;;
      MEMCOMP_UFS_SWAP_GB) CFG_UFS_GB=$(printf '%s' "$v" | tr -cd '0-9') ;;
    esac
  done < "$CFGFILE"
fi
[ -z "$CFG_MC_REP" ] && CFG_MC_REP="1"
[ -z "$CFG_UFS_SWAP" ] && CFG_UFS_SWAP="0"
[ -z "$CFG_UFS_GB" ] && CFG_UFS_GB="8"

BATCH_PAGES=$(awk -v a="$S16" -v b="$S32" -v c="$S64" 'BEGIN { printf "%.0f", a*4 + b*8 + c*16 }')
BATCH_FB=$(( F16 + F32 + F64 ))
MC_NS_PER_PAGE=$(awk -v w="$MC_WALL_NS" -v e="$MC_ENC" 'BEGIN { printf "%.0f", (e>0 ? w/e : 0) }')

cat <<EOF
{
  "kernel": "$(json_esc "$KVER")",
  "preset": "$(json_esc "$CFG_PRESET")",
  "memcomp": {
    "present": $MC_PRESENT,
    "compressor": "$(json_esc "$MC_ALG")",
    "batch_enabled": "$(json_esc "$MC_BATCH")",
    "replace_zram": $CFG_MC_REP,
    "zram_active": $ZRAM_ACTIVE,
    "orig_mb": $MC_ORIG_MB,
    "comp_mb": $MC_COMP_MB,
    "pool_mb": $MC_POOL_MB,
    "ratio": $MC_RATIO,
    "pool_eff": $MC_POOL_EFF,
    "eligible_batches": $MC_ELIG,
    "started_batches": $MC_STARTED,
    "encoded_pages": $MC_ENC,
    "copied_pages": $MC_COPIED,
    "committed_pages": $MC_COMMIT,
    "fallback_pages": $MC_FB,
    "ns_per_page": $MC_NS_PER_PAGE,
    "ufs_swap_cfg": $CFG_UFS_SWAP,
    "ufs_swap_gb": $CFG_UFS_GB,
    "ufs_swap_active": $MC_UFS_ACTIVE,
    "ufs_swap_total_mb": $MC_UFS_TOT_MB,
    "ufs_swap_used_mb": $MC_UFS_USED_MB,
    "wb_payloads": $MC_WB_PAYLOADS,
    "r10_present": $R10_PRESENT,
    "r10_mode": $R10_MODE,
    "r10_tier": $R10_TIER,
    "r10_avail_pct": $R10_AVAIL_PCT,
    "r10_lz_raw": $R10_LZ_RAW,
    "r10_lz_xf": $R10_LZ_XF,
    "r10_z_raw": $R10_Z_RAW,
    "r10_z_xf": $R10_Z_XF,
    "r10_rescued": $R10_RESCUED,
    "r10_skip": $R10_SKIP,
    "r10_enc_lz_ns": $R10_ENC_LZ_NS,
    "r10_enc_z_ns": $R10_ENC_Z_NS,
    "r10_dec_lz_ns": $R10_DEC_LZ_NS,
    "r10_dec_z_ns": $R10_DEC_Z_NS,
    "c1_present": $C1_PRESENT,
    "c1_direct_fast": $C1_DF,
    "c1_cold_recomp": $C1_CR,
    "c1_group16": $C1_G16,
    "c1_avail_pct": $C1_AVAIL,
    "c1_fast_pages": $C1_FAST,
    "c1_g16_created": $C1_G16_NEW,
    "c1_g16_fallback": $C1_G16_FB,
    "c1_g16_batch": $C1_G16_BATCH,
    "c1_g16_single": $C1_G16_SINGLE,
    "c1_rc_4k": $C1_RC_4K,
    "c1_rc_16k": $C1_RC_16K,
    "c1_rc_saved_mb": $C1_RC_SAVED_MB
  },
  "zram": {
    "alg": "$(json_esc "$ALG")",
    "batch_enabled": "$(json_esc "$BATCH")",
    "disk_gb": $Z_DISK_GB,
    "orig_mb": $Z_ORIG_MB,
    "comp_mb": $Z_COMP_MB,
    "pool_mb": $Z_POOL_MB,
    "ratio": $Z_RATIO,
    "pool_eff": $Z_POOL_EFF,
    "util_pct": $Z_UTIL,
    "same_pages": $Z_SAME,
    "read_ahead_kb": $ZRA,
    "page_cluster": $PC
  },
  "mthp": {
    "k16": "$(json_esc "$THP16")",
    "k32": "$(json_esc "$THP32")",
    "k64": "$(json_esc "$THP64")",
    "m2": "$(json_esc "$THP2M")",
    "swpout_16k": $S16,
    "swpout_32k": $S32,
    "swpout_64k": $S64,
    "batch_pages": $BATCH_PAGES,
    "fallback": $BATCH_FB
  },
  "mm": {
    "mglru": "$(json_esc "$MGLRU")",
    "mglru_on": $([ "$MGLRU" != "0x0000" ] && [ -n "$MGLRU" ] && echo true || echo false),
    "smart_cache": $SC_EN,
    "smart_cache_locked": $SC_LOCKED,
    "min_ttl_ms": $TTL,
    "vma_ra_boundary": $VMAB,
    "swappiness": $SWAP_G,
    "vfs_cache_pressure": $VFS,
    "watermark_scale": $WSF,
    "watermark_boost": $WBF,
    "dirty_writeback": $DWB,
    "stat_interval": $STI
  },
  "memcg": {
    "root": $MC_ROOT,
    "mimd": $MC_MIMD,
    "freeze": $MC_FRZ,
    "critical": $MC_CRIT,
    "game": $MC_GAME,
    "uid_sync": $UID_SYNC,
    "uid_total": $UID_TOTAL
  },
  "meminfo": {
    "total_mb": $M_TOT,
    "avail_mb": $M_AVAIL,
    "anon_mb": $M_ANON,
    "cached_mb": $M_CACHED,
    "pswpin": $V_PIN,
    "pswpout": $V_POUT,
    "refault_anon": $V_RA,
    "refault_file": $V_RF,
    "oom_kill": $V_OOM
  },
  "system": {
    "sda_sched": "$(json_esc "$SDA_SCH")",
    "sda_cfg": "$(json_esc "$CFG_SDA")",
    "sfi_tag_limit": "$(json_esc "$SDA_SFI")",
    "tcp_cc": "$(json_esc "$TCP_CC")",
    "qdisc": "$(json_esc "$QDISC")",
    "bbg": $(echo "$LSM" | grep -q baseband_guard && echo true || echo false),
    "nomount": "$(json_esc "$NM_VER")",
    "kpm_host": "$(json_esc "$KPM_HOST")"
  }
}
EOF
