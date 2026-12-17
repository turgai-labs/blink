// Registers a typeface with the page under its name, every weight a variable file has, and starts loading it.
// `document.fonts.ready` resolves once every typeface registered so far has loaded.
function register(name, source) {
  const face = new FontFace(name, source, { weight: "1 1000" });
  document.fonts.add(face);
  face.load();
}

export function registerTypefaceFile(name, bytes) { register(name, new Uint8Array(bytes)); }

export function registerTypefaceURL(name, url) { register(name, `url("${url}")`); }
