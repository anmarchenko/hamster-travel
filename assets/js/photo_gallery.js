export default {
  PhotoGallery: {
    mounted() {
      this.dialog = this.el.querySelector('dialog');
      this.launch = (event) => {
        const button = event.target.closest('[phx-click="open"][phx-target="#trip-photo-gallery"]');
        if (button) { this.opener = button; this.locallyClosed = false; }
      };
      this.cancel = (event) => {
        event.preventDefault();
        this.closeLocally();
        this.pushEventTo(this.el, 'close', {});
      };
      this.keydown = (event) => {
        if (!this.dialog.open || /INPUT|TEXTAREA|SELECT/.test(event.target.tagName)) return;
        if (event.key === 'ArrowLeft' || event.key === 'ArrowRight') {
          event.preventDefault();
          this.pushEventTo(this.el, event.key === 'ArrowLeft' ? 'previous' : 'next', {});
        }
      };
      this.backdrop = (event) => {
        if (event.target.closest('[data-gallery-close]')) {
          this.closeLocally();
          return;
        }
        if (event.target !== this.dialog) return;
        const rect = this.dialog.getBoundingClientRect();
        if (event.clientX < rect.left || event.clientX > rect.right || event.clientY < rect.top || event.clientY > rect.bottom) {
          this.closeLocally();
          this.pushEventTo(this.el, 'close', {});
        }
      };
      this.touchStart = (event) => {
        this.touch = event.touches.length === 1 ? { x: event.touches[0].clientX, y: event.touches[0].clientY } : null;
      };
      this.touchEnd = (event) => {
        if (!this.touch || !event.target.closest('[data-photo-image-wrap]')) return;
        const dx = event.changedTouches[0].clientX - this.touch.x;
        const dy = event.changedTouches[0].clientY - this.touch.y;
        this.touch = null;
        if (Math.abs(dx) > 60 && Math.abs(dx) > Math.abs(dy) * 1.5) {
          this.pushEventTo(this.el, dx < 0 ? 'next' : 'previous', {});
        }
      };
      this.dialog.addEventListener('cancel', this.cancel);
      this.dialog.addEventListener('keydown', this.keydown);
      this.dialog.addEventListener('click', this.backdrop);
      this.dialog.addEventListener('touchstart', this.touchStart, { passive: true });
      this.dialog.addEventListener('touchend', this.touchEnd, { passive: true });
      document.addEventListener('click', this.launch, true);
      this.mountPhotoDrops();
      this.sync();
    },
    updated() { this.sync(); },
    mountPhotoDrops() {
      const fileDrag = event => Array.from(event.dataTransfer?.types || []).includes('Files');
      this.photoDragOver = event => {
        if (!fileDrag(event) || event.target.closest('[phx-drop-target]')) return;
        event.preventDefault();
        const target = !this.dialog.open && this.liveSocket.isConnected()
          ? event.target.closest('[data-photo-drop-type]') : null;
        if (target !== this.photoDropTarget) {
          this.clearPhotoDrop();
          this.photoDropTarget = target;
          target?.classList.add('is-photo-drag-over');
        }
        if (target) {
          event.stopPropagation();
          event.dataTransfer.dropEffect = 'copy';
        }
      };
      this.photoDragLeave = event => {
        if (!this.photoDropTarget?.contains(event.relatedTarget)) this.clearPhotoDrop();
      };
      this.photoDrop = event => {
        if (!fileDrag(event) || event.target.closest('[phx-drop-target]')) return;
        event.preventDefault();
        const target = !this.dialog.open && this.liveSocket.isConnected()
          ? event.target.closest('[data-photo-drop-type]') : null;
        this.clearPhotoDrop();
        if (!target) return;
        event.stopPropagation();
        const files = Array.from(event.dataTransfer.files);
        if (files.length === 0) return;
        const uploader = target.querySelector('[data-photo-uploader]');
        const input = uploader?.querySelector('input[type="file"]');
        if (input) this.uploadTo(uploader, input.name, files);
      };
      document.addEventListener('dragenter', this.photoDragOver, true);
      document.addEventListener('dragover', this.photoDragOver, true);
      document.addEventListener('dragleave', this.photoDragLeave, true);
      document.addEventListener('drop', this.photoDrop, true);
      document.addEventListener('dragend', this.photoDragLeave, true);
      window.addEventListener('blur', this.photoDragLeave);
    },
    clearPhotoDrop() {
      this.photoDropTarget?.classList.remove('is-photo-drag-over');
      this.photoDropTarget = null;
    },
    sync() {
      const open = this.el.dataset.open === 'true';
      if (!open) this.locallyClosed = false;
      if (open && !this.dialog.open && !this.locallyClosed) {
        if (!this.opener?.isConnected) this.opener = document.activeElement;
        this.previousOverflow = document.body.style.overflow;
        document.body.style.overflow = 'hidden';
        this.dialog.showModal();
      } else if (!open && this.dialog.open) {
        this.dialog.close();
        this.restore();
      }
      if (this.dialog.open && !this.dialog.contains(document.activeElement)) {
        this.dialog.querySelector('button')?.focus();
      }
      const image = this.el.querySelector('[data-gallery-image]');
      if (image && image !== this.image) {
        this.image = image;
        const wrap = image.closest('[data-photo-image-wrap]');
        wrap.dataset.state = 'loading';
        const loaded = () => { wrap.dataset.state = image.naturalWidth > 0 ? 'loaded' : 'error'; };
        image.addEventListener('load', loaded, { once: true });
        image.addEventListener('error', () => { wrap.dataset.state = 'error'; }, { once: true });
        if (image.complete) loaded();
      }
    },
    closeLocally() {
      this.locallyClosed = true;
      this.dialog.close();
      this.restore();
    },
    restore() {
      document.body.style.overflow = this.previousOverflow || '';
      if (this.opener?.isConnected) this.opener.focus();
    },
    destroyed() {
      if (this.dialog.open) { this.dialog.close(); this.restore(); }
      this.dialog.removeEventListener('cancel', this.cancel);
      this.dialog.removeEventListener('keydown', this.keydown);
      this.dialog.removeEventListener('click', this.backdrop);
      this.dialog.removeEventListener('touchstart', this.touchStart);
      this.dialog.removeEventListener('touchend', this.touchEnd);
      document.removeEventListener('click', this.launch, true);
      this.clearPhotoDrop();
      document.removeEventListener('dragenter', this.photoDragOver, true);
      document.removeEventListener('dragover', this.photoDragOver, true);
      document.removeEventListener('dragleave', this.photoDragLeave, true);
      document.removeEventListener('drop', this.photoDrop, true);
      document.removeEventListener('dragend', this.photoDragLeave, true);
      window.removeEventListener('blur', this.photoDragLeave);
    },
  },
};
