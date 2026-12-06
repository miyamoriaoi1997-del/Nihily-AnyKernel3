"""Local module-link experiment: use only modpost-observed Rust provider definitions."""
import pathlib
import sys

base, candidate = map(pathlib.Path, sys.argv[1:])
original = [row.split('\t') for row in base.read_text().splitlines()]
fresh = [row.split('\t') for row in candidate.read_text().splitlines()]
assert original and fresh
assert all(len(row) >= 4 for row in original + fresh)
fresh = [row for row in fresh if row[1].startswith('_R') and row[2] == 'vmlinux']
assert len(fresh) > 30 and all(int(row[0], 16) for row in fresh)
kept = [row for row in original if not row[1].startswith('_R')]
with base.open('w') as out:
    for row in kept + fresh:
        out.write('\t'.join(row)+'\n')
print('Local modpost Rust lines:',len(fresh),'base non-Rust lines:',len(kept))
