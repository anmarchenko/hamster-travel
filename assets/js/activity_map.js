import mapboxgl from 'mapbox-gl';

const icons = {
  hotel: 'M3 21V7h18v14M3 12h18M7 7V3h10v4M7 16h3m4 0h3M10 21v-3h4v3',
  station: 'M5 17V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v12H5ZM5 8h14M8 17l-3 5m11-5 3 5M8 13h.01M16 13h.01',
};

function point(value) { return [value.lon, value.lat]; }
function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text != null) node.textContent = text;
  return node;
}
function signature(leg) { return JSON.stringify([leg.from, leg.to, leg.mode]); }

const ActivityMap = {
  mounted() {
    this.map = null;
    this.markers = new Map();
    this.routes = new Map();
    this.inflight = new Map();
    this.connected = !document.body.hasAttribute('data-offline-readonly');
    this.disposed = false;
    this.placing = null;
    this.expanded = false;
    this.popup = null;
    this.readSnapshot();
    this.onFit = () => this.fit({includeStations: true});
    this.onExpand = () => {
      this.expanded = !this.expanded;
      this.el.classList.toggle('is-expanded', this.expanded);
      this.map?.resize();
      this.fit();
    };
    this.onCancel = () => this.cancelPlacement();
    this.onKey = event => {
      if (event.key === 'Escape') {
        this.cancelPlacement();
        if (this.expanded) this.onExpand();
      }
    };
    this.onLocalClick = event => {
      const formTrigger = event.target.closest('[phx-click="map_add"], [phx-click="map_edit"]');
      if (formTrigger) this.formTrigger = formTrigger;
      if (event.target.closest('[data-map-fit]')) this.onFit();
      if (event.target.closest('[data-map-expand]')) this.onExpand();
      if (event.target.closest('[data-map-cancel-place]')) this.onCancel();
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
        this.map.on('moveend', () => this.layoutPins());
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
        if (this.placing == null || !this.connected || !this.snapshot.can_edit) return;
        const id = this.placing;
        this.cancelPlacement();
        this.pushEventTo(this.el, 'map_place', {id: String(id), lat: event.lngLat.lat, lon: event.lngLat.lng});
      });
      this.resize = new ResizeObserver(() => {
        if (!this.map) return;
        const canvas = this.map.getContainer();
        if (!canvas.clientWidth || !canvas.clientHeight || this.snapshot.editing) return;
        const dimensions = `${canvas.clientWidth}:${canvas.clientHeight}`;
        if (dimensions !== this.dimensions) {
          this.dimensions = dimensions;
          this.map.resize();
          if (this.loaded) this.fit();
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
      this.cancelPlacement();
      this.popup?.remove();
      this.abortRoutes();
      return;
    }
    if (!this.map) { this.updateLegStatus(); return; }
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
        const marker = new mapboxgl.Marker({element: button, anchor: 'center'})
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
        marker.on('dragend', () => {
          if (!this.connected || !this.snapshot.can_edit) { marker.setLngLat(point(entry.pin)); return; }
          const next = marker.getLngLat(), old = point(entry.pin);
          this.pushEventTo(this.el, 'map_place', {id: String(entry.pin.entity_id), lat: next.lat, lon: next.lng}, reply => {
            if (!reply.ok) marker.setLngLat(old);
          });
        });
        this.markers.set(pin.id, entry);
      }
      entry.pin = pin;
      entry.marker.setLngLat(point(pin));
      entry.marker.setDraggable(pin.kind === 'activity' && this.snapshot.can_edit && this.connected);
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
      const pin = this.snapshot.pins.find(pin => pin.id === this.popupPinId);
      if (!pin) this.popup.remove();
      else if (JSON.stringify(pin) !== this.popupPinSignature) this.showPopup(pin);
    }
    if (this.snapshot.selected !== this.lastSelected) {
      this.lastSelected = this.snapshot.selected;
      const entry = this.markers.get(this.snapshot.selected);
      if (entry) this.showPopup(entry.pin);
      else this.popup?.remove();
      const card = this.el.querySelector(`[id="map-${this.snapshot.selected}"]`);
      if (card) card.scrollIntoView({block: 'nearest', behavior: 'instant'});
    }
    this.layoutPins();
    this.updateLegStatus();
    this.loadRoutes();
    this.paintRoutes();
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
      entry.marker.setDraggable(entry.pin.kind === 'activity' && this.snapshot.can_edit && this.connected && !displaced);
      if (displaced) {
        const target = this.map.unproject([p.x + chosen.x, p.y + chosen.y]);
        features.push({type: 'Feature', properties: {}, geometry: {type: 'LineString', coordinates: [point(entry.pin), [target.lng, target.lat]]}});
      }
    }
    this.map.getSource('activity-pin-leaders')?.setData({type: 'FeatureCollection', features});
  },

  showPopup(pin) {
    this.popup?.remove();
    this.popupPinId = pin.id;
    this.popupPinSignature = JSON.stringify(pin);
    const content = element('div', 'activity-map-popup');
    if (pin.kind !== 'activity') content.append(element('small', '', this.snapshot.labels[pin.kind]));
    content.append(element('strong', '', pin.name));
    if (pin.address || pin.city) content.append(element('p', '', pin.address || pin.city));
    if (pin.kind === 'hotel') {
      content.append(element('p', '', `${this.snapshot.labels.checkin}: ${this.dayText(pin.start_day)} · ${this.snapshot.labels.checkout}: ${this.dayText(pin.checkout_day)}`));
    }
    this.popup = new mapboxgl.Popup({offset: 22, maxWidth: '280px'})
      .setLngLat(point(pin)).setDOMContent(content).addTo(this.map);
  },
  dayText(day) {
    if (!this.snapshot.start_date) return `${this.snapshot.labels.day} ${day + 1}`;
    const date = new Date(`${this.snapshot.start_date}T12:00:00Z`);
    date.setUTCDate(date.getUTCDate() + day);
    return new Intl.DateTimeFormat(this.snapshot.locale, {day: 'numeric', month: 'short', timeZone: 'UTC'}).format(date);
  },
  fit({includeStations = false} = {}) {
    const itineraryPins = this.snapshot.pins.filter(pin => includeStations || pin.kind === 'activity' || pin.kind === 'hotel');
    const pins = itineraryPins.length ? itineraryPins : this.snapshot.centers;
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
    this.cancelPlacement();
    this.abortRoutes();
    for (const entry of this.markers.values()) entry.marker.setDraggable(false);
    this.updateLegStatus();
  },
  reconnected() {
    this.connected = true;
    for (const [key, route] of this.routes) if (route.error) this.routes.delete(key);
    this.applySnapshot();
  },
  destroyed() {
    this.disposed = true;
    this.abortRoutes();
    this.resize?.disconnect();
    this.popup?.remove();
    for (const entry of this.markers.values()) entry.marker.remove();
    this.map?.remove();
    this.el.removeEventListener('click', this.onLocalClick);
    document.removeEventListener('keydown', this.onKey);
    window.removeEventListener('hamster:offline-read-only', this.onConnection);
  },
};
export default {ActivityMap};
