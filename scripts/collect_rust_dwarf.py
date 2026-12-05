"""Collect only the Rust DWARF inputs for four Nemo binder imports after Kleaf finishes."""
from pathlib import Path
import argparse
import hashlib
import json
import re
import shutil
import subprocess

SYMBOLS = {
    'page-nid': '_RNvMs0_NtCsdfZWD8DztAw_6kernel4pageNtB5_4Page3nid',
    'page-read_raw': '_RNvMs0_NtCsdfZWD8DztAw_6kernel4pageNtB5_4Page8read_raw',
    'task-policy': '_RNvMs1_NtCsdfZWD8DztAw_6kernel4taskNtB5_4Task6policy',
    'task-current': '_RNvMs1_NtCsdfZWD8DztAw_6kernel4taskNtB5_4Task7current',
}
FILES = ('rust/kernel.o', 'rust/.kernel.o.cmd', 'rust/bindings/bindings_generated.rs',
         'scripts/gendwarfksyms/gendwarfksyms')

def sha(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()

def collect(kernel, dest, report):
    product = kernel/'bazel-bin/common/kernel_aarch64'
    image_hash = sha(product/'Image')
    symvers_hash = sha(product/'vmlinux.symvers')
    exports = {cols[1]:cols[0].lower() for line in (product/'vmlinux.symvers').read_text().splitlines()
               if len(cols := line.split()) >= 4 and cols[2] == 'vmlinux' and cols[1] in SYMBOLS.values()}
    if set(exports) != set(SYMBOLS.values()):
        raise ValueError('Missing required Rust exports in product vmlinux.symvers')
    report.update(image_sha256=image_hash, symvers_sha256=symvers_hash, exports=exports, cache_candidates=[])
    matches = []
    for root in sorted((kernel/'out/cache').glob('*/common')):
        image = root/'arch/arm64/boot/Image'
        same_image = image.is_file() and sha(image) == image_hash
        missing = [name for name in FILES if not (root/name).is_file()]
        report['cache_candidates'].append({'root':str(root),'image_matches':same_image,'missing':missing})
        if same_image and not missing:
            matches.append(root)
    if not matches:
        raise ValueError('No complete Image-matched Kbuild tree')
    # last_build can point at the same tree through a second path. Separate
    # physical copies are interchangeable only if all four retained inputs agree.
    sources = {}
    for candidate in matches:
        sources.setdefault(candidate.resolve(strict=True), []).append(str(candidate))
    fingerprints = {}
    for source, aliases in sources.items():
        digests = {name: sha(source/name) for name in FILES}
        report.setdefault('matched_inputs', []).append({
            'resolved': str(source), 'aliases': aliases, 'sha256': digests,
        })
        fingerprints.setdefault(tuple(digests.values()), []).append(source)
    if len(fingerprints) != 1:
        raise ValueError('Conflicting retained inputs in Image-matched Kbuild trees')
    root = min(next(iter(fingerprints.values())))
    report['source_root'] = str(root)
    report['inputs'] = {}
    for name in FILES:
        source = root/name
        # upload-artifact excludes dotfiles, so archive the command under a visible name.
        target = dest/('rust/kernel.o.cmd' if name == 'rust/.kernel.o.cmd' else name)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)
        report['inputs'][name] = sha(target)
    command = (dest/'rust/kernel.o.cmd').read_text()
    report['replay'] = {}
    for label,symbol in SYMBOLS.items():
        expected = exports[symbol]
        found = re.findall(r'^#SYMVER\s+' + re.escape(symbol) + r'\s+(0x[0-9a-fA-F]+)\s*$', command, re.M)
        if [x.lower() for x in found] != [expected]:
            raise ValueError(f'{label}: saved Kbuild CRC does not match the product export: {found}, {expected}')
        output = dest/(label+'.symtypes')
        args = [str(root/FILES[3]), '--stable', '--symtypes', str(output), str(root/FILES[0])]
        result = subprocess.run(args, input=symbol+'\n', capture_output=True, text=True, timeout=300)
        emitted = re.findall(r'^#SYMVER\s+(\S+)\s+(0x[0-9a-fA-F]+)\s*$', result.stdout, re.M)
        report['replay'][label] = {'symbol':symbol,'args':args,'exit':result.returncode,'emitted':emitted,'expected':expected,'stderr_tail':result.stderr[-1500:]}
        if result.returncode or [(s,c.lower()) for s,c in emitted] != [(symbol,expected)]:
            raise ValueError(f'{label}: stable replay did not reproduce the recorded CRC')
        if not output.is_file() or not any(line.startswith(symbol+' ') for line in output.read_text().splitlines()):
            raise ValueError(f'{label}: missing requested symbol in generated symtypes')
        report['replay'][label]['symtypes_sha256'] = sha(output)

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('kernel', type=Path)
    parser.add_argument('dest', type=Path)
    args = parser.parse_args()
    dest = args.dest.resolve()
    dest.mkdir(parents=True, exist_ok=False)
    report = {'status':'incomplete'}
    try:
        collect(args.kernel.resolve(), dest, report)
        report['status'] = 'verified'
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        report['error'] = str(exc)
    (dest/'report.json').write_text(json.dumps(report, indent=2)+'\n')
    print(report.get('error', report['status']))
    raise SystemExit(int(report['status'] != 'verified'))
