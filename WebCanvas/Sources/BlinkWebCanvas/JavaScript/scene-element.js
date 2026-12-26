// The one thing Swift can't declare: a class the page makes elements of. It decides nothing: each thing that
// happens to an element is passed on to Swift.
let next = 0;
// The elements in the page, by their numbers: Swift asks for one when it's about to play its scene.
const elements = new Map();

export function sceneElement(id) { return elements.get(id); }

export function defineSceneElement(name, scenes) {
  customElements.define(name, class extends HTMLElement {
    static observedAttributes = ["scene"];
    #id = next++;
    #playing = false;

    connectedCallback() { this.#playing = true; elements.set(this.#id, this); scenes.connect(this.#id); }
    disconnectedCallback() { this.#playing = false; scenes.disconnect(this.#id); elements.delete(this.#id); }
    // Another scene named while it plays: the element starts again with it.
    attributeChangedCallback() {
      if (!this.#playing) return;
      scenes.disconnect(this.#id);
      scenes.connect(this.#id);
    }
  });
  // A page may make sound once its viewer has done something in it.
  for (const kind of ["pointerdown", "keydown"]) document.addEventListener(kind, () => scenes.allowSound());
}
