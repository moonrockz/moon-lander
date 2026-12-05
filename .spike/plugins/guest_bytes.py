import pathlib
wasm = pathlib.Path("_build/wasm/release/build/guest/guest.wasm").read_bytes()
text = "".join("\\x%02x" % b for b in wasm)
pathlib.Path("wasmhost/guest_bytes.mbt").write_bytes(('///|\nlet guest : Bytes = b"' + text + '"\n').encode())
print("guest bytes", len(wasm))
