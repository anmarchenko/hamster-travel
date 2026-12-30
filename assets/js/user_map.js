import mapboxgl from 'mapbox-gl';

const VISITED_COUNTRIES_LAYER_ID = 'visited-countries';
const CITIES_SOURCE_ID = 'visited-cities';
const CITIES_LAYER_ID = 'visited-cities';

function parseJsonArray(value) {
  if (!value) {
    return [];
  }

  try {
    const parsed = JSON.parse(value);
    return Array.isArray(parsed) ? parsed : [];
  } catch (_error) {
    return [];
  }
}

function validIso3(code) {
  return typeof code === 'string' && code.trim().length === 3;
}

function validCity(city) {
  return (
    city &&
    typeof city.name === 'string' &&
    typeof city.country_iso === 'string' && /^[a-z]{2}$/i.test(city.country_iso) &&
    typeof city.lat === 'number' &&
    typeof city.lon === 'number'
  );
}

function cityPopup(cityName, countryIso) {
  const iso = countryIso.toUpperCase();
  const REGIONAL_OFFSET = 127_397;
  const flag = document.createElement('a');
  flag.href = `/atlas/${iso}`;
  flag.target = '_blank';
  flag.rel = 'noopener noreferrer';
  flag.className = 'map-city-popup-flag';
  flag.title = new Intl.DisplayNames(document.documentElement.lang || 'en', { type: 'region' }).of(iso);
  flag.setAttribute('aria-label', flag.title);
  flag.textContent = String.fromCodePoint(
    iso.charCodeAt(0) + REGIONAL_OFFSET,
    iso.charCodeAt(1) + REGIONAL_OFFSET,
  );

  const content = document.createElement('span');
  content.className = 'map-city-popup-text';
  content.append(flag, cityName);
  return content;
}

function addCitiesLayer(map) {
  map.addLayer({
    id: CITIES_LAYER_ID,
    type: 'circle',
    source: CITIES_SOURCE_ID,
    paint: {
      'circle-radius': 6,
      'circle-color': '#7c3aed',
      'circle-stroke-width': 2,
      'circle-stroke-color': '#ffffff',
    },
  });

  return CITIES_LAYER_ID;
}

const UserMap = {
  mounted() {
    this.map = null;
    this.popup = null;

    const token = this.el.dataset.mapboxAccessToken;
    const styleUrl = this.el.dataset.mapboxStyleUrl;

    if (!token || !styleUrl) {
      return;
    }

    const countryIso3Codes = parseJsonArray(this.el.dataset.visitedCountryIso3Codes)
      .filter(validIso3)
      .map((code) => code.toUpperCase());

    const visitedCities = parseJsonArray(this.el.dataset.visitedCities).filter(validCity);

    try {
      // Mapbox expects an empty container before map initialization.
      this.el.replaceChildren();
      mapboxgl.accessToken = token;

      this.map = new mapboxgl.Map({
        container: this.el,
        style: styleUrl,
        center: [13.4515, 51.1657],
        minZoom: 2,
        zoom: 2.0000001,
        dragRotate: false,
      });

      this.map.addControl(new mapboxgl.NavigationControl());

      this.map.on('load', () => {
        if (this.map.getLayer(VISITED_COUNTRIES_LAYER_ID)) {
          const filter =
            countryIso3Codes.length > 0
              ? ['in', 'ADM0_A3_IS', ...countryIso3Codes]
              : ['==', 'ADM0_A3_IS', '__none__'];

          this.map.setFilter(VISITED_COUNTRIES_LAYER_ID, filter);
        }

        this.map.addSource(CITIES_SOURCE_ID, {
          type: 'geojson',
          data: {
            type: 'FeatureCollection',
            features: visitedCities.map((city) => ({
              type: 'Feature',
              geometry: {
                type: 'Point',
                coordinates: [city.lon, city.lat],
              },
              properties: {
                name: city.name,
                country_iso: city.country_iso,
              },
            })),
          },
        });

        const citiesLayerId = addCitiesLayer(this.map);

        this.popup = new mapboxgl.Popup({
          closeButton: false,
          focusAfterOpen: false,
          className: 'profile-city-popup',
        });

        // Give the pointer time to cross the gap between a marker and its flag.
        const keepOpen = () => clearTimeout(this.closeTimer);
        const closeSoon = () => {
          keepOpen();
          this.closeTimer = setTimeout(() => this.popup?.remove(), 300);
        };
        const showCity = (event) => {
          const [feature] = event.features || [];

          if (!feature || !this.popup) {
            return;
          }

          keepOpen();
          const content = cityPopup(feature.properties.name, feature.properties.country_iso);
          this.popup
            .setLngLat(feature.geometry.coordinates)
            .setDOMContent(content)
            .addTo(this.map);
          const popup = this.popup.getElement();
          popup.addEventListener('mouseenter', keepOpen);
          popup.addEventListener('mouseleave', closeSoon);
          popup.addEventListener('focusin', keepOpen);
          popup.addEventListener('focusout', closeSoon);
        };

        this.map.on('click', citiesLayerId, showCity);
        this.map.on('mouseenter', citiesLayerId, (event) => {
          this.map.getCanvas().style.cursor = 'pointer';
          showCity(event);
        });
        this.map.on('mouseleave', citiesLayerId, () => {
          this.map.getCanvas().style.cursor = '';
          closeSoon();
        });
      });
    } catch (error) {
      // Keep profile usable if map assets fail to load.
      console.error(error);
    }
  },

  destroyed() {
    clearTimeout(this.closeTimer);
    this.popup?.remove();
    this.map?.remove();
    this.popup = null;
    this.map = null;
  },
};

export default {
  UserMap,
};
