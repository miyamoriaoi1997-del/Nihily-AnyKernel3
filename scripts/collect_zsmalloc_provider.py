"""Bind a modular zsmalloc KMI provider to the same build's vmlinux Image."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

NAMES = set('zs_compact zs_create_pool zs_destroy_pool zs_free zs_get_total_pages zs_huge_class_size zs_lookup_class_index zs_malloc zs_map_object zs_pool_stats zs_unmap_object'.split())

def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()

def exports(path):
    return [line.split() for line in path.read_text().splitlines() if len(line.split()) >= 4 and line.split()[1] in NAMES]

def collect(kernel, destination):
    product = kernel/'bazel-bin/common/kernel_aarch64'
    image_hash = digest(product/'Image')
    if exports(product/'vmlinux.symvers'):
        raise ValueError('unexpected public zsmalloc export in vmlinux')
    matches = {}
    for root in (kernel/'out/cache').glob('*/common'):
        if (root/'arch/arm64/boot/Image').is_file() and digest(root/'arch/arm64/boot/Image') == image_hash and (root/'mm/zsmalloc.ko').is_file() and (root/'Module.symvers').is_file():
            matches.setdefault(root.resolve(), (digest(root/'mm/zsmalloc.ko'), digest(root/'Module.symvers')))
    if len(set(matches.values())) != 1:
        raise ValueError(f'no unique Image-matched module and Module.symvers pair: {matches}')
    source = min(matches)
    rows = exports(source/'Module.symvers')
    if len(rows) != len(NAMES) or {row[1] for row in rows} != NAMES or any(row[2] != 'mm/zsmalloc' for row in rows):
        raise ValueError(f'wrong KMI providers: {rows}')
    mod = source/'mm/zsmalloc.ko'
    symbols = subprocess.check_output(['readelf','--wide','--symbols',str(mod)],text=True)
    # ELF also names the section symbols __ksymtab_gpl and __ksymtab_strings.
    names = set()
    for line in symbols.splitlines():
        fields = line.split()
        if len(fields) == 8 and fields[3] != 'SECTION' and fields[7].startswith('__ksymtab_'):
            names.add(fields[7][10:])
    if names != NAMES:
        raise ValueError(f'module export table mismatch: {names}')
    destination.mkdir(parents=True,exist_ok=True)
    shutil.copy2(mod,destination/'zsmalloc.ko')
    shutil.copy2(source/'Module.symvers',destination/'Module.symvers')
    (destination/'module-elf-symbols.txt').write_text(symbols)
    report = {'image_sha256':image_hash,'module_sha256':digest(mod),'module_symvers_sha256':digest(source/'Module.symvers'),'vmlinux_export_count':0,'module_exports':sorted(rows,key=lambda row:row[1]),'source_cache':str(source)}
    (destination/'provider.json').write_text(json.dumps(report,indent=2)+'\n')

if __name__ == '__main__':
    collect(Path(sys.argv[1]),Path(sys.argv[2]))
