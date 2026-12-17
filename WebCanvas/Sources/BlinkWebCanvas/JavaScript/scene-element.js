// The one thing Swift can't declare: a class the page makes elements of. It decides nothing: each thing that
// happens to an element is passed on to Swift.
let next = 0;

export function defineSceneElement(name, scenes) {
  customElements.define(name, class extends HTMLElement {
    static observedAttributes = ["scene"];
    #id = next++;
    #playing = false;

    connectedCallback() { this.#playing = true; scenes.connect(this.#id, this); }
    disconnectedCallback() { this.#playing = false; scenes.disconnect(this.#id); }
    // Another scene named while it plays: the element starts again with it.
    attributeChangedCallback() {
      if (!this.#playing) return;
      scenes.disconnect(this.#id);
      scenes.connect(this.#id, this);
    }
  });
  // A page may make sound once its viewer has done something in it.
  for (const kind of ["pointerdown", "keydown"]) document.addEventListener(kind, () => scenes.allowSound());
}
