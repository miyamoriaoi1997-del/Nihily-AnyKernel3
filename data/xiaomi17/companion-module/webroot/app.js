
(() => {
  let cbSeq = 0;
  let dirty = false;
  let currentPreset = "balanced";
  let autoRefresh = true;
  let timer = null;

  const MOD_PRIMARY = "/data/adb/modules/nihilys_lz4p_retention";
  const MOD_UPDATE = "/data/adb/modules_update/nihilys_lz4p_retention";
  const CFG_DIR = "/data/adb/nihilys_retention";
  const CFG_FILE = `${CFG_DIR}/config.env`;
  const LOG_FILE = `${CFG_DIR}/status.log`;

  const PRESETS = {
    balanced: {
      BATCH_ENABLED: "Y", MEMCOMP_BATCH: "Y", MEMCOMP_REPLACE_ZRAM: 1, MTHP_16K: "always", MTHP_32K: "madvise", MTHP_64K: "always", MTHP_2M: "madvise",
      ZRAM_READ_AHEAD_KB: 0, VM_PAGE_CLUSTER: 0,
      MGLRU_ENABLE: 1, MGLRU_MIN_TTL_MS: 500, VMA_RA_BOUNDARY: 1,
      VM_SWAPPINESS: 160, MEMCG_APP_SWAP: 160, MEMCG_FREEZE_SWAP: 180, MEMCG_CRIT_SWAP: 130, MEMCG_GAME_SWAP: 100,
      VM_VFS_CACHE_PRESSURE: 60, VM_WATERMARK_SCALE: 50, VM_DIRTY_WRITEBACK: 1500, SDA_SCHEDULER: "keep"
    },
    retention: {
      BATCH_ENABLED: "Y", MEMCOMP_BATCH: "Y", MEMCOMP_REPLACE_ZRAM: 1, MTHP_16K: "always", MTHP_32K: "madvise", MTHP_64K: "always", MTHP_2M: "madvise",
      ZRAM_READ_AHEAD_KB: 0, VM_PAGE_CLUSTER: 0,
      MGLRU_ENABLE: 1, MGLRU_MIN_TTL_MS: 100, VMA_RA_BOUNDARY: 1,
      VM_SWAPPINESS: 200, MEMCG_APP_SWAP: 200, MEMCG_FREEZE_SWAP: 200, MEMCG_CRIT_SWAP: 160, MEMCG_GAME_SWAP: 120,
      VM_VFS_CACHE_PRESSURE: 80, VM_WATERMARK_SCALE: 37, VM_DIRTY_WRITEBACK: 1500, SDA_SCHEDULER: "keep"
    },
    gaming: {
      BATCH_ENABLED: "Y", MEMCOMP_BATCH: "Y", MEMCOMP_REPLACE_ZRAM: 1, MTHP_16K: "always", MTHP_32K: "madvise", MTHP_64K: "always", MTHP_2M: "madvise",
      ZRAM_READ_AHEAD_KB: 0, VM_PAGE_CLUSTER: 0,
      MGLRU_ENABLE: 1, MGLRU_MIN_TTL_MS: 500, VMA_RA_BOUNDARY: 1,
      VM_SWAPPINESS: 120, MEMCG_APP_SWAP: 120, MEMCG_FREEZE_SWAP: 160, MEMCG_CRIT_SWAP: 100, MEMCG_GAME_SWAP: 60,
      VM_VFS_CACHE_PRESSURE: 75, VM_WATERMARK_SCALE: 45, VM_DIRTY_WRITEBACK: 1500, SDA_SCHEDULER: "keep"
    },
    stock: {
      BATCH_ENABLED: "Y", MEMCOMP_BATCH: "N", MEMCOMP_REPLACE_ZRAM: 0, MTHP_16K: "never", MTHP_32K: "never", MTHP_64K: "never", MTHP_2M: "inherit",
      ZRAM_READ_AHEAD_KB: 128, VM_PAGE_CLUSTER: 0,
      MGLRU_ENABLE: 0, MGLRU_MIN_TTL_MS: 500, VMA_RA_BOUNDARY: 0,
      VM_SWAPPINESS: 100, MEMCG_APP_SWAP: 100, MEMCG_FREEZE_SWAP: 60, MEMCG_CRIT_SWAP: 100, MEMCG_GAME_SWAP: 100,
      VM_VFS_CACHE_PRESSURE: 100, VM_WATERMARK_SCALE: 37, VM_DIRTY_WRITEBACK: 500, SDA_SCHEDULER: "cpq"
    }
  };

  function exec(cmd) {
    return new Promise((resolve) => {
      const cb = `_nihilys_cb_${Date.now()}_${cbSeq++}`;
      const done = () => { try { delete window[cb]; } catch {} };
      window[cb] = (errno, stdout, stderr) => {
        done();
        resolve({ errno, stdout: stdout || "", stderr: stderr || "" });
      };
      try {
        if (typeof ksu !== "undefined" && ksu.exec) {
          ksu.exec(cmd, "{}", cb);
        } else {
          done();
          resolve({ errno: 1, stdout: "", stderr: "请在 SukiSU-Nova / KernelSU WebUI 中打开" });
        }
      } catch (e) {
        done();
        resolve({ errno: 1, stdout: "", stderr: String(e) });
      }
    });
  }

  function toast(msg) {
    if (typeof ksu !== "undefined" && ksu.toast) {
      try { ksu.toast(msg); } catch {}
    }
  }

  const $ = (id) => document.getElementById(id);

  function setDirty(flag, msg) {
    dirty = flag;
    const el = $("dock-status");
    el.className = flag ? "dock-text dirty" : "dock-text";
    el.textContent = msg || (flag ? "有未保存的参数修改" : "所有参数已与内核同步");
  }

  function highlightPreset(name) {
    currentPreset = name;
    document.querySelectorAll(".preset-btn").forEach((btn) => {
      btn.classList.toggle("active", btn.dataset.preset === name);
    });
  }

  function syncRangeLabels() {
    $("val-ttl").textContent = `${$("cfg-ttl").value} ms`;
    $("val-swap").textContent = $("cfg-swap").value;
    $("val-mc-app").textContent = $("cfg-mc-app").value;
    $("val-mc-frz").textContent = $("cfg-mc-frz").value;
    $("val-mc-crit").textContent = $("cfg-mc-crit").value;
    $("val-mc-game").textContent = $("cfg-mc-game").value;
    $("val-vfs").textContent = $("cfg-vfs").value;
    $("val-wsf").textContent = $("cfg-wsf").value;
  }

  function fillFormFromPreset(p, name) {
    $("cfg-batch").checked = p.BATCH_ENABLED === "Y";
    $("cfg-mc-batch").checked = (p.MEMCOMP_BATCH || "Y") === "Y";
    $("cfg-mc-replace").checked = Number(p.MEMCOMP_REPLACE_ZRAM ?? 1) === 1;
    $("cfg-mthp16").value = p.MTHP_16K;
    $("cfg-mthp32").value = p.MTHP_32K;
    $("cfg-mthp64").value = p.MTHP_64K;
    $("cfg-mthp2m").value = p.MTHP_2M;
    $("cfg-zra").value = String(p.ZRAM_READ_AHEAD_KB);
    $("cfg-pc").value = String(p.VM_PAGE_CLUSTER);
    $("cfg-mglru").checked = Number(p.MGLRU_ENABLE) === 1;
    $("cfg-ttl").value = String(p.MGLRU_MIN_TTL_MS);
    $("cfg-vma").checked = Number(p.VMA_RA_BOUNDARY) === 1;
    $("cfg-swap").value = String(p.VM_SWAPPINESS);
    $("cfg-mc-app").value = String(p.MEMCG_APP_SWAP);
    $("cfg-mc-frz").value = String(p.MEMCG_FREEZE_SWAP);
    $("cfg-mc-crit").value = String(p.MEMCG_CRIT_SWAP);
    $("cfg-mc-game").value = String(p.MEMCG_GAME_SWAP);
    $("cfg-vfs").value = String(p.VM_VFS_CACHE_PRESSURE);
    $("cfg-wsf").value = String(p.VM_WATERMARK_SCALE);
    $("cfg-dwb").value = String(p.VM_DIRTY_WRITEBACK);
    $("cfg-sda").value = p.SDA_SCHEDULER;
    syncRangeLabels();
    highlightPreset(name);
  }

  function renderTelemetry(d, updateControls) {
    const mc = d.memcomp || { present: false };
    $("kernel-ver").textContent = `内核 ${d.kernel || "--"}`;
    $("brand-badge").textContent = mc.c1_present ? "R11·C1" : (mc.r10_present ? "R10·MC" : (mc.present ? "R9·MC" : "R8"));
    $("row-mc-batch").style.display = mc.present ? "" : "none";
    $("row-r10-mode").style.display = mc.r10_present ? "" : "none";
    $("row-c1-profile").style.display = mc.c1_present ? "" : "none";
    $("row-mc-replace").style.display = mc.present ? "" : "none";
    $("row-mc-ufs").style.display = mc.present ? "" : "none";
    $("row-mc-ufs-size").style.display = mc.present ? "" : "none";
    if (mc.c1_present) {
      $("c1-live-desc").textContent =
        `快路径驻留:${mc.c1_fast_pages}页 · 16K单对象:${mc.c1_g16_created}(整块换回${mc.c1_g16_batch}/单页${mc.c1_g16_single}) · 省电冷重压:4K=${mc.c1_rc_4k} / 16K=${mc.c1_rc_16k} (净省${mc.c1_rc_saved_mb}MB · 水位<${mc.c1_avail_pct}%唤醒)`;
    }
    if (mc.r10_present) {
      const tierNames = ["轻载极速", "中载双模", "高压极限"];
      const tName = tierNames[mc.r10_tier] || "自动";
      const totP = (mc.r10_lz_raw || 0) + (mc.r10_lz_xf || 0) + (mc.r10_z_raw || 0) + (mc.r10_z_xf || 0);
      const zPct = totP > 0 ? (((mc.r10_z_raw + mc.r10_z_xf) * 100.0) / totP).toFixed(1) : "0.0";
      const xfPct = totP > 0 ? (((mc.r10_lz_xf + mc.r10_z_xf) * 100.0) / totP).toFixed(1) : "0.0";
      const encLz = ((mc.r10_enc_lz_ns || 0) / 1000.0).toFixed(1);
      const encZ = ((mc.r10_enc_z_ns || 0) / 1000.0).toFixed(1);
      const decLz = ((mc.r10_dec_lz_ns || 0) / 1000.0).toFixed(1);
      const decZ = ((mc.r10_dec_z_ns || 0) / 1000.0).toFixed(1);
      $("r10-live-desc").textContent =
        `自动挡位:${tName}(可用${mc.r10_avail_pct}%) · ZSTD占比:${zPct}% · 预变换:${xfPct}% · 救回大页:${mc.r10_rescued} · 实测编/解 LZ4P ${encLz}/${decLz}µs · ZSTD ${encZ}/${decZ}µs`;
    }
    if (mc.present) {
      $("ufs-swap-desc").textContent = mc.ufs_swap_active
        ? `已挂载 ${mc.ufs_swap_total_mb} MB · 已落盘 ${mc.ufs_swap_used_mb.toFixed(1)} MB · 回写块 ${mc.wb_payloads}`
        : "默认关闭（纯内存零闪存损耗）；开启后将极冷压缩块打包落盘到 UFS 提升极限保活";
    }

    if (mc.present) {
      $("hero-backend-label").textContent = mc.zram_active ? "MEMCOMP (⚠ zram0 仍活跃)" : "MEMCOMP 内存压缩池 (zram0 已取代)";
      $("zram-alg").textContent = `${mc.compressor || "lz4p"}`;
      $("zram-orig").textContent = mc.orig_mb.toFixed(1);
      $("hero-unit").innerHTML = `MB 逻辑 (压缩后 ${mc.comp_mb.toFixed(1)} MB)`;
      $("zram-ratio").textContent = `${mc.ratio.toFixed(2)}x`;
      const memPct = d.meminfo.total_mb > 0 ? (mc.pool_mb * 100.0 / d.meminfo.total_mb) : 0;
      $("zram-bar").style.width = `${Math.min(100, Math.max(2, memPct * 2.5))}%`;
      $("zram-pool").textContent = `${mc.pool_mb.toFixed(1)} MB`;
      $("hero-mid-lbl").textContent = "池实效比";
      $("zram-util").textContent = `${mc.pool_eff.toFixed(2)}x`;
      $("batch-title").textContent = "R8 Folio 批处理提交";
      $("batch-pages").textContent = `${mc.committed_pages} 页`;
      $("batch-detail").textContent = `批次:${mc.started_batches}/${mc.eligible_batches} · 编码:${mc.encoded_pages} · ${mc.ns_per_page}ns/页`;
    } else {
      $("hero-backend-label").textContent = "ZRAM 实时利用率";
      $("zram-alg").textContent = d.zram.alg || "--";
      $("zram-orig").textContent = d.zram.orig_mb.toFixed(1);
      $("hero-unit").innerHTML = `MB / <span id="zram-disk">${d.zram.disk_gb.toFixed(0)}</span> GiB`;
      $("zram-ratio").textContent = `${d.zram.ratio.toFixed(2)}x`;
      $("zram-bar").style.width = `${Math.min(100, Math.max(1.5, d.zram.util_pct))}%`;
      $("zram-pool").textContent = `${d.zram.pool_mb.toFixed(1)} MB`;
      $("hero-mid-lbl").textContent = "利用率";
      $("zram-util").textContent = `${d.zram.util_pct.toFixed(1)}%`;
      $("batch-title").textContent = "NEON 批量换出";
      $("batch-pages").textContent = `${d.mthp.batch_pages} 页`;
      $("batch-detail").textContent = `16K:${d.mthp.swpout_16k} · 32K:${d.mthp.swpout_32k} · 64K:${d.mthp.swpout_64k} (回退:${d.mthp.fallback})`;
    }
    $("mem-avail").textContent = `${(d.meminfo.avail_mb / 1024).toFixed(2)} GB`;
    const scTag = d.mm.smart_cache === 0
      ? (d.mm.smart_cache_locked ? "smart_cache:0(已锁)" : "smart_cache:0")
      : `smart_cache:${d.mm.smart_cache}(原厂)`;
    $("mglru-state").textContent = d.mm.mglru_on ? `MGLRU ${d.mm.mglru}` : `传统 LRU (原厂)`;
    $("vma-state").textContent = `${scTag} · VMA:${d.mm.vma_ra_boundary ? "开" : "关"}`;
    $("memcg-sync").textContent = `${d.memcg.uid_sync}/${d.memcg.uid_total} 组`;
    $("memcg-detail").textContent = `app:${d.memcg.mimd} · 冻结:${d.memcg.freeze} · 游戏:${d.memcg.game}`;
    $("mem-anon").textContent = `${(d.meminfo.anon_mb / 1024).toFixed(2)} GB`;
    $("mem-cached").textContent = `缓存 ${(d.meminfo.cached_mb / 1024).toFixed(2)} GB · OOM ${d.meminfo.oom_kill}`;

    const setChip = (id, text, cls) => {
      const el = $(id);
      el.textContent = text;
      el.className = `chip ${cls}`;
    };
    if (mc.present) {
      setChip("chip-batch", `MC FolioBatch ${mc.batch_enabled}`, mc.batch_enabled === "Y" ? "ok" : "warn");
    } else {
      setChip("chip-batch", `LZ4P Batch ${d.zram.batch_enabled}`, d.zram.batch_enabled === "Y" ? "ok" : "warn");
    }
    setChip("chip-sfi", `sda:${d.system.sda_sched} SFI=${d.system.sfi_tag_limit}`, d.system.sfi_tag_limit === "1" ? "ok" : "");
    setChip("chip-net", `${d.system.tcp_cc}/${d.system.qdisc}`, d.system.tcp_cc === "bbr" ? "ok" : "");
    setChip("chip-bbg", d.system.bbg ? "BBG 已激活" : "BBG 未开", d.system.bbg ? "ok" : "warn");
    setChip("chip-nm", `NoMount v${d.system.nomount}`, d.system.nomount !== "N/A" ? "ok" : "");
    setChip("chip-kpm", d.system.kpm_host === "none" ? "KPM 未驻留" : `KPM ${d.system.kpm_host}`, d.system.kpm_host === "none" ? "warn" : "ok");

    if (updateControls && !dirty) {
      $("cfg-batch").checked = d.zram.batch_enabled === "Y";
      if (mc.present) {
        $("cfg-mc-batch").checked = mc.batch_enabled === "Y";
        $("cfg-mc-replace").checked = Number(mc.replace_zram) === 1;
        if (mc.r10_present) {
          $("cfg-r10-mode").value = String(mc.r10_mode ?? 4);
        }
        if (mc.c1_present) {
          const prof = (!mc.c1_direct_fast && !mc.c1_cold_recomp && !mc.c1_group16)
            ? "r101" : (mc.c1_group16 ? "c1" : "tier_b");
          $("cfg-c1-profile").value = prof;
        }
        $("cfg-mc-ufs").checked = Number(mc.ufs_swap_cfg || 0) === 1;
        const ufsGb = Math.max(1, Math.min(64, parseInt(mc.ufs_swap_gb, 10) || 8));
        $("cfg-mc-ufs-gb").value = String(ufsGb);
      }
      if (["always", "madvise", "inherit", "never"].includes(d.mthp.k16)) $("cfg-mthp16").value = d.mthp.k16;
      if (["always", "madvise", "inherit", "never"].includes(d.mthp.k32)) $("cfg-mthp32").value = d.mthp.k32;
      if (["always", "madvise", "inherit", "never"].includes(d.mthp.k64)) $("cfg-mthp64").value = d.mthp.k64;
      if (["always", "madvise", "inherit", "never"].includes(d.mthp.m2)) $("cfg-mthp2m").value = d.mthp.m2;
      $("cfg-zra").value = String(d.zram.read_ahead_kb);
      $("cfg-pc").value = String(d.zram.page_cluster);
      $("cfg-mglru").checked = !!d.mm.mglru_on;
      $("cfg-ttl").value = String(d.mm.min_ttl_ms);
      $("cfg-vma").checked = Number(d.mm.vma_ra_boundary) === 1;
      $("cfg-swap").value = String(d.mm.swappiness);
      $("cfg-mc-app").value = String(d.memcg.mimd);
      $("cfg-mc-frz").value = String(d.memcg.freeze);
      $("cfg-mc-crit").value = String(d.memcg.critical);
      $("cfg-mc-game").value = String(d.memcg.game);
      $("cfg-vfs").value = String(d.mm.vfs_cache_pressure);
      $("cfg-wsf").value = String(d.mm.watermark_scale);
      $("cfg-dwb").value = String(d.mm.dirty_writeback);
      $("cfg-sda").value = d.system.sda_cfg || "keep";
      syncRangeLabels();
      highlightPreset(d.preset || "custom");
    }
  }

  function resolveScript(name) {
    return `{ [ -f "${MOD_PRIMARY}/${name}" ] && sh "${MOD_PRIMARY}/${name}" || sh "${MOD_UPDATE}/${name}"; }`;
  }

  async function refresh(updateControls = false) {
    const res = await exec(resolveScript("status_json.sh"));
    if (res.errno !== 0 || !res.stdout.trim()) {
      $("kernel-ver").textContent = res.stderr || "读取状态失败";
      return;
    }
    try {
      const data = JSON.parse(res.stdout);
      renderTelemetry(data, updateControls);
    } catch (e) {
      $("kernel-ver").textContent = `JSON 解析失败: ${e.message}`;
    }
  }

  async function saveAndApply() {
    const btn = $("btn-apply");
    btn.disabled = true;
    btn.textContent = "应用中…";

    const lines = [
      `PRESET=${currentPreset}`,
      `BATCH_ENABLED=${$("cfg-batch").checked ? "Y" : "N"}`,
      `MEMCOMP_BATCH=${$("cfg-mc-batch").checked ? "Y" : "N"}`,
      `MEMCOMP_REPLACE_ZRAM=${$("cfg-mc-replace").checked ? "1" : "0"}`,
      `R10_CODEC_MODE=${$("cfg-r10-mode").value}`,
      `R11_C1_PROFILE=${$("cfg-c1-profile").value}`,
      `MEMCOMP_UFS_SWAP=${$("cfg-mc-ufs").checked ? "1" : "0"}`,
      `MEMCOMP_UFS_SWAP_GB=${Math.max(1, Math.min(64, parseInt($("cfg-mc-ufs-gb").value, 10) || 8))}`,
      `MTHP_16K=${$("cfg-mthp16").value}`,
      `MTHP_32K=${$("cfg-mthp32").value}`,
      `MTHP_64K=${$("cfg-mthp64").value}`,
      `MTHP_2M=${$("cfg-mthp2m").value}`,
      `ZRAM_READ_AHEAD_KB=${$("cfg-zra").value}`,
      `VM_PAGE_CLUSTER=${$("cfg-pc").value}`,
      `MGLRU_ENABLE=${$("cfg-mglru").checked ? "1" : "0"}`,
      `MGLRU_MIN_TTL_MS=${$("cfg-ttl").value}`,
      `VMA_RA_BOUNDARY=${$("cfg-vma").checked ? "1" : "0"}`,
      `VM_SWAPPINESS=${$("cfg-swap").value}`,
      `MEMCG_APP_SWAP=${$("cfg-mc-app").value}`,
      `MEMCG_FREEZE_SWAP=${$("cfg-mc-frz").value}`,
      `MEMCG_CRIT_SWAP=${$("cfg-mc-crit").value}`,
      `MEMCG_GAME_SWAP=${$("cfg-mc-game").value}`,
      `VM_VFS_CACHE_PRESSURE=${$("cfg-vfs").value}`,
      `VM_WATERMARK_SCALE=${$("cfg-wsf").value}`,
      `VM_WATERMARK_BOOST=0`,
      `VM_DIRTY_WRITEBACK=${$("cfg-dwb").value}`,
      `VM_STAT_INTERVAL=10`,
      `SDA_SCHEDULER=${$("cfg-sda").value}`
    ].join("\n");

    const cmd = `mkdir -p "${CFG_DIR}" && cat > "${CFG_FILE}" <<'EOF'\n${lines}\nEOF\n${resolveScript("apply_tuning.sh")} && ${resolveScript("status_json.sh")}`;
    const res = await exec(cmd);
    btn.disabled = false;
    btn.textContent = "保存并立即生效";

    if (res.errno === 0 && res.stdout.trim()) {
      try {
        const data = JSON.parse(res.stdout);
        setDirty(false, "✅ 已保存并实时生效（重启自动保留）");
        renderTelemetry(data, true);
        toast("Nihilys 调优参数已保存并生效");
      } catch {
        setDirty(false, "✅ 已生效");
        refresh(true);
      }
    } else {
      setDirty(true, `写入失败: ${res.stderr || res.errno}`);
      toast("应用失败，请检查日志");
    }
  }

  // 绑定交互事件
  document.querySelectorAll(".preset-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      const name = btn.dataset.preset;
      if (PRESETS[name]) {
        fillFormFromPreset(PRESETS[name], name);
        setDirty(true, `已载入「${btn.querySelector("strong").textContent}」预设，点右侧按钮生效`);
      }
    });
  });

  document.querySelectorAll("input, select").forEach((el) => {
    el.addEventListener("input", () => {
      syncRangeLabels();
      highlightPreset("custom");
      setDirty(true);
    });
    el.addEventListener("change", () => {
      syncRangeLabels();
      highlightPreset("custom");
      setDirty(true);
    });
  });

  $("btn-apply").addEventListener("click", saveAndApply);
  $("btn-refresh").addEventListener("click", () => refresh(false));
  $("btn-auto").addEventListener("click", () => {
    autoRefresh = !autoRefresh;
    $("btn-auto").classList.toggle("active", autoRefresh);
    toast(autoRefresh ? "已开启 3 秒自动刷新" : "已暂停自动刷新");
  });

  $("btn-reset").addEventListener("click", () => {
    fillFormFromPreset(PRESETS.balanced, "balanced");
    saveAndApply();
  });

  $("btn-log").addEventListener("click", async () => {
    $("log-modal").classList.remove("hidden");
    $("log-content").textContent = "读取中…";
    const r = await exec(`tail -n 80 "${LOG_FILE}" 2>/dev/null || echo "暂无日志"`);
    $("log-content").textContent = r.stdout || r.stderr || "暂无日志";
  });
  $("btn-close-log").addEventListener("click", () => $("log-modal").classList.add("hidden"));
  $("log-modal").addEventListener("click", (e) => {
    if (e.target === $("log-modal")) $("log-modal").classList.add("hidden");
  });

  // 初始化
  syncRangeLabels();
  refresh(true);
  timer = setInterval(() => { if (autoRefresh) refresh(false); }, 3000);
})();
