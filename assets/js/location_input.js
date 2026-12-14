const LocationInput = {
  mounted() {
    this.input = this.el.querySelector('input[type="text"]');
    this.revision = 0;
    this.active = -1;
    this.connected = true;
    this.composing = false;
    this.onInput = () => {
      if (this.composing || !this.connected || this.el.dataset.searchEnabled !== 'true' ||
          document.body.hasAttribute('data-offline-readonly')) return;
      clearTimeout(this.timer);
      clearTimeout(this.fullTimer);
      this.revision += 1;
      this.close();
      const query = this.input.value;
      const revision = this.revision;
      const suggest = () => this.pushEventTo(this.el, 'suggest', { query, revision });
      if (query.length < 3) suggest();
      else {
        this.timer = setTimeout(suggest, 300);
        if (this.el.dataset.refineEnabled === 'true') {
          this.fullTimer = setTimeout(() => {
            if (this.connected && document.activeElement === this.input) {
              this.pushEventTo(this.el, 'refine', { query, revision });
            }
          }, 1100);
        }
      }
    };
    this.onKeydown = (event) => {
      const results = this.results();
      if (event.key === 'Escape') {
        if (results && !results.hidden) event.preventDefault();
        this.dismiss();
        return;
      }
      if (!results || results.hidden) return;
      const options = this.options();
      if (options.length === 0) return;
      if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
        event.preventDefault();
        const step = event.key === 'ArrowDown' ? 1 : -1;
        if (this.active < 0) this.active = step > 0 ? 0 : options.length - 1;
        else this.active = (this.active + step + options.length) % options.length;
        this.highlight();
      } else if (event.key === 'Enter' && this.active >= 0) {
        event.preventDefault();
        this.select(options[this.active]);
      }
    };
    this.onClick = (event) => {
      const option = event.target.closest('[data-location-option]');
      if (option) this.select(option, this.pressedKey || option.dataset.locationKey);
      this.pressedKey = null;
    };
    this.onPointerDown = (event) => {
      this.pressedKey = event.target.closest('[data-location-option]')?.dataset.locationKey || null;
    };
    this.onMouseDown = (event) => {
      if (event.target.closest('[data-location-option], [data-location-scope]')) event.preventDefault();
    };
    this.onOutside = (event) => { if (!this.el.contains(event.target)) this.dismiss(); };
    this.onBlur = (event) => { if (!this.el.contains(event.relatedTarget)) this.dismiss(); };
    this.onCompositionStart = () => {
      this.composing = true;
      clearTimeout(this.timer);
      clearTimeout(this.fullTimer);
    };
    this.onCompositionEnd = () => { this.composing = false; this.onInput(); };
    this.onOffline = () => this.dismiss();
    this.input.addEventListener('input', this.onInput);
    this.input.addEventListener('keydown', this.onKeydown);
    this.el.addEventListener('focusout', this.onBlur);
    this.input.addEventListener('compositionstart', this.onCompositionStart);
    this.input.addEventListener('compositionend', this.onCompositionEnd);
    this.el.addEventListener('click', this.onClick);
    this.el.addEventListener('pointerdown', this.onPointerDown);
    this.el.addEventListener('mousedown', this.onMouseDown);
    document.addEventListener('pointerdown', this.onOutside);
    window.addEventListener('hamster:offline-read-only', this.onOffline);
    this.handleEvent('location_input_value', ({ id, value }) => {
      if (id === this.el.id) this.input.value = value;
    });
    this.handleEvent('location_scope_changed', ({ id }) => {
      if (id === this.el.id) { this.input.focus(); this.onInput(); }
    });
  },
  updated() {
    const results = this.results();
    if (!results) { this.close(); return; }
    const current = this.el.dataset.query === this.input.value &&
      Number(this.el.dataset.revision) === this.revision;
    results.hidden = !current;
    this.input.setAttribute('aria-expanded', String(current && this.options().length > 0));
    this.active = this.activeKey ? this.options().findIndex(option => option.dataset.locationKey === this.activeKey) : -1;
    if (this.active >= 0) this.highlight();
    else { this.activeKey = null; this.input.removeAttribute('aria-activedescendant'); }
  },
  results() { return this.el.querySelector('[data-location-results]'); },
  options() { return [...this.el.querySelectorAll('[data-location-option]')]; },
  close() {
    const results = this.results();
    if (results) results.hidden = results.dataset.locationEmpty !== 'true';
    this.input.setAttribute('aria-expanded', 'false');
    this.input.removeAttribute('aria-activedescendant');
    this.active = -1;
    this.activeKey = null;
  },
  dismiss() {
    clearTimeout(this.timer);
    clearTimeout(this.fullTimer);
    this.close();
    if (this.connected && this.el.dataset.searchEnabled === 'true') this.pushEventTo(this.el, 'dismiss', {});
  },
  highlight() {
    this.options().forEach((option, index) => {
      option.setAttribute('aria-selected', String(index === this.active));
      option.classList.toggle('bg-primary-50', index === this.active);
      option.classList.toggle('dark:bg-zinc-800', index === this.active);
      if (index === this.active) {
        this.activeKey = option.dataset.locationKey;
        this.input.setAttribute('aria-activedescendant', option.id);
        option.scrollIntoView({ block: 'nearest' });
      }
    });
  },
  select(option, key = option?.dataset.locationKey) {
    if (!option || !this.connected || document.body.hasAttribute('data-offline-readonly')) return;
    clearTimeout(this.timer);
    clearTimeout(this.fullTimer);
    const query = this.input.value;
    const form = new URLSearchParams(new FormData(this.input.form)).toString();
    this.pushEventTo(this.el, 'select_location', {
      key, query, revision: this.revision, form,
    });
    this.close();
    this.input.focus();
  },
  disconnected() { this.connected = false; clearTimeout(this.timer); clearTimeout(this.fullTimer); this.close(); },
  reconnected() { this.connected = true; this.close(); },
  destroyed() {
    clearTimeout(this.timer);
    clearTimeout(this.fullTimer);
    this.input.removeEventListener('input', this.onInput);
    this.input.removeEventListener('keydown', this.onKeydown);
    this.el.removeEventListener('focusout', this.onBlur);
    this.input.removeEventListener('compositionstart', this.onCompositionStart);
    this.input.removeEventListener('compositionend', this.onCompositionEnd);
    this.el.removeEventListener('click', this.onClick);
    this.el.removeEventListener('pointerdown', this.onPointerDown);
    this.el.removeEventListener('mousedown', this.onMouseDown);
    document.removeEventListener('pointerdown', this.onOutside);
    window.removeEventListener('hamster:offline-read-only', this.onOffline);
  },
};

export default { LocationInput };
