"""Overlay the original kernel Rust crate and add the newer Binder APIs at source."""
import pathlib
import shutil
import subprocess
import sys

src, legacy = map(pathlib.Path, sys.argv[1:])
crate = src/'rust/kernel'
old = legacy/'rust/kernel'
current = src.parent/'current-kernel-rust'
shutil.copytree(crate, current)
for path in old.rglob('*'):
    if path.is_file():
        shutil.copyfile(path, crate/path.relative_to(old))
# Keep the actual new implementations and supporting FFI headers from 120.
for f in ('impl_flags.rs', 'ratelimit.rs', 'prelude.rs'):
    shutil.copyfile(current/f,crate/f)
lib = crate/'lib.rs'
s = lib.read_text()
for module in ('impl_flags','ratelimit'):
    assert 'mod '+module+';' not in s
    s = s.replace('pub mod prelude;', 'pub mod '+module+';\npub mod prelude;')
lib.write_text(s)
