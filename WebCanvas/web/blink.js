// Loads the demo's player, Blink itself as WebAssembly, and answers the system calls it makes.
import { instantiate } from "../.build/plugins/PackageToJS/outputs/Package/instantiate.js";

// The system calls the player makes, answered by the page: random bytes to seed its dictionaries, the clock Swift's
// tasks keep time by, and writing, which goes to the console.
let instance;
const memory = () => new DataView(instance.exports.memory.buffer);
const wasi = {
  wasiImport: {
    random_get(pointer, count) { crypto.getRandomValues(new Uint8Array(instance.exports.memory.buffer, pointer, count)); return 0; },
    clock_time_get(clock, precision, pointer) { memory().setBigUint64(pointer, BigInt(Math.round(performance.now() * 1e6)), true); return 0; },
    fd_write(file, vectors, count, written) {
      let text = "", total = 0;
      for (let i = 0; i < count; i++) {
        const at = memory().getUint32(vectors + i * 8, true), length = memory().getUint32(vectors + i * 8 + 4, true);
        text += new TextDecoder().decode(new Uint8Array(instance.exports.memory.buffer, at, length)); total += length;
      }
      if (text.trim()) console.log(text);
      memory().setUint32(written, total, true); return 0;
    },
    // No files: every other call on one answers "bad file".
    fd_close() { return 8; }, fd_seek() { return 8; }, fd_fdstat_get() { return 8; },
  },
  initialize(made) { instance = made; made.exports._initialize?.(); },
  setInstance(made) { instance = made; },
};

// What the player offers the page.
export async function load() {
  const { exports } = await instantiate({
    module: fetch(new URL("../.build/plugins/PackageToJS/outputs/Package/WebCanvasDemo.wasm", import.meta.url)), wasi,
    getImports() { return {}; },
  });
  return exports;
}
