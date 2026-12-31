export default {
  mounted() {
    this.page = this.el.dataset.page;
    this.onKey = (event) => {
      if (event.defaultPrevented || event.altKey || event.metaKey || event.ctrlKey ||
          event.shiftKey || event.isComposing || event.target.isContentEditable ||
          event.target.closest('input, textarea, select, [role="slider"], [role="dialog"], dialog')) return;

      const step = { ArrowLeft: 'prev', ArrowRight: 'next' }[event.key];
      if (!step) return;
      const link = this.el.querySelector(`a[data-step="${step}"]`);
      if (link) {
        event.preventDefault();
        link.click();
      }
    };
    window.addEventListener('keydown', this.onKey);
  },
  updated() {
    if (this.page === this.el.dataset.page) return;
    this.page = this.el.dataset.page;
    const guide = this.el.querySelector(':scope > article');
    guide.scrollTop = 0;
    guide.focus({ preventScroll: true });
    if (this.el.getBoundingClientRect().top < 0) this.el.scrollIntoView({ block: 'start' });
  },
  destroyed() {
    window.removeEventListener('keydown', this.onKey);
  },
};
