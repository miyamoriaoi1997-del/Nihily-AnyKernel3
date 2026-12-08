#!/usr/bin/env python3
"""将 Nihilys 专属 Banner、anykernel.sh 与最新 WebUI 伴生模块打包并注入 AnyKernel3 目录。"""

import argparse
import hashlib
import os
import zipfile


EXEC_FILES = {
    "customize.sh",
    "apply_tuning.sh",
    "status_json.sh",
    "service.sh",
    "action.sh",
    "uninstall.sh",
}

COMPANION_ZIP_NAME = "nihilys-xiaomi17-dynamic-retention-v2.8.1-webui.zip"


def package_companion_module(src_dir: str, out_zip: str) -> str:
    os.makedirs(os.path.dirname(os.path.abspath(out_zip)), exist_ok=True)
    files = []
    for root, _, names in os.walk(src_dir):
        for n in names:
            full = os.path.join(root, n)
            rel = os.path.relpath(full, src_dir).replace("\\", "/")
            files.append((rel, full))
    files.sort(key=lambda x: x[0])
    if not files:
        raise RuntimeError(f"companion-module 目录为空: {src_dir}")

    with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for rel, full in files:
            raw = open(full, "rb").read().replace(b"\r\n", b"\n")
            if b"\x01" in raw:
                raise RuntimeError(f"检测到异常控制字符 \\x01: {rel}")
            mode = 0o755 if os.path.basename(rel) in EXEC_FILES else 0o644
            zi = zipfile.ZipInfo(rel)
            zi.date_time = (2026, 12, 6, 13, 25, 0)
            zi.external_attr = (0o100000 | mode) << 16
            zf.writestr(zi, raw)

    return hashlib.sha256(open(out_zip, "rb").read()).hexdigest()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", required=True, help="仓库根目录")
    ap.add_argument("--ak3", required=True, help="AnyKernel3 打包目录")
    ap.add_argument("--out-module", required=True, help="独立伴生模块输出路径")
    ap.add_argument("--kernel-ver", default="6.12.120", help="展示用内核版本")
    args = ap.parse_args()

    mod_src = os.path.join(args.repo, "data", "xiaomi17", "companion-module")
    ak3_src = os.path.join(args.repo, "data", "xiaomi17", "ak3")

    # 1. 打包独立伴生模块 ZIP 并同步嵌入 AnyKernel3/companion/
    mod_sha = package_companion_module(mod_src, args.out_module)
    emb_dir = os.path.join(args.ak3, "companion")
    os.makedirs(emb_dir, exist_ok=True)
    emb_zip = os.path.join(emb_dir, COMPANION_ZIP_NAME)
    with open(args.out_module, "rb") as fsrc, open(emb_zip, "wb") as fdst:
        fdst.write(fsrc.read())

    # 2. 注入 Nihilys Banner（按需同步版本号）
    banner_src = os.path.join(ak3_src, "banner")
    banner_data = open(banner_src, "rb").read().replace(b"\r\n", b"\n")
    if args.kernel_ver and args.kernel_ver != "6.12.120":
        banner_data = banner_data.replace(b"6.12.120", args.kernel_ver.encode("utf-8"))
    with open(os.path.join(args.ak3, "banner"), "wb") as f:
        f.write(banner_data)

    # 3. 注入支持自动刷入伴生模块的 anykernel.sh
    aksh_src = os.path.join(ak3_src, "anykernel.sh")
    aksh_data = open(aksh_src, "rb").read().replace(b"\r\n", b"\n")
    if args.kernel_ver and args.kernel_ver != "6.12.120":
        aksh_data = aksh_data.replace(b"6.12.120", args.kernel_ver.encode("utf-8"))
    aksh_dst = os.path.join(args.ak3, "anykernel.sh")
    with open(aksh_dst, "wb") as f:
        f.write(aksh_data)
    try:
        os.chmod(aksh_dst, 0o755)
    except OSError:
        pass

    print(f"[Nihilys AK3] 已注入专属 Banner、anykernel.sh 与内置伴生模块 ({COMPANION_ZIP_NAME})")
    print(f"[Nihilys AK3] companion module SHA256={mod_sha}")


if __name__ == "__main__":
    main()
