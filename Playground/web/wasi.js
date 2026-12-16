// Minimal WASI preview1 shim: enough for a Swift WebAssembly reactor that
// does no file or network I/O. stdout/stderr go to the console.
export function makeWASI(getMemory) {
  const ENOSYS = 52, EBADF = 8;
  const dec = new TextDecoder();
  const view = () => new DataView(getMemory().buffer);
  const lines = { 1: "", 2: "" };
  const impl = {
    args_sizes_get(argc, size) { view().setUint32(argc, 0, true); view().setUint32(size, 0, true); return 0; },
    args_get() { return 0; },
    environ_sizes_get(c, s) { view().setUint32(c, 0, true); view().setUint32(s, 0, true); return 0; },
    environ_get() { return 0; },
    clock_res_get(id, out) { view().setBigUint64(out, 1000n, true); return 0; },
    clock_time_get(id, prec, out) {
      const ns = id === 0 ? BigInt(Date.now()) * 1000000n : BigInt(Math.round(performance.now() * 1e6));
      view().setBigUint64(out, ns, true); return 0;
    },
    random_get(buf, len) { crypto.getRandomValues(new Uint8Array(getMemory().buffer, buf, len)); return 0; },
    fd_write(fd, iovs, n, written) {
      const v = view(); let total = 0;
      for (let i = 0; i < n; i++) {
        const p = v.getUint32(iovs + i * 8, true), l = v.getUint32(iovs + i * 8 + 4, true);
        const text = dec.decode(new Uint8Array(getMemory().buffer, p, l));
        if (fd === 1 || fd === 2) {
          lines[fd] += text;
          let k; while ((k = lines[fd].indexOf("\n")) >= 0) { (fd === 1 ? console.log : console.warn)(lines[fd].slice(0, k)); lines[fd] = lines[fd].slice(k + 1); }
        }
        total += l;
      }
      v.setUint32(written, total, true); return 0;
    },
    fd_prestat_get() { return EBADF; },
    fd_fdstat_get(fd, out) { const v = view(); v.setUint8(out, fd <= 2 ? 2 : 0); v.setUint16(out + 2, 0, true); v.setBigUint64(out + 8, 0n, true); v.setBigUint64(out + 16, 0n, true); return fd <= 2 ? 0 : EBADF; },
    fd_close() { return 0; },
    fd_seek() { return ENOSYS; },
    fd_read(fd, iovs, n, nread) { view().setUint32(nread, 0, true); return 0; },
    proc_exit(code) { throw new Error("wasm exited with code " + code); },
    sched_yield() { return 0; },
    poll_oneoff() { return ENOSYS; },
  };
  return impl;
}

export async function loadModule(bytes) {
  let memory = null;
  const wasi = makeWASI(() => memory);
  const module = await WebAssembly.compile(bytes);
  const imports = {};
  for (const imp of WebAssembly.Module.imports(module)) {
    imports[imp.module] ??= {};
    if (imp.kind !== "function") continue;
    const fn = imp.module === "wasi_snapshot_preview1" ? wasi[imp.name] : undefined;
    imports[imp.module][imp.name] = fn ?? (() => { console.warn("unimplemented import", imp.module, imp.name); return 52; });
  }
  const instance = await WebAssembly.instantiate(module, imports);
  memory = instance.exports.memory;
  if (instance.exports._initialize) instance.exports._initialize();
  return instance.exports;
}
