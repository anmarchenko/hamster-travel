// Keep a turning cover within the shelf, even for the first and last spines.
function positionCover(event) {
  const book = event.target.closest('.atlas-upright');
  if (!book || book.contains(event.relatedTarget)) return;

  const shelf = book.parentElement.getBoundingClientRect();
  const spine = book.getBoundingClientRect();
  const width = book.querySelector('.atlas-face').offsetWidth;
  const centered = spine.left + (spine.width - width) / 2;
  const left = Math.max(shelf.left + 8, Math.min(centered, shelf.right - width - 8));
  book.style.setProperty('--cover-left', (left - spine.left) + 'px');
}

export default {
  mounted() {
    this.el.addEventListener('pointerover', positionCover);
    this.el.addEventListener('focusin', positionCover);
  },
  destroyed() {
    this.el.removeEventListener('pointerover', positionCover);
    this.el.removeEventListener('focusin', positionCover);
  },
};
