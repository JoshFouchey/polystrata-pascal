#!/usr/bin/env python3
"""Make the reference GGUF optional in the NariQ dense extractors.

nariq_extract_dense*.cu take <nariq.gguf> <ref_q6k.gguf> <out.gguf>. The reference is used ONLY to print
cosine-similarity checks; the output is built from the NariQ GGUF alone. After this patch, passing "-" as the
reference skips those checks, so no 30 GB Q6_K download is needed.

Usage: python3 extractor_ref_optional.py nariq_extract_dense.cu nariq_extract_dense_iq4nl.cu
Fails loudly if any expected source line is missing (i.e. upstream changed), so the build stops instead of
silently producing an unpatched tool.
"""
import re
import sys

EDITS = [
    # 1. "-" means: no reference file.
    ('    if (!ref.open(argv[2])) {',
     '    const bool have_ref = std::string(argv[2]) != "-";\n    if (have_ref && !ref.open(argv[2])) {', 1),
    # 2. The three expert-tensor spot checks.
    ('        check_exp("', '        if (have_ref) check_exp("', 3),
    # 3. The per-tensor dense checks.
    ('            if (std::find(check_names.begin(), check_names.end(), o.name) != check_names.end()) {',
     '            if (have_ref && std::find(check_names.begin(), check_names.end(), o.name) != check_names.end()) {', 1),
]
# 4. The output-head check: the "{" on the line after this comment becomes "if (have_ref) {".
HEAD_RE = re.compile(r'(// Verify first 2000 rows of output\.weight against Q6_K reference!\n(\s*))\{')

for path in sys.argv[1:]:
    src = open(path, encoding="utf-8").read()
    for old, new, count in EDITS:
        found = src.count(old)
        if found != count:
            sys.exit(f"{path}: expected {count} x {old!r}, found {found}")
        src = src.replace(old, new)
    src, n = HEAD_RE.subn(r'\1if (have_ref) {', src)
    if n != 1:
        sys.exit(f"{path}: expected 1 output.weight check block, found {n}")
    if "#include <string>" not in src:
        sys.exit(f"{path}: missing #include <string>")
    open(path, "w", encoding="utf-8").write(src)
    print(f"patched {path}")
