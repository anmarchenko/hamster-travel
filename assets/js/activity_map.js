import mapboxgl from 'mapbox-gl';

const icons = {
  hotel: 'M3 21V7h18v14M3 12h18M7 7V3h10v4M7 16h3m4 0h3M10 21v-3h4v3',
  station: 'M5 17V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v12H5ZM5 8h14M8 17l-3 5m11-5 3 5M8 13h.01M16 13h.01',
  bookmark: 'M6 3h12v18l-6-4-6 4V3Z',
};

function point(value) { return [value.lon, value.lat]; }
function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text != null) node.textContent = text;
  return node;
}
function signature(leg) { return JSON.stringify([leg.from, leg.to, leg.mode]); }

function appendPlaceLinks(content, place) {
  const location = place.address || place.city;
  const query = [place.name, location].filter(Boolean).join(', ');
  const google = new URL('https://www.google.com/maps/search/');
  google.searchParams.set('api', '1');
  google.searchParams.set('query', location ? query : `${query} ${place.lat},${place.lon}`);
  const tripadvisor = new URL('https://www.tripadvisor.com/Search');
  tripadvisor.searchParams.set('q', query);

  const links = element('div', 'activity-map-place-links');
  for (const [label, url] of [['Google Maps', google], ['Tripadvisor', tripadvisor]]) {
    const link = element('a', '', label);
    link.href = url.href;
    link.target = '_blank';
    link.rel = 'noopener noreferrer';
    links.append(link);
  }
  content.append(links);
}

const ActivityMap = {
  mounted() {
    this.map = null;
    this.markers = new Map();
    this.nearbyMarkers = new Map();
    this.nearbyPlaces = [];
    this.nearbyRequest = 0;
    this.routes = new Map();
    this.inflight = new Map();
    this.connected = !document.body.hasAttribute('data-offline-readonly');
    this.disposed = false;
    this.placing = null;
    this.expanded = false;
    this.popup = null;
    this.placeRequest = 0;
    this.handleEvent('activity-map-place-details', details => {
      if (this.popupPlace?.request !== details.request || !this.popup?.isOpen()) return;
      this.showPlace({...this.popupPlace, ...details, loading: false});
    });
    this.handleEvent('activity-map-search-result', place => {
      if (!this.map || !this.loaded || this.snapshot.editing) return;
      this.cancelPlacement();
      this.map.easeTo({center: point(place), zoom: 15, duration: 300});
      this.inspectPlace({...place, fromSearch: true});
    });
    this.handleEvent('activity-map-show-bookmark', ({id}) => {
      const pin = this.snapshot.pins.find(pin => pin.id === id);
      if (!pin || !this.map || this.snapshot.editing) return;
      this.map.easeTo({center: point(pin), zoom: 15, duration: 300});
      this.showPopup(pin);
    });
    this.handleEvent('activity-map-nearby', result => {
      if (result.request !== this.nearbyRequest || !this.connected || this.snapshot.editing) return;
      this.nearbyPlaces = result.places;
      this.paintNearby();
      const labels = this.snapshot.labels;
      this.nearbyStatus(result.error ? labels.nearby_failed
        : result.places.length >= result.limit ? labels.nearby_limit
        : result.places.length === 0 ? labels.nearby_empty : null, result.error);
    });
    this.readSnapshot();
    this.compactViewport = window.matchMedia('(max-width: 767px)');
    this.syncViewport = () => {
      const compact = this.compactViewport.matches;
      if (compact && this.expanded) this.onExpand();
      if (this.connected) this.pushEventTo(this.el, 'map_viewport', {compact});
    };
    this.compactViewport.addEventListener('change', this.syncViewport);
    if (this.compactViewport.matches) this.syncViewport();
    this.syncLocalDate = () => {
      if (!this.connected) return;
      const now = new Date();
      const month = String(now.getMonth() + 1).padStart(2, '0');
      const day = String(now.getDate()).padStart(2, '0');
      const date = `${now.getFullYear()}-${month}-${day}`;
      if (date === this.localDate) return;
      this.localDate = date;
      this.pushEventTo(this.el, 'map_local_date', {date});
    };
    this.syncLocalDate();
    this.localDateTimer = setInterval(this.syncLocalDate, 60_000);
    document.addEventListener('visibilitychange', this.syncLocalDate);
    this.onFit = () => this.fit({includeStations: true});
    this.onExpand = () => {
      this.expanded = !this.expanded;
      this.el.classList.toggle('is-expanded', this.expanded);
      this.map?.resize();
      this.fit();
    };
    this.onCancel = () => this.cancelPlacement();
    this.onKey = event => {
      if (event.key === 'Escape' && !this.el.querySelector('[data-map-day-picker]') &&
          !event.target.closest?.('[role="dialog"]')) {
        this.cancelPlacement();
        if (this.expanded) this.onExpand();
      }
    };
    this.onLocalClick = event => {
      const copyButton = event.target.closest('[data-copy-map-address]');
      if (copyButton) {
        this.copyAddress(copyButton);
        return;
      }
      const stop = event.target.closest('.activity-map-card-main');
      if (stop && this.compactViewport.matches && this.loaded && !this.snapshot.editing) {
        const pin = this.markers.get(stop.getAttribute('phx-value-id'))?.pin;
        if (pin) this.showPopup(pin);
      }
      const formTrigger = event.target.closest('[phx-click="map_add"], [phx-click="map_edit"], [phx-click="map_open_move_day"]');
      if (formTrigger) this.formTrigger = formTrigger;
      if (event.target.closest('[phx-click="map_edit_bookmark"], [phx-click="map_new_bookmark"]')) {
        this.formTrigger = this.el.querySelector('[phx-click="map_bookmarks_toggle"]');
      }
      if (event.target.closest('[data-map-fit]')) this.onFit();
      if (event.target.closest('[data-map-expand]')) this.onExpand();
      if (event.target.closest('[data-map-cancel-place]')) this.onCancel();
      if (event.target.closest('[data-map-nearby-retry]')) {
        this.nearbyQueryKey = null;
        this.queueNearby();
      }
      const retry = event.target.closest('[data-map-retry]');
      if (retry && this.connected) {
        const leg = this.snapshot.legs.find(leg => leg.id === retry.dataset.mapRetry);
        if (leg) { this.routes.delete(signature(leg)); this.updateLegStatus(); this.loadRoutes(); }
      }
    };
    this.el.addEventListener('click', this.onLocalClick);
    document.addEventListener('keydown', this.onKey);
    this.onConnection = ({detail}) => detail.readOnly ? this.disconnected() : this.reconnected();
    window.addEventListener('hamster:offline-read-only', this.onConnection);
    this.handleEvent('activity-map-place', ({id}) => {
      if (!this.snapshot.can_edit || !this.connected) return;
      if (!this.map || !this.loaded) { this.message(this.snapshot.labels.unavailable); return; }
      this.placing = id;
      this.el.querySelector('#activity-map-placement').hidden = false;
      if (this.map) this.map.getCanvas().style.cursor = 'crosshair';
      if (window.matchMedia('(max-width: 767px)').matches) {
        this.map.getContainer().scrollIntoView({block: 'center', behavior: 'instant'});
      }
    });
    if (!this.el.dataset.mapboxAccessToken || !mapboxgl.supported()) {
      this.message(this.snapshot.labels.unavailable);
      this.updateLegStatus();
      return;
    }
    try {
      mapboxgl.accessToken = this.el.dataset.mapboxAccessToken;
      this.map = new mapboxgl.Map({
        container: this.el.querySelector('#activity-map-canvas'),
        style: this.el.dataset.mapboxStyleUrl,
        center: [13.4, 52.5], zoom: 3, dragRotate: false,
      });
      this.map.addControl(new mapboxgl.NavigationControl({showCompass: false}), 'bottom-right');
      this.map.on('load', () => {
        if (this.disposed) return;
        this.loaded = true;
        this.el.querySelector('#activity-map-canvas').dataset.mapReady = 'true';
        this.message(null);
        this.map.addSource('activity-pin-leaders', {type: 'geojson', data: {type: 'FeatureCollection', features: []}});
        this.map.addLayer({id: 'activity-pin-leaders', type: 'line', source: 'activity-pin-leaders', paint: {'line-color': '#64748b', 'line-width': 1}});
        this.map.on('moveend', () => { this.layoutPins(); this.paintNearby(); this.queueNearby(); });
        this.map.addSource('activity-routes', {type: 'geojson', data: this.routeFeatures()});
        this.map.addLayer({id: 'activity-routes-casing', type: 'line', source: 'activity-routes',
          paint: {'line-color': '#ffffff', 'line-width': 7, 'line-opacity': 0.9}});
        this.map.addLayer({id: 'activity-routes-lines', type: 'line', source: 'activity-routes',
          paint: {'line-color': this.snapshot.color, 'line-width': 4}});
        this.applySnapshot();
        this.fit();
      });
      this.map.on('error', () => { if (!this.loaded) this.message(this.snapshot.labels.unavailable); });
      this.map.on('click', event => {
        if (this.snapshot.editing) return;
        if (this.placing != null) {
          if (!this.connected || !this.snapshot.can_edit) return;
          const id = this.placing;
          this.cancelPlacement();
          this.pushEventTo(this.el, 'map_place', {id: String(id), lat: event.lngLat.lat, lon: event.lngLat.lng});
          return;
        }
        const place = this.placeAt(event.point);
        if (place) this.inspectPlace(place);
      });
      this.map.on('mousemove', event => {
        if (this.placing != null || this.snapshot.editing) return;
        this.map.getCanvas().style.cursor = this.placeAt(event.point) ? 'pointer' : '';
      });
      this.resize = new ResizeObserver(() => {
        if (!this.map) return;
        const canvas = this.map.getContainer();
        if (!canvas.clientWidth || !canvas.clientHeight || this.snapshot.editing) return;
        const dimensions = `${canvas.clientWidth}:${canvas.clientHeight}`;
        if (dimensions !== this.dimensions) {
          this.dimensions = dimensions;
          this.map.resize();
          if (this.loaded) {
            const content = this.popup?.isOpen() && this.popup.getElement().querySelector('.activity-map-popup');
            if (content) { this.limitPopupHeight(content); this.fitPopup(content); }
            else this.fit();
          }
        }
      });
      this.resize.observe(this.map.getContainer());
      this.applySnapshot();
    } catch (_error) {
      this.message(this.snapshot.labels.unavailable);
    }
  },

  readSnapshot() { this.snapshot = JSON.parse(this.el.dataset.snapshot); },
  updated() {
    const wasEditing = this.snapshot.editing;
    this.readSnapshot();
    this.el.classList.toggle('is-expanded', this.expanded);
    this.applySnapshot();
    if (!wasEditing && this.snapshot.editing) {
      this.el.querySelector('#activity-map-editor')?.scrollIntoView({block: 'nearest', behavior: 'instant'});
    } else if (wasEditing && !this.snapshot.editing) {
      this.map?.resize();
      const trigger = this.formTrigger?.isConnected ? this.formTrigger : this.el.querySelector('[phx-click="map_add"]');
      trigger?.focus({preventScroll: true});
    }
  },
  message(text) {
    const node = this.el.querySelector('#activity-map-message');
    node.hidden = !text;
    if (text) node.textContent = text;
  },
  applySnapshot() {
    if (this.snapshot.editing) {
      clearTimeout(this.nearbyTimer);
      this.nearbyRequest += 1;
      this.nearbyQueryKey = null;
      this.cancelPlacement();
      this.popup?.remove();
      this.abortRoutes();
      return;
    }
    if (!this.map) { this.updateLegStatus(); return; }
    const categories = JSON.stringify(this.snapshot.nearby_categories);
    if (categories !== this.nearbyCategoryKey) {
      this.nearbyCategoryKey = categories;
      this.nearbyQueryKey = null;
      this.nearbyPlaces = [];
      if (this.popupPlace?.fromNearby || this.popupCluster) {
        this.popup?.remove(); this.popupPlace = null; this.popupCluster = null;
      }
      this.queueNearby();
    } else if (!this.nearbyQueryKey && this.snapshot.nearby_categories.length) {
      this.queueNearby();
    }
    this.paintNearby();
    const wanted = new Set(this.snapshot.pins.map(pin => pin.id));
    for (const [id, entry] of this.markers) {
      if (!wanted.has(id)) { entry.marker.remove(); this.markers.delete(id); }
    }
    for (const pin of this.snapshot.pins) {
      let entry = this.markers.get(pin.id);
      if (!entry) {
        const button = element('button', `activity-map-pin pin-${pin.kind}`);
        button.type = 'button';
        button.setAttribute('role', 'button');
        button.dataset.mapPin = pin.id;
        button.dataset.kind = pin.kind;
        const marker = new mapboxgl.Marker({element: button, anchor: 'center', draggable: false})
          .setLngLat(point(pin)).addTo(this.map);
        entry = {marker, button, pin};
        button.addEventListener('click', event => {
          event.stopPropagation();
          if (this.placing != null) return;
          const current = entry.pin;
          if (current.kind === 'activity' && this.connected) {
            this.pushEventTo(this.el, 'map_select', {id: current.id});
          }
          this.showPopup(current);
        });
        this.markers.set(pin.id, entry);
      }
      entry.pin = pin;
      entry.marker.setLngLat(point(pin));
      entry.button.style.setProperty('--pin-color', pin.color);
      entry.button.setAttribute('aria-label', pin.kind === 'activity'
        ? `${this.snapshot.labels.day} ${pin.day + 1}, ${pin.number}: ${pin.name}` : pin.name);
      entry.button.classList.toggle('is-selected', pin.id === this.snapshot.selected);
      if (pin.kind === 'activity') {
        entry.button.textContent = this.snapshot.scope === 'day' ? pin.number : `${pin.day + 1}.${pin.number}`;
        entry.button.dataset.day = pin.day;
      } else {
        entry.button.innerHTML = `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${icons[pin.kind]}"/></svg>`;
      }
    }
    if (this.loaded && this.fitKey !== this.snapshot.fit_key) {
      this.fitKey = this.snapshot.fit_key;
      this.fit();
    }
    if (this.popup?.isOpen()) {
      if (this.popupPlace) {
        this.showPlace(this.popupPlace);
      } else if (!this.popupCluster) {
        const pin = this.snapshot.pins.find(pin => pin.id === this.popupPinId);
        if (!pin) this.popup.remove();
        else if (JSON.stringify(pin) !== this.popupPinSignature) this.showPopup(pin);
      }
    }
    if (this.snapshot.selected !== this.lastSelected) {
      this.lastSelected = this.snapshot.selected;
      const entry = this.markers.get(this.snapshot.selected);
      if (entry) {
        if (!this.popup?.isOpen() || this.popupPinId !== entry.pin.id) this.showPopup(entry.pin);
      } else {
        this.popup?.remove();
      }
      const card = this.el.querySelector(`[id="map-${this.snapshot.selected}"]`);
      if (card && !this.compactViewport.matches) card.scrollIntoView({block: 'nearest', behavior: 'instant'});
    }
    this.layoutPins();
    this.updateLegStatus();
    this.loadRoutes();
    this.paintRoutes();
    const savedBookmark = this.snapshot.pins.find(pin => pin.id === this.pendingBookmarkId);
    if (savedBookmark) { this.pendingBookmarkId = null; this.showPopup(savedBookmark); }
  },

  layoutPins() {
    if (!this.map || !this.loaded || this.snapshot.editing) return;
    const width = this.map.getContainer().clientWidth, height = this.map.getContainer().clientHeight;
    const occupied = [], features = [];
    for (const entry of this.markers.values()) {
      const p = this.map.project(point(entry.pin));
      let chosen = {x: 0, y: 0};
      if (p.x >= 0 && p.x <= width && p.y >= 0 && p.y <= height) {
        const base = {x: Math.max(23, Math.min(width - 23, p.x)), y: Math.max(23, Math.min(height - 70, p.y))};
        const offsets = [[0, 0]];
        for (let ring = 1; ring < 8; ring++) {
          for (let dx = -ring; dx <= ring; dx++) for (let dy = -ring; dy <= ring; dy++) {
            if (Math.max(Math.abs(dx), Math.abs(dy)) === ring) offsets.push([dx, dy]);
          }
        }
        for (const [dx, dy] of offsets) {
          const q = {x: base.x + dx * 42, y: base.y + dy * 42};
          if (q.x < 23 || q.x > width - 23 || q.y < 23 || q.y > height - 65) continue;
          if (occupied.every(v => Math.hypot(v.x - q.x, v.y - q.y) > 39)) {
            chosen = {x: q.x - p.x, y: q.y - p.y};
            occupied.push(q); break;
          }
        }
      }
      entry.marker.setOffset([chosen.x, chosen.y]);
      const displaced = Math.hypot(chosen.x, chosen.y) > 8;
      if (displaced) {
        const target = this.map.unproject([p.x + chosen.x, p.y + chosen.y]);
        features.push({type: 'Feature', properties: {}, geometry: {type: 'LineString', coordinates: [point(entry.pin), [target.lng, target.lat]]}});
      }
    }
    this.map.getSource('activity-pin-leaders')?.setData({type: 'FeatureCollection', features});
  },

  async copyAddress(button) {
    const status = button.parentElement.querySelector('[role="status"]');
    try {
      await navigator.clipboard.writeText(button.dataset.copyMapAddress);
      status.textContent = this.snapshot.labels.address_copied;
    } catch {
      status.textContent = this.snapshot.labels.copy_failed;
    }
  },

  appendStopActions(content, pin) {
    const labels = this.snapshot.labels;
    const actions = element('div', 'activity-map-stop-actions');
    const transit = element('a', '', labels.transit);
    transit.href = pin.transit_url;
    transit.target = '_blank';
    transit.rel = 'noopener noreferrer';
    actions.append(transit);

    const address = pin.address?.trim();
    if (address) {
      const copy = element('button', '', labels.copy_address);
      copy.type = 'button';
      copy.dataset.copyMapAddress = address;
      actions.append(copy);
    }
    const status = element('span', 'activity-map-copy-status');
    status.setAttribute('role', 'status');
    actions.append(status);
    content.append(actions);
  },

  showPopup(pin) {
    this.popupCluster = null;
    this.popup?.remove();
    this.popupPlace = null;
    this.popupPinId = pin.id;
    this.popupPinSignature = JSON.stringify(pin);
    const content = element('div', 'activity-map-popup');
    if (pin.kind !== 'activity') content.append(element('small', '', this.snapshot.labels[pin.kind]));
    content.append(element('strong', '', pin.name));
    if (pin.address || pin.city) content.append(element('p', '', pin.address || pin.city));
    if (pin.kind === 'hotel') {
      content.append(element('p', '', `${this.snapshot.labels.checkin}: ${this.dayText(pin.start_day)} · ${this.snapshot.labels.checkout}: ${this.dayText(pin.checkout_day)}`));
    }
    this.appendStopActions(content, pin);
    appendPlaceLinks(content, pin);
    if (pin.kind === 'bookmark') {
      content.dataset.mapBookmark = pin.entity_id;
      if (pin.description) content.append(element('p', 'activity-map-bookmark-description', pin.description));
      if (this.snapshot.can_edit && this.connected) {
        const actions = element('div', 'activity-map-bookmark-actions');
        const edit = element('button', '', this.snapshot.labels.edit_bookmark);
        edit.type = 'button';
        edit.addEventListener('click', () => {
          this.formTrigger = this.el.querySelector('[phx-click="map_bookmarks_toggle"]');
          this.pushEventTo(this.el, 'map_edit_bookmark', {id: String(pin.entity_id)});
        });
        const remove = element('button', '', this.snapshot.labels.remove_bookmark);
        remove.type = 'button';
        remove.addEventListener('click', () => {
          if (window.confirm(this.snapshot.labels.remove_bookmark_confirm)) {
            this.pushEventTo(this.el, 'map_delete_bookmark', {id: String(pin.entity_id)});
          }
        });
        actions.append(edit, remove);
        content.append(actions);
      }
    }
    this.limitPopupHeight(content);
    this.popup = new mapboxgl.Popup({offset: 22, maxWidth: '280px', ...(pin.kind === 'bookmark' ? {anchor: 'top'} : {})})
      .setLngLat(point(pin)).setDOMContent(content).addTo(this.map);
    this.watchPopupStatus();
    this.fitPopup(content);
  },
  placeAt(position) {
    if (!this.loaded) return null;
    const features = this.map.queryRenderedFeatures(position);
    for (const feature of features) {
      if (feature.geometry?.type !== 'Point' ||
          !(feature.sourceLayer === 'poi_label' || /poi|landmark/.test(feature.layer?.id || ''))) continue;
      const p = feature.properties || {};
      const name = p[`name_${this.snapshot.locale}`] || p.name_en || p.name;
      const [lon, lat] = feature.geometry.coordinates;
      if (typeof name !== 'string' || !name.trim() || !Number.isFinite(lat) || !Number.isFinite(lon)) continue;
      return {name: name.trim(), lat, lon, category: p.maki || p.class || p.category,
        address: typeof p.address === 'string' ? p.address : ''};
    }
    return null;
  },
  showPlace(place) {
    const signature = JSON.stringify([place, this.snapshot.can_edit, this.connected,
      this.snapshot.labels.add_place, this.snapshot.locale]);
    if (this.popupPlace && this.popup?.isOpen() && this.popupPlaceSignature === signature) return;
    this.popupPlaceSignature = signature;
    this.popupCluster = null;
    this.popup?.remove();
    this.popupPlace = place;
    this.popupPinId = null;
    const content = element('div', 'activity-map-popup');
    content.dataset.mapPlace = '';
    content.append(element('strong', '', place.name));
    const categoryKey = String(place.category || '').split(/[.;]/)
      .find(key => this.snapshot.labels.categories[key]);
    const category = (place.group && this.snapshot.discovery_categories.find(c => c.key === place.group)?.label)
      || this.snapshot.labels.categories[categoryKey];
    if (category) content.append(element('p', '', category));
    if (place.address) content.append(element('p', '', place.address));
    if (place.hours) content.append(element('p', '', place.hours));
    if (place.website) {
      const link = element('a', 'activity-map-place-website', place.website);
      try {
        const url = new URL(place.website);
        if (['https:', 'http:'].includes(url.protocol)) {
          link.href = url.href;
          link.target = '_blank';
          link.rel = 'noopener noreferrer';
          content.append(link);
        }
      } catch (_) { /* Keep the place usable when a provider returns an invalid URL. */ }
    }
    appendPlaceLinks(content, place);
    if (place.loading || place.unavailable) {
      const status = element('p', '', place.loading ? this.snapshot.labels.details_loading : this.snapshot.labels.details_unavailable);
      status.setAttribute('role', 'status');
      content.append(status);
    }
    if (this.snapshot.can_edit && this.connected) {
      const actions = element('div', 'activity-map-place-actions');
      const add = element('button', 'activity-map-place-add', this.snapshot.labels.add_place_short);
      add.type = 'button';
      add.setAttribute('aria-label', this.snapshot.labels.add_place);
      add.title = this.snapshot.labels.add_place;
      add.disabled = !!place.loading;
      add.addEventListener('click', () => {
        if (!this.connected || !this.snapshot.can_edit || this.snapshot.editing || add.disabled) return;
        add.disabled = true;
        this.pushEventTo(this.el, 'map_add_place', {request: place.request}, reply => {
          if (reply.ok) {
            this.popup?.remove();
            this.popupPlace = null;
          } else {
            add.disabled = false;
          }
        });
      });
      actions.append(add);
      const bookmark = element('button', 'activity-map-place-bookmark', this.snapshot.labels.bookmark_place);
      bookmark.type = 'button';
      bookmark.disabled = !!place.loading;
      bookmark.addEventListener('click', () => {
        if (!this.connected || !this.snapshot.can_edit || this.snapshot.editing || bookmark.disabled) return;
        bookmark.disabled = true;
        this.pushEventTo(this.el, 'map_bookmark_place', {request: place.request}, reply => {
          if (reply.ok) {
            this.popup?.remove();
            this.popupPlace = null;
            this.pendingBookmarkId = reply.id;
            this.applySnapshot();
          } else bookmark.disabled = false;
        });
      });
      actions.append(bookmark);
      content.append(actions);
    }
    this.limitPopupHeight(content);
    this.popup = new mapboxgl.Popup({offset: 10, maxWidth: '280px', anchor: 'top'})
      .setLngLat(point(place)).setDOMContent(content).addTo(this.map);
    this.watchPopupStatus();
    if (place.fromSearch) {
      this.searchMarker?.remove();
      const marker = element('span', 'activity-map-search-pin');
      marker.setAttribute('aria-hidden', 'true');
      this.searchMarker = new mapboxgl.Marker({element: marker}).setLngLat(point(place)).addTo(this.map);
      this.popup.on('close', () => { this.searchMarker?.remove(); this.searchMarker = null; });
    }
    if (!place.loading) this.fitPopup(content);
  },
  limitPopupHeight(content) {
    content.style.maxHeight = `${Math.max(100, Math.min(300, this.map.getContainer().clientHeight - 72))}px`;
    content.style.overflowY = 'auto';
  },
  fitPopup(content) {
    requestAnimationFrame(() => {
      if (!content.isConnected) return;
      const bounds = this.map.getContainer().getBoundingClientRect();
      const popup = this.popup.getElement().getBoundingClientRect();
      const offset = (start, end, min, max) => end > max ? end - max : Math.min(0, start - min);
      const movement = [
        offset(popup.left, popup.right, bounds.left + 8, bounds.right - 8),
        offset(popup.top, popup.bottom, bounds.top + 8, bounds.bottom - 8),
      ];
      if (Math.hypot(...movement) > 1) this.map.panBy(movement, {duration: 0});
      if (window.matchMedia('(max-width: 767px)').matches) content.scrollIntoView({block: 'nearest', behavior: 'instant'});
    });
  },
  inspectPlace(place) {
    const request = ++this.placeRequest;
    this.showPlace({...place, request, loading: this.connected});
    if (this.connected) {
      this.pushEventTo(this.el, 'map_inspect_place', {...place, request}, reply => {
        if (!reply.ok && this.popupPlace?.request === request && this.popup?.isOpen()) {
          this.showPlace({...this.popupPlace, loading: false, unavailable: true});
        }
      });
    }
  },
  queueNearby() {
    clearTimeout(this.nearbyTimer);
    if (!this.map || !this.loaded || this.snapshot.editing) return;
    const categories = this.snapshot.nearby_categories;
    if (!categories.length) { this.nearbyRequest += 1; this.nearbyStatus(null); return; }
    if (!this.connected) { this.nearbyRequest += 1; this.nearbyStatus(this.snapshot.labels.nearby_offline); return; }
    const b = this.map.getBounds();
    const bounds = Object.fromEntries([
      ['west', b.getWest()], ['south', b.getSouth()], ['east', b.getEast()], ['north', b.getNorth()],
    ].map(([key, value]) => [key, Number(value.toFixed(4))]));
    if (this.map.getZoom() < 11 || bounds.east - bounds.west > 1 || bounds.north - bounds.south > 1
      || bounds.west < -180 || bounds.east > 180) {
      this.nearbyPlaces = [];
      this.nearbyRequest += 1;
      this.paintNearby();
      this.nearbyQueryKey = null;
      this.nearbyStatus(this.snapshot.labels.nearby_zoom);
      return;
    }
    const key = JSON.stringify([categories, bounds, this.snapshot.locale]);
    if (key === this.nearbyQueryKey) return;
    const request = ++this.nearbyRequest;
    this.nearbyStatus(this.snapshot.labels.nearby_loading);
    this.nearbyTimer = setTimeout(() => {
      this.nearbyQueryKey = key;
      this.pushEventTo(this.el, 'map_nearby', {request, bounds}, reply => {
        if (!reply.ok && request === this.nearbyRequest) this.nearbyStatus(this.snapshot.labels.nearby_failed, true);
      });
    }, 500);
  },
  nearbyStatus(text, retry = false) {
    this.nearbyNotice = {text, retry};
    const node = this.el.querySelector('#activity-map-nearby-status');
    node.hidden = !text || !!this.popup?.isOpen();
    node.querySelector('[data-map-nearby-status]').textContent = text || '';
    node.querySelector('[data-map-nearby-retry]').hidden = !retry;
  },
  watchPopupStatus() {
    this.nearbyStatus(this.nearbyNotice?.text, this.nearbyNotice?.retry);
    this.popup.on('close', () => requestAnimationFrame(() => {
      if (!this.disposed) this.nearbyStatus(this.nearbyNotice?.text, this.nearbyNotice?.retry);
    }));
  },
  paintNearby() {
    const places = this.nearbyPlaces.filter(place => this.snapshot.nearby_categories.includes(place.group)
      && !this.snapshot.pins.some(pin => ['activity', 'bookmark'].includes(pin.kind) && pin.name === place.name
        && Math.abs(pin.lat - place.lat) < 0.00001 && Math.abs(pin.lon - place.lon) < 0.00001));
    const groups = [];
    for (const place of places) {
      const position = this.map.project(point(place));
      const group = groups.find(g => Math.hypot(g.position.x - position.x, g.position.y - position.y) < 34);
      if (group) group.places.push(place);
      else groups.push({position, places: [place]});
    }
    for (const group of groups) group.key = group.places.map(place => place.selection).sort().join(',');
    const wanted = new Set(groups.map(group => group.key));
    for (const [key, marker] of this.nearbyMarkers) {
      if (!wanted.has(key)) { marker.remove(); this.nearbyMarkers.delete(key); }
    }
    for (const group of groups) {
      if (this.nearbyMarkers.has(group.key)) continue;
      const place = group.places[0];
      const category = this.snapshot.discovery_categories.find(c => c.key === place.group);
      if (!category) continue;
      const button = element('button', 'activity-map-discovery-pin');
      button.type = 'button';
      button.setAttribute('role', 'button');
      button.style.setProperty('--category-color', category.color);
      if (group.places.length > 1) {
        button.classList.add('is-cluster');
        button.dataset.mapDiscoveryCluster = '';
        button.dataset.mapDiscoveryGroups = [...new Set(group.places.map(p => p.group))].join(' ');
        button.textContent = group.places.length;
        button.title = this.snapshot.labels.nearby_cluster.replace('{count}', group.places.length);
        button.setAttribute('aria-label', button.title);
        if (group.places.some(p => p.group !== place.group)) button.style.setProperty('--category-color', '#475569');
      } else {
        button.dataset.mapDiscovery = place.group;
        button.title = place.name;
        button.setAttribute('aria-label', `${place.name} · ${category.label}`);
        button.innerHTML = `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${category.path}"/></svg>`;
      }
      button.addEventListener('click', event => {
        event.stopPropagation();
        if (this.snapshot.editing) return;
        if (group.places.length === 1) this.inspectPlace({...place, fromNearby: true});
        else if (this.map.getZoom() < 20) this.map.easeTo({center: point(place), zoom: Math.min(20, this.map.getZoom() + 2), duration: 300});
        else this.showNearbyCluster(group.places);
      });
      const marker = new mapboxgl.Marker({element: button}).setLngLat(point(place)).addTo(this.map);
      this.nearbyMarkers.set(group.key, marker);
    }
  },
  showNearbyCluster(places) {
    this.popup?.remove();
    this.popupPlace = null;
    this.popupCluster = places;
    this.popupPinId = null;
    const content = element('div', 'activity-map-popup');
    content.append(element('strong', '', this.snapshot.labels.nearby_places));
    const list = element('div', 'activity-map-cluster-list');
    for (const place of places) {
      const button = element('button', '', place.name);
      button.type = 'button';
      button.addEventListener('click', () => this.inspectPlace({...place, fromNearby: true}));
      list.append(button);
    }
    content.append(list);
    this.popup = new mapboxgl.Popup({offset: 10, maxWidth: '280px'})
      .setLngLat(point(places[0])).setDOMContent(content).addTo(this.map);
    this.watchPopupStatus();
  },
  dayText(day) {
    if (!this.snapshot.start_date) return `${this.snapshot.labels.day} ${day + 1}`;
    const date = new Date(`${this.snapshot.start_date}T12:00:00Z`);
    date.setUTCDate(date.getUTCDate() + day);
    return new Intl.DateTimeFormat(this.snapshot.locale, {day: 'numeric', month: 'short', timeZone: 'UTC'}).format(date);
  },
  fit({includeStations = false} = {}) {
    const itineraryPins = this.snapshot.pins.filter(pin => includeStations || pin.kind === 'activity' || pin.kind === 'hotel');
    const pins = itineraryPins.length ? itineraryPins : this.snapshot.centers.length ? this.snapshot.centers
      : this.snapshot.pins.filter(pin => pin.kind === 'bookmark');
    if (!this.map || !pins.length || this.snapshot.editing) return;
    const bounds = new mapboxgl.LngLatBounds();
    for (const pin of pins) bounds.extend(point(pin));
    this.map.fitBounds(bounds, {padding: {top: 55, left: 45, right: 45, bottom: 85}, maxZoom: 15, duration: 0});
  },
  cancelPlacement() {
    this.placing = null;
    this.el.querySelector('#activity-map-placement').hidden = true;
    if (this.map) this.map.getCanvas().style.cursor = '';
  },

  abortRoutes() {
    for (const controller of this.inflight.values()) controller.abort();
    this.inflight.clear();
  },
  async loadRoutes() {
    if (!this.map || !this.connected || this.disposed || this.snapshot.editing) return;
    const wanted = new Set(this.snapshot.legs.map(signature));
    for (const [key, controller] of this.inflight) {
      if (!wanted.has(key)) { controller.abort(); this.inflight.delete(key); }
    }
    const pending = this.snapshot.legs.filter(leg => leg.from && leg.to && !this.routes.has(signature(leg)) && !this.inflight.has(signature(leg)));
    for (const leg of pending) {
      if (this.routes.has(signature(leg)) || this.inflight.has(signature(leg))) continue;
      if (this.inflight.size >= 3) break;
      const key = signature(leg), controller = new AbortController();
      this.inflight.set(key, controller);
      const token = this.el.dataset.mapboxAccessToken;
      const coordinates = `${leg.from.lon},${leg.from.lat};${leg.to.lon},${leg.to.lat}`;
      const url = new URL(`https://api.mapbox.com/directions/v5/mapbox/${leg.mode}/${coordinates}`);
      url.search = new URLSearchParams({access_token: token, geometries: 'geojson', overview: 'full', steps: 'false'});
      const timeout = setTimeout(() => controller.abort(), 10000);
      try {
        if (leg.from.lat === leg.to.lat && leg.from.lon === leg.to.lon) {
          this.routes.set(key, {distance: 0, duration: 0, geometry: null});
        } else {
          const response = await fetch(url, {signal: controller.signal});
          const body = response.ok ? await response.json() : null;
          const route = body?.routes?.[0];
          this.routes.set(key, route && Number.isFinite(route.distance) && Number.isFinite(route.duration)
            && route.geometry?.type === 'LineString' ? route : {error: true});
        }
      } catch (_error) {
        if (!this.disposed && this.connected && !this.snapshot.editing && this.inflight.get(key) === controller
          && this.snapshot.legs.some(current => signature(current) === key)) this.routes.set(key, {error: true});
      } finally {
        clearTimeout(timeout);
        if (this.inflight.get(key) === controller) this.inflight.delete(key);
        if (!this.disposed) { this.updateLegStatus(); this.paintRoutes(); this.loadRoutes(); }
      }
    }
  },
  updateLegStatus() {
    for (const leg of this.snapshot.legs) {
      const node = this.el.querySelector(`[id="map-leg-status-${leg.id}"]`);
      if (!node) continue;
      const route = this.routes.get(signature(leg));
      const retry = this.el.querySelector(`[data-map-retry="${leg.id}"]`);
      if (retry) retry.hidden = !(route?.error && this.connected && this.map);
      node.textContent = !leg.from || !leg.to ? this.snapshot.labels.missing
        : !this.connected ? this.snapshot.labels.offline
        : !this.map || route?.error ? this.snapshot.labels.failed
        : route ? `${Math.max(0, Math.round(route.duration / 60))} ${this.snapshot.labels.min} · ${new Intl.NumberFormat(this.snapshot.locale, {minimumFractionDigits: 1, maximumFractionDigits: 1}).format(route.distance / 1000)} ${this.snapshot.labels.km}`
        : this.snapshot.labels.loading;
    }
  },
  routeFeatures() {
    const features = this.snapshot.legs.flatMap(leg => {
      const route = this.routes.get(signature(leg));
      return route?.geometry ? [{type: 'Feature', properties: {}, geometry: route.geometry}] : [];
    });
    return {type: 'FeatureCollection', features};
  },
  paintRoutes() {
    if (!this.loaded || !this.map) return;
    this.map.getSource('activity-routes')?.setData(this.routeFeatures());
    this.map.setPaintProperty('activity-routes-lines', 'line-color', this.snapshot.color);
  },
  disconnected() {
    this.connected = false;
    this.localDate = null;
    this.queueNearby();
    this.el.querySelectorAll('[data-map-category]').forEach(button => { button.disabled = true; });
    if (this.popupPlace && this.popup?.isOpen()) this.showPlace(this.popupPlace);
    else if (this.popup?.isOpen() && this.popupPinId?.startsWith('bookmark-')) {
      const pin = this.snapshot.pins.find(pin => pin.id === this.popupPinId);
      if (pin) this.showPopup(pin);
    }
    this.cancelPlacement();
    this.abortRoutes();
    this.updateLegStatus();
  },
  reconnected() {
    const wasConnected = this.connected;
    this.connected = true;
    this.syncViewport();
    this.syncLocalDate();
    this.el.querySelectorAll('[data-map-category]').forEach(button => { button.disabled = !this.snapshot.nearby_available; });
    this.nearbyQueryKey = null;
    this.queueNearby();
    if (!wasConnected && this.popupPlace && this.popup?.isOpen()) this.inspectPlace(this.popupPlace);
    for (const [key, route] of this.routes) if (route.error) this.routes.delete(key);
    this.applySnapshot();
  },
  destroyed() {
    this.disposed = true;
    this.abortRoutes();
    this.resize?.disconnect();
    clearTimeout(this.nearbyTimer);
    for (const marker of this.nearbyMarkers.values()) marker.remove();
    this.popup?.remove();
    this.searchMarker?.remove();
    for (const entry of this.markers.values()) entry.marker.remove();
    this.map?.remove();
    clearInterval(this.localDateTimer);
    document.removeEventListener('visibilitychange', this.syncLocalDate);
    this.compactViewport.removeEventListener('change', this.syncViewport);
    this.el.removeEventListener('click', this.onLocalClick);
    document.removeEventListener('keydown', this.onKey);
    window.removeEventListener('hamster:offline-read-only', this.onConnection);
  },
};
export default {ActivityMap};
