/// What a page needs besides its drawings: a scene that follows the page's scrolling comes in pieces, and this has only
/// those in the page that can be seen where it's scrolled to, so the browser keeps nothing of the others. It does
/// something only as one is about to show, or has gone. A page has it once, after its scenes; without it they look the
/// same, and all their pieces are always there.
public enum SceneScript {
    public static let source = """
        (() => {
          if (!CSS.supports('animation-timeline: view()')) return;
          const scenes = [...document.querySelectorAll('.blink-scene')].map(scene => ({
            scene, from: 1, to: 0,
            pieces: [...scene.querySelectorAll(':scope > .blink-shown > .blink-pieces > [data-blink-seen]')].map(piece => {
              const place = document.createComment('');
              piece.before(place);
              return { piece, place, turns: piece.dataset.blinkSeen.split(' ').map(Number) };
            }),
          })).filter(({ pieces }) => pieces.length);
          const update = () => {
            for (const shown of scenes) {
              const at = Number(getComputedStyle(shown.scene).getPropertyValue('--blink-at'));
              if (at >= shown.from && at < shown.to) continue;
              [shown.from, shown.to] = [-Infinity, Infinity];
              for (const { piece, place, turns } of shown.pieces) {
                // It comes at every other turn, and goes at those between.
                const passed = turns.filter(turn => turn <= at).length;
                shown.from = Math.max(shown.from, turns[passed - 1] ?? -Infinity);
                shown.to = Math.min(shown.to, turns[passed] ?? Infinity);
                if (passed % 2 === 1 === piece.isConnected) continue;
                if (piece.isConnected) piece.remove(); else place.after(piece);
              }
            }
          };
          // In the frame it's scrolled in, once the browser has moved what follows it.
          let frame = 0;
          const ask = () => { frame ||= requestAnimationFrame(() => { frame = 0; update(); }); };
          document.addEventListener('scroll', ask, { capture: true, passive: true });
          // One of several drawings of a scene comes into view as the page changes its size or theme.
          const sizes = new ResizeObserver(ask);
          for (const { scene } of scenes) sizes.observe(scene);
          update();
        })();
        """
}
