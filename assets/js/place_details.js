export default {
  PlaceDetails: {
    mounted() {
      this.handleEvent('place_details', details => {
        if (details.id !== this.el.id) return;
        const form = this.el.querySelector('form');
        const formName = this.el.dataset.placeForm || 'activity';
        const field = name => form.elements.namedItem(`${formName}[${name}]`);
        const address = form.elements.namedItem(`${formName}[location][address]`);
        if (field('name').value !== details.name || address.value !== details.address) return;
        if (details.replacement_name) field('name').value = details.replacement_name;
        const link = field('link');
        if (details.website && !link.value.trim()) link.value = details.website;
        const editor = this.el.querySelector('[phx-hook="FormattedTextArea"]');
        const pending = editor?.dispatchEvent(new CustomEvent('hamster:fill-description', {
          detail: details.description, cancelable: true,
        }));
        if (pending && details.description) {
          const input = field('description');
          const document = new DOMParser().parseFromString(input.value, 'text/html');
          if (!document.body.textContent.trim() && !document.querySelector('img, iframe, video, audio, hr, input, table')) {
            input.value = details.description;
          }
        }
        // Synchronize all current browser values, including edits made during the lookup.
        link.dispatchEvent(new Event('input', { bubbles: true }));
      });
    },
  },
};
