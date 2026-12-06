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
for f in ('impl_flags.rs', 'ratelimit.rs', 'prelude.rs', 'task.rs', 'types.rs'):
    shutil.copyfile(current/f,crate/f)
# The 120 rate limiter needs the const raw spinlock initializer. Keep the
# original implementation (including arch/config layout) intact.
spin = 'sync/lock/spinlock.rs'
sp = (current/spin).read_text()
idx = sp.index('pub const fn raw_spin_lock_unlocked') if 'pub const fn raw_spin_lock_unlocked' in sp else sp.index('fn raw_spin_lock_unlocked')
start = sp.rfind('\n',0,idx) + 1
while start and sp[sp.rfind('\n',0,start-1)+1:start].strip().startswith(('///','#[', '//')):
    start = sp.rfind('\n',0,start-1)+1
end = sp.index('\n}',idx)+2
with (crate/spin).open('a') as dest: dest.write('\n'+sp[start:end].replace("name: &'static CStr", "name: &'static crate::str::CStr")+'\n')
lib = crate/'lib.rs'
s = lib.read_text()
for module in ('impl_flags','ratelimit'):
    assert 'mod '+module+';' not in s
    s = s.replace('pub mod prelude;', 'pub mod '+module+';\npub mod prelude;')
lib.write_text(s)
