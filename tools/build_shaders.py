"""Compiles the readable shader files (.hlsl) to what Windows loads (.cso), with Windows' own d3dcompiler_47.dll.
Run after any change to a .hlsl file:  python build_shaders.py <folder>"""
import ctypes as C, sys
from pathlib import Path
dll = C.WinDLL("d3dcompiler_47.dll")
def text(blob, take=None):
    vt = C.cast(blob, C.POINTER(C.POINTER(C.c_void_p))).contents
    ptr = C.WINFUNCTYPE(C.c_void_p, C.c_void_p)(vt[3])(blob); n = C.WINFUNCTYPE(C.c_size_t, C.c_void_p)(vt[4])(blob)
    return C.string_at(ptr, n)
def build(source: bytes, name: str) -> bytes:
    code, err = C.c_void_p(), C.c_void_p()
    hr = dll.D3DCompile(source, C.c_size_t(len(source)), name.encode(), None, None, b"main", b"ps_3_0", 1 << 15, 0, C.byref(code), C.byref(err))
    if hr: raise SystemExit(text(err).decode(errors="replace") if err else hex(hr & 0xffffffff))
    return text(code)
if __name__ == "__main__":
    for f in sorted(Path(sys.argv[1]).glob("*.hlsl")):
        out = build(f.read_bytes(), f.name); f.with_suffix(".cso").write_bytes(out); print(f.name, "->", len(out), "bytes")
