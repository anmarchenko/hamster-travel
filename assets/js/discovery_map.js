// The same SVG powers the spread and the full-screen, scrollable detail view.
export default {
  mounted() {
    const dialog = this.el.querySelector('.map-zoom');
    this.el.addEventListener('click', event => {
      const sight = event.target.closest('[data-sight]');
      if (!sight || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
      event.preventDefault();
      this.el.querySelector('#sight-' + sight.dataset.sight).showModal();
    });
    const area = dialog.querySelector('.zoom-scroll');
    const closer = dialog.querySelector('[data-close]');
    const minus = dialog.querySelector('[data-zoom="out"]');
    const plus = dialog.querySelector('[data-zoom="in"]');
    const fit = () => Math.min(area.clientWidth, area.clientHeight * 920 / 640);
    const resize = (width) => {
      const x = (area.scrollLeft + area.clientWidth / 2) / area.scrollWidth;
      const y = (area.scrollTop + area.clientHeight / 2) / area.scrollHeight;
      const min = fit();
      const max = Math.max(2760, min);
      width = Math.min(max, Math.max(min, width));
      area.firstElementChild.style.width = width + 'px';
      area.scrollLeft = x * area.scrollWidth - area.clientWidth / 2;
      area.scrollTop = y * area.scrollHeight - area.clientHeight / 2;
      minus.disabled = width <= min;
      plus.disabled = width >= max;
    };
    this.el.querySelector('.open-plate').onclick = () => {
      dialog.showModal();
      area.replaceChildren(this.el.querySelector('.discovery-plate').cloneNode(true));
      resize(Math.max(fit(), 920, Math.min(1320, area.clientHeight * 920 / 640)));
      const center = Number(area.firstElementChild.dataset.centerX) / 920;
      area.scrollLeft = area.scrollWidth * center - area.clientWidth / 2;
      area.scrollTop = (area.scrollHeight - area.clientHeight) / 2;
      area.focus();
    };
    closer.onclick = () => dialog.close();
    plus.onclick = () => resize(area.firstElementChild.clientWidth * 1.4);
    minus.onclick = () => resize(area.firstElementChild.clientWidth / 1.4);
    dialog.onclose = () => area.replaceChildren();

    // Touch panning and keyboard scrolling are native.
    area.onpointerdown = (event) => {
      if (event.pointerType !== 'mouse' || event.button || event.target.closest('a')) return;
      area.setPointerCapture(event.pointerId);
      const left = area.scrollLeft + event.clientX;
      const top = area.scrollTop + event.clientY;
      area.onpointermove = (move) => area.scrollTo(left - move.clientX, top - move.clientY);
    };
    area.onlostpointercapture = () => { area.onpointermove = null; };
  },
};
