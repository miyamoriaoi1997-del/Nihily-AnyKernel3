/* SPDX-License-Identifier: GPL-2.0-only */
/* Included in lz4p_compress.c after lz4raw_encode_buffer. Callers own
 * one private 8 KiB hash workspace, monotonic epoch_base, L1d-packed
 * 64B-aligned output staging buffer, and resident disjoint page inputs.
 * pages[i].len == PAGE_SIZE signals an incompressible page directly to
 * zram0 without copying 4 KiB literals or re-running single-page codec. */
static void nova_encode_batch(struct nova_batch_page *pages, unsigned int nr,
			      void *workspace, u32 *epoch_base, u8 *out_buf)
{
	unsigned int i;
	size_t buf_off = 0;

	if (!pages || nr > 16)
		return;
	for (i = 0; i < nr; i++) {
		pages[i].dst = NULL;
		pages[i].len = 0;
	}
	if (nr < 2 || !workspace || !epoch_base || !out_buf || !may_use_simd())
		return;
	kernel_neon_begin();
	for (i = 0; i < nr; i++) {
		u8 *dst_slot;
		int len;

		if (!pages[i].src)
			continue;
		dst_slot = out_buf + buf_off;
		len = LZ4P_compress_fast_epoch(pages[i].src, dst_slot,
					       PAGE_SIZE, PAGE_SIZE,
					       workspace, epoch_base, true);
		if (len > 0 && len < PAGE_SIZE) {
			pages[i].dst = dst_slot;
			pages[i].len = (unsigned int)len;
			buf_off += ALIGN((size_t)len, 64U);
		} else {
			pages[i].dst = NULL;
			pages[i].len = PAGE_SIZE;
		}
	}
	kernel_neon_end();
}
