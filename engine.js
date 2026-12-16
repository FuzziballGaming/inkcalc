// Bridge to InkCalc's recognizer and math engine compiled to WebAssembly.
import { loadModule } from "./wasi.js";

export async function createEngine(onProgress) {
  const get = async (url) => {
    const r = await fetch(url);
    if (!r.ok) throw new Error(url + ": HTTP " + r.status);
    const total = +r.headers.get("Content-Length") || 0;
    const reader = r.body.getReader(); const parts = []; let got = 0;
    for (;;) { const { done, value } = await reader.read(); if (done) break; parts.push(value); got += value.length; onProgress?.(url, got, total); }
    const out = new Uint8Array(got); let o = 0; for (const p of parts) { out.set(p, o); o += p.length; }
    return out;
  };
  const [wasm, netJSON] = await Promise.all([get("inkplay.wasm"), get("symbol-net.json")]);
  const net = Uint8Array.from(atob(JSON.parse(new TextDecoder().decode(netJSON))), c => c.charCodeAt(0));
  const ex = await loadModule(wasm);
  const mem = () => new Uint8Array(ex.memory.buffer);
  const np = ex.ink_alloc(net.length); mem().set(net, np);
  const ok = ex.ink_load_net(np, net.length); ex.ink_free(np);
  if (!ok) throw new Error("network weights did not load");
  return {
    setDegrees(on) { ex.ink_set_angle_degrees(on ? 1 : 0); },
    recognize(strokes) {
      const vals = [];
      strokes.forEach((s, i) => { for (const p of s) vals.push(i, p.x, p.y, p.t); });
      const arr = new Float64Array(vals.length ? vals : [0]);
      const ptr = ex.ink_alloc(arr.byteLength);
      new Float64Array(ex.memory.buffer, ptr, arr.length).set(arr);
      const len = ex.ink_recognize(ptr, vals.length);
      ex.ink_free(ptr);
      const rp = ex.ink_result_ptr();
      return JSON.parse(new TextDecoder().decode(new Uint8Array(ex.memory.buffer, rp, len)));
    },
  };
}
