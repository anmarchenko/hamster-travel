const { devices, expect, test } = require('@playwright/test');
test.use({ actionTimeout: 10_000, timezoneId: 'Asia/Tokyo' });

// The real Mapbox SDK renders markers and routes. Provider responses are deterministic.
async function mapProvider(context, options = {}) {
  await context.route('https://maps.example.test/style.json', route => options.failMap
    ? route.abort()
    : route.fulfill({ json: { version: 8, sources: { places: { type: 'geojson', data: {
      type: 'FeatureCollection', features: [{ type: 'Feature', properties: {
        name: 'Map cafe', name_ru: 'Кафе на карте', maki: 'cafe',
      }, geometry: { type: 'Point', coordinates: [9.9885, 53.547] } }],
    } } }, layers: [
      { id: 'background', type: 'background', paint: { 'background-color': '#e5eee4' } },
      { id: 'poi-label', type: 'circle', source: 'places', paint: { 'circle-radius': 25, 'circle-color': '#64748b' } },
    ] } }));
  await context.route('https://api.mapbox.com/directions/v5/**', async route => {
    if (options.failRoutes) return route.fulfill({ status: 503, json: { message: 'Unavailable' } });
    const coordinates = new URL(route.request().url()).pathname.split('/').pop()
      .split(';').map(pair => pair.split(',').map(Number));
    const driving = route.request().url().includes('/driving/');
    await route.fulfill({ json: { code: 'Ok', routes: [{ distance: driving ? 2400 : 1600,
      duration: driving ? 480 : 1200, geometry: { type: 'LineString', coordinates } }] } });
  });
}

async function login(page, email = process.env.E2E_EMAIL) {
  await page.goto('/users/log_in');
  const csrf = await page.locator('#login-form input[name="_csrf_token"]').getAttribute('value');
  await page.request.post('/users/log_in', { form: {
    _csrf_token: csrf, 'user[email]': email, 'user[password]': process.env.E2E_PASSWORD,
  }, maxRedirects: 0 });
}

const pins = (page, kind) => page.locator(`[data-map-pin][data-kind="${kind}"]`);
const snapshot = page => page.locator('#trip-activity-map').evaluate(el => JSON.parse(el.dataset.snapshot));
async function clickMapPlace(page) {
  const canvas = page.locator('#activity-map-canvas canvas');
  const box = await canvas.boundingBox();
  await canvas.click({ position: { x: box.width / 2, y: box.height / 2 - 15 } });
}

async function expectPlaceLinks(popup, query, googleQuery = query) {
  const google = popup.getByRole('link', { name: 'Google Maps', exact: true });
  const tripadvisor = popup.getByRole('link', { name: 'Tripadvisor', exact: true });
  const googleURL = new URL(await google.getAttribute('href'));
  expect(googleURL.origin + googleURL.pathname).toBe('https://www.google.com/maps/search/');
  expect(googleURL.searchParams.get('api')).toBe('1');
  expect(googleURL.searchParams.get('query')).toBe(googleQuery);
  const tripadvisorURL = new URL(await tripadvisor.getAttribute('href'));
  expect(tripadvisorURL.origin + tripadvisorURL.pathname).toBe('https://www.tripadvisor.com/Search');
  expect(tripadvisorURL.searchParams.get('q')).toBe(query);
  for (const link of [google, tripadvisor]) {
    await expect(link).toHaveAttribute('target', '_blank');
    await expect(link).toHaveAttribute('rel', 'noopener noreferrer');
  }
}

test('map scopes, selection, editing, placement, routing and responsive states', async ({ page, browser }) => {
  test.skip(!process.env.E2E_MAP_TRIP, 'Uses the dedicated map fixture');
  test.setTimeout(75_000);
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  await mapProvider(page.context());
  await login(page);
  await page.setViewportSize({ width: 1440, height: 1000 });
  const url = `/trips/${process.env.E2E_MAP_TRIP}?tab=activities`;
  await page.goto(url);
  await expect(page.locator('[data-phx-main].phx-connected')).toBeAttached();
  await expect(page.locator('#trip-activity-map')).toHaveCount(0);
  await expect(page.locator('[data-activity-id]')).toHaveCount(5);
  await page.getByRole('button', { name: 'Plan as map', exact: true }).click();
  const planner = page.locator('#trip-activity-map');
  await expect(page.locator('#activity-map-canvas')).toHaveAttribute('data-map-ready', 'true');
  await expect(pins(page, 'activity')).toHaveCount(4);
  await expect(pins(page, 'hotel')).toHaveCount(2);
  await expect(pins(page, 'station')).toHaveCount(3);
  await expect(page.locator('[data-map-pin][aria-label="Home airport"], [data-map-pin][aria-label="Home railway station"]')).toHaveCount(0);
  await expect(planner.getByRole('button', { name: 'All days', exact: true })).toHaveAttribute('aria-pressed', 'true');
  const categories = planner.getByRole('group', { name: 'Show places on map', exact: true });
  await expect(page.locator('[data-map-discovery]')).toHaveCount(0);
  await categories.getByRole('button', { name: 'Restaurants', exact: true }).click();
  await expect(page.locator('[data-map-nearby-status]')).toHaveText('Zoom in to find places.');
  await categories.getByRole('button', { name: 'Restaurants', exact: true }).click();
  const firstColor = (await snapshot(page)).pins.find(pin => pin.name === 'Museum Island').color;
  await expect(page.locator('[data-map-hotel-endpoint=start]')).toContainText('Berlin hotel');
  await expect(page.locator('[data-map-hotel-endpoint=end]')).toContainText('Berlin hotel');
  const hotelLegs = page.locator('[data-map-leg-kind=hotel] [data-map-leg-status]');
  await expect(hotelLegs).toHaveCount(2);
  await expect(hotelLegs.first()).toHaveText('20 min · 1.6 km');
  await expect(hotelLegs.last()).toHaveText('Add locations to build this route');
  expect((await snapshot(page)).legs[0].kind).toBe('hotel');
  expect((await snapshot(page)).legs.at(-1).kind).toBe('hotel');
  await expect(page.locator('[data-map-hotel-endpoint]')).not.toContainText(['Start at hotel', 'Return to hotel']);
  await page.locator('[data-map-hotel-endpoint=start] [phx-click=map_hotel_route_mode][phx-value-mode=driving]').click();
  await expect(hotelLegs.first()).toHaveText('8 min · 2.4 km');
  await expect(page.locator('[data-map-hotel-endpoint=end] [phx-value-mode=walking]')).toHaveAttribute('aria-pressed', 'true');
  await expect(page.locator('[data-map-leg-kind=activity] [data-map-leg-status]').first()).toHaveText('20 min · 1.6 km');
  await expect(page.locator('[data-map-leg-kind=activity] [data-map-leg-status]').last()).toHaveText('Add locations to build this route');
  await planner.locator('[phx-click=map_route_mode][phx-value-mode=driving]').first().click();
  await expect(page.locator('[data-map-leg-kind=activity] [data-map-leg-status]').first()).toHaveText('8 min · 2.4 km');

  await planner.getByRole('button', { name: 'Next day', exact: true }).click();
  await expect(page.locator('#activity-map-sidebar-day')).toHaveValue('2');
  await expect(pins(page, 'activity')).toHaveCount(4);
  await expect(page.locator('[data-map-activity]')).toHaveCount(1);
  await expect(hotelLegs).toHaveCount(2);
  await expect(hotelLegs.first()).toHaveText('20 min · 1.6 km');
  await expect(hotelLegs.last()).toHaveText('20 min · 1.6 km');
  await page.locator('[data-map-hotel-endpoint=end] [phx-click=map_hotel_route_mode][phx-value-mode=driving]').click();
  await expect(hotelLegs.last()).toHaveText('8 min · 2.4 km');
  await expect(hotelLegs.first()).toHaveText('20 min · 1.6 km');
  await page.evaluate(() => document.documentElement.classList.add('dark'));
  await page.setViewportSize({ width: 390, height: 844 });
  await page.locator('[data-map-hotel-endpoint=start]').scrollIntoViewIfNeeded();
  await page.screenshot({ path: '/tmp/hamster-hotel-selectors-mobile.png', animations: 'disabled' });
  await page.locator('[data-map-hotel-endpoint=end]').scrollIntoViewIfNeeded();
  await page.screenshot({ path: '/tmp/hamster-hotel-return-mobile.png', animations: 'disabled' });
  await page.evaluate(() => document.documentElement.classList.remove('dark'));
  await page.setViewportSize({ width: 1440, height: 1000 });
  await page.locator('[data-map-pin][aria-label$=": Tiergarten"]').click();
  await expectPlaceLinks(page.locator('.activity-map-popup'), 'Tiergarten', 'Tiergarten 52.5145,13.3501');
  await page.locator('.mapboxgl-popup-close-button').click();
  await pins(page, 'activity').filter({ hasText: '1.1' }).click();
  await expect(page.locator('#activity-map-sidebar-day')).toHaveValue('1');
  await expect(page.locator('[data-map-activity].is-selected')).toContainText('Museum Island');
  await expectPlaceLinks(page.locator('.activity-map-popup'), 'Museum Island, Museum Island, Berlin');
  await page.locator('.mapboxgl-popup-close-button').click();
  await page.locator('[data-map-pin][data-kind="hotel"][aria-label="Berlin hotel"]').click();
  await expect(page.locator('.activity-map-popup')).toContainText('Checkout');
  await expectPlaceLinks(page.locator('.activity-map-popup'), 'Berlin hotel, Hotel street, Berlin');
  await page.locator('.mapboxgl-popup-close-button').click();
  await page.locator('[data-map-pin][data-kind="station"][aria-label="Berlin Central"]').click();
  await expect(page.locator('.activity-map-popup')).not.toContainText('PRIVATE STATION ADDRESS');
  await expectPlaceLinks(page.locator('.activity-map-popup'), 'Berlin Central, Berlin');
  await page.locator('.mapboxgl-popup-close-button').click();
  await planner.getByRole('button', { name: 'By city', exact: true }).click();
  await expect(pins(page, 'activity')).toHaveCount(3);
  await expect(pins(page, 'station')).toHaveCount(2);
  const airportPin = page.locator('[data-map-pin][aria-label="BER — Berlin Brandenburg Airport"]');
  await expect(airportPin).toHaveCount(1);
  await expect(airportPin).not.toBeInViewport();
  await expect(page.locator('[data-map-pin][aria-label$=": Museum Island"]')).toBeInViewport();
  await planner.locator('[data-map-fit]').click();
  await expect(airportPin).toBeInViewport();
  const cityTabs = page.getByRole('group', { name: 'Map city', exact: true });
  await expect(cityTabs.getByRole('button', { name: 'Berlin', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await cityTabs.getByRole('button', { name: 'Hamburg', exact: true }).click();
  await expect(cityTabs.getByRole('button', { name: 'Hamburg', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await expect(pins(page, 'activity')).toHaveCount(1);
  await expect(page.locator('#activity-map-sidebar-day')).toHaveValue('3');
  await expect(pins(page, 'hotel')).toHaveCount(1);
  await expect(pins(page, 'hotel')).toHaveAttribute('aria-label', 'Hamburg hotel');
  await expect(page.locator('[data-map-hotel-endpoint=start]')).toContainText('Hamburg hotel');
  await expect(page.locator('[data-map-hotel-endpoint=end]')).toContainText('Hamburg hotel');
  expect((await snapshot(page)).legs[0].from).toEqual({ lat: 53.55, lon: 10.01 });
  expect((await snapshot(page)).legs.at(-1).to).toEqual({ lat: 53.55, lon: 10.01 });
  await expect(hotelLegs.first()).toHaveText('20 min · 1.6 km');
  await expect(hotelLegs.last()).toHaveText('20 min · 1.6 km');
  await planner.screenshot({ path: '/tmp/hamster-map-current-city-hotel.png', animations: 'disabled' });
  await categories.getByRole('button', { name: 'Bars', exact: true }).click();
  await expect(page.locator('[data-map-nearby-status]')).toHaveText('No places found in this area.');
  await categories.getByRole('button', { name: 'Bars', exact: true }).click();
  await categories.getByRole('button', { name: 'Parks', exact: true }).click();
  await expect(page.locator('[data-map-nearby-status]')).toHaveText('Could not load places.');
  await page.locator('[data-map-nearby-retry]').click();
  await expect(page.locator('[data-map-nearby-status]')).toHaveText('Could not load places.');
  await categories.getByRole('button', { name: 'Parks', exact: true }).click();
  for (const name of ['Restaurants', 'Groceries', 'Cafés', 'Sights', 'Museums']) {
    await categories.getByRole('button', { name, exact: true }).click();
  }
  await expect(page.locator('[data-map-discovery]')).toHaveCount(5);
  await expect(page.locator('#activity-map-nearby-status')).toBeHidden();
  await expect(pins(page, 'activity')).toHaveCount(1);
  await expect(pins(page, 'hotel')).toHaveCount(1);
  await planner.screenshot({ path: '/tmp/hamster-map-categories.png', animations: 'disabled' });
  await page.setViewportSize({ width: 390, height: 844 });
  await page.evaluate(() => document.documentElement.classList.add('dark'));
  await expect.poll(async () => (await snapshot(page)).scope).toBe('day');
  await expect(page.locator('#activity-map-sidebar-day')).toHaveValue('3');
  await categories.scrollIntoViewIfNeeded();
  await expect(page.locator('#activity-map-nearby-status')).toBeHidden();
  await page.screenshot({ path: '/tmp/hamster-map-categories-mobile.png', animations: 'disabled' });
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
  if (await page.locator('[data-map-discovery=groceries]').count() === 0) {
    await page.locator('[data-map-discovery-cluster][data-map-discovery-groups~="groceries"]').click();
    await expect(page.locator('[data-map-discovery=groceries]')).toHaveCount(1);
  }
  await page.locator('[data-map-discovery=groceries]').click();
  const nearbyPopup = page.locator('[data-map-place]');
  await expect(nearbyPopup).toContainText('Harbour market');
  await expect(nearbyPopup).toContainText('Harbour street, Hamburg');
  await expect(nearbyPopup).toContainText('Mon-Sun 08:00-20:00');
  await expectPlaceLinks(nearbyPopup, 'Harbour market, Harbour street, Hamburg');
  await nearbyPopup.getByRole('button', { name: 'Add to day 3', exact: true }).scrollIntoViewIfNeeded();
  await nearbyPopup.getByRole('button', { name: 'Add to day 3', exact: true }).click({ trial: true });
  await expect(page.locator('#activity-map-nearby-status')).toBeHidden();
  await page.screenshot({ path: '/tmp/hamster-map-categories-add-mobile.png', animations: 'disabled' });
  await nearbyPopup.getByRole('button', { name: 'Add to day 3', exact: true }).click();
  const market = page.locator('[data-map-activity]').filter({ hasText: 'Harbour market' });
  await expect(market).toBeVisible();
  await expect(page.locator('#activity-map-editor')).toHaveCount(0);
  await expect(page.locator('[data-map-discovery=groceries]')).toHaveCount(0);
  await page.evaluate(() => document.documentElement.classList.remove('dark'));
  await page.setViewportSize({ width: 1440, height: 1000 });
  await page.reload();
  await expect(market).toBeVisible();
  const savedMarket = (await snapshot(page)).pins.find(pin => pin.name === 'Harbour market');
  expect(savedMarket.day).toBe(2);
  expect(savedMarket.address).toBe('Harbour street, Hamburg');
  expect(savedMarket.lat).toBe(53.546);
  expect(savedMarket.lon).toBe(9.995);
  page.once('dialog', dialog => dialog.accept());
  await market.getByRole('button', { name: 'Delete', exact: true }).click();
  await expect(market).toHaveCount(0);
  await planner.locator('[data-map-fit]').click();
  const search = page.getByRole('combobox', { name: 'Search places', exact: true });
  const routesBeforeBookmark = (await snapshot(page)).legs;
  await search.fill('Map gallery');
  await page.getByRole('option', { name: /Map gallery/ }).click();
  await expect(page.locator('[data-map-place]')).toContainText('Mon-Fri 09:00-18:00');
  await page.getByRole('button', { name: 'Bookmark place', exact: true }).click();
  await expect(pins(page, 'bookmark')).toHaveCount(1);
  await expect(page.locator('[data-map-bookmark]')).toContainText('Opening hours');
  expect((await snapshot(page)).legs).toEqual(routesBeforeBookmark);
  await expect(pins(page, 'activity')).toHaveCount(1);
  await expect(page.locator('[data-map-activity]')).not.toContainText('Map gallery');
  await page.getByRole('button', { name: 'Edit bookmarked place', exact: true }).click();
  const bookmarkForm = page.locator('#bookmarked-place-form');
  await expect(bookmarkForm).toBeVisible();
  await expect(bookmarkForm.locator('input[type=text]')).toHaveCount(2);
  await expect(bookmarkForm.getByRole('combobox', { name: /^Name/ })).toHaveValue('Map gallery');
  await bookmarkForm.getByRole('combobox', { name: /^Name/ }).fill('Bookmarked gallery');
  await bookmarkForm.getByRole('textbox', { name: 'Description', exact: true }).fill('Mon–Fri 09:00–18:00. Visit if we have time. Small exhibitions change monthly.');
  await bookmarkForm.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(bookmarkForm).toHaveCount(0);
  await pins(page, 'bookmark').click();
  await expect(page.locator('[data-map-bookmark]')).toContainText('Visit if we have time.');
  await expectPlaceLinks(page.locator('[data-map-bookmark]'), 'Bookmarked gallery, Gallery street, Hamburg');
  await expect.poll(async()=>{
    const popup=await page.locator('[data-map-bookmark]').boundingBox();
    const map=await page.locator('#activity-map-canvas').boundingBox();
    return popup.y >= map.y && popup.y+popup.height <= map.y+map.height;
  }).toBe(true);
  await planner.screenshot({path:'/tmp/hamster-bookmark-desktop.png', animations:'disabled'});
  await page.setViewportSize({width:390,height:844});
  await page.locator('[phx-click=map_bookmarks_toggle]').scrollIntoViewIfNeeded();
  await page.locator('[phx-click=map_bookmarks_toggle]').click();
  await expect(page.locator('#map-bookmarks-list')).toContainText('Bookmarked gallery');
  const menuBounds=await page.locator('#map-bookmarks-list').boundingBox();
  expect(menuBounds.x).toBeGreaterThanOrEqual(0);
  expect(menuBounds.x+menuBounds.width).toBeLessThanOrEqual(390);
  await page.screenshot({path:'/tmp/hamster-bookmark-mobile.png', animations:'disabled'});
  expect(await page.evaluate(()=>document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
  await page.locator('#map-bookmarks-list .activity-map-bookmark-name').click();
  await expect(page.locator('[data-map-bookmark]')).toContainText('Bookmarked gallery');
  await page.setViewportSize({width:1440,height:1000});
  await page.locator('.mapboxgl-popup-close-button').click();
  await planner.getByRole('button', {name:'One day',exact:true}).click();
  await page.locator('#activity-map-sidebar-day').selectOption('1');
  await expect(pins(page,'bookmark')).toHaveCount(1);
  await page.locator('#activity-map-sidebar-day').selectOption('3');
  await page.getByRole('button',{name:'Plan as list',exact:true}).click();
  await expect(page.getByText('Bookmarked gallery',{exact:true})).toHaveCount(0);
  await page.getByRole('button',{name:'Plan as map',exact:true}).click();
  await planner.getByRole('button',{name:'By city',exact:true}).click();
  await cityTabs.getByRole('button',{name:'Hamburg',exact:true}).click();
  await page.reload();
  await expect(pins(page,'bookmark')).toHaveCount(1);
  const savedBookmark = (await snapshot(page)).pins.find(p=>p.kind==='bookmark');
  expect(savedBookmark.address).toBe('Gallery street, Hamburg');
  expect(savedBookmark.description).toContain('Small exhibitions change monthly.');
  expect(savedBookmark.lat).toBe(53.547);
  await page.locator('[phx-click=map_bookmarks_toggle]').click();
  page.once('dialog',dialog=>dialog.accept());
  await page.locator('#map-bookmarks-list').getByRole('button',{name:'Remove bookmarked place',exact:true}).click();
  await expect(pins(page,'bookmark')).toHaveCount(0);
  await page.locator('#map-bookmarks-list [phx-click=map_new_bookmark]').click();
  await expect(bookmarkForm).toBeVisible();
  await bookmarkForm.getByRole('combobox',{name:/^Name/}).fill('Coffee recommendation');
  await bookmarkForm.getByRole('combobox',{name:'Address',exact:true}).fill('Ask at reception');
  await bookmarkForm.getByRole('textbox',{name:'Description',exact:true}).fill('Check the opening hours. Try the pastries.');
  await bookmarkForm.getByRole('button',{name:'Save',exact:true}).click();
  await expect(bookmarkForm).toHaveCount(0);
  await expect(pins(page,'bookmark')).toHaveCount(0);
  await page.locator('[phx-click=map_bookmarks_toggle]').click();
  await expect(page.locator('#map-bookmarks-list')).toContainText('Coffee recommendation');
  page.once('dialog',dialog=>dialog.accept());
  await page.locator('#map-bookmarks-list').getByRole('button',{name:'Remove bookmarked place',exact:true}).click();
  await expect(page.locator('#map-bookmarks-list [data-bookmark-item]')).toHaveCount(0);
  await page.locator('[phx-click=map_bookmarks_toggle]').click();
  await planner.locator('[data-map-fit]').click();
  await search.fill('error');
  await expect(page.locator('#map-place-search-input')).toContainText('Place search is unavailable. Try again.');
  await search.fill('Only hotels');
  await expect(page.locator('#map-place-search-input')).toContainText('No places found.');
  await search.fill('Map gallery');
  await expect(page.getByRole('option', { name: /Map gallery/ })).toBeVisible();
  await planner.screenshot({ path: '/tmp/hamster-map-search.png', animations: 'disabled' });
  await page.setViewportSize({ width: 390, height: 844 });
  await search.scrollIntoViewIfNeeded();
  await page.screenshot({ path: '/tmp/hamster-map-search-mobile.png', animations: 'disabled' });
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
  await search.press('ArrowDown');
  await search.press('Enter');
  const searchPopup = page.locator('[data-map-place]');
  await expect(searchPopup).toContainText('Map gallery');
  await expect(searchPopup).toContainText('Gallery street, Hamburg');
  await expect(searchPopup).toContainText('Mon-Fri 09:00-18:00');
  await expect(searchPopup.locator('.activity-map-place-website')).toHaveAttribute('href', 'https://gallery.example/');
  await expectPlaceLinks(searchPopup, 'Map gallery, Gallery street, Hamburg');
  await expect(page.locator('.activity-map-search-pin')).toHaveCount(1);
  await searchPopup.getByRole('button', { name: 'Add to day 3', exact: true }).scrollIntoViewIfNeeded();
  await expect.poll(async () => {
    const add = await searchPopup.getByRole('button', { name: 'Add to day 3', exact: true }).boundingBox();
    const map = await page.locator('#activity-map-canvas').boundingBox();
    return add.y + add.height <= map.y + map.height;
  }).toBe(true);
  await page.screenshot({ path: '/tmp/hamster-map-search-details-mobile.png', animations: 'disabled' });
  await searchPopup.getByRole('button', { name: 'Add to day 3', exact: true }).click();
  await expect(page.locator('#activity-map-editor')).toHaveCount(0);
  await expect(page.locator('.activity-map-search-pin')).toHaveCount(0);
  const gallery = page.locator('[data-map-activity]').filter({ hasText: 'Map gallery' });
  await expect(gallery).toBeVisible();
  await page.setViewportSize({ width: 1440, height: 1000 });
  await page.reload();
  await expect(gallery).toBeVisible();
  const savedGallery = (await snapshot(page)).pins.find(pin => pin.name === 'Map gallery');
  expect(savedGallery.day).toBe(2);
  expect(savedGallery.address).toBe('Gallery street, Hamburg');
  expect(savedGallery.lat).toBe(53.547);
  expect(savedGallery.lon).toBe(9.99);
  page.once('dialog', dialog => dialog.accept());
  await gallery.getByRole('button', { name: 'Delete', exact: true }).click();
  await expect(gallery).toHaveCount(0);
  await planner.locator('[data-map-fit]').click();
  await planner.getByRole('button', { name: 'One day', exact: true }).click();
  await expect(pins(page, 'station')).toHaveCount(0);
  await expect(page.locator('#activity-map-day')).toHaveCount(0);
  await expect(page.locator('#activity-map-sidebar-day')).toHaveValue('3');
  await expect(pins(page, 'activity')).toHaveCount(1);
  await expect(pins(page, 'hotel')).toHaveAttribute('aria-label', 'Hamburg hotel');
  await clickMapPlace(page);
  const placePopup = page.locator('[data-map-place]');
  await expect(placePopup).toContainText('Map cafe');
  await expect(placePopup).toContainText('Cafe');
  await expect(placePopup).toContainText('Fetched cafe street, Hamburg');
  await expect(placePopup).toContainText('Mon-Fri 09:00-18:00');
  await expect(placePopup.locator('.activity-map-place-website')).toHaveAttribute('href', 'https://cafe.example/');
  await expectPlaceLinks(placePopup, 'Map cafe, Fetched cafe street, Hamburg');
  for (const name of ['Google Maps', 'Tripadvisor']) {
    const link = placePopup.getByRole('link', { name, exact: true });
    const href = await link.getAttribute('href');
    await page.context().route(href, route => route.fulfill({ contentType: 'text/html', body: '<title>External search</title>' }));
    const opened = page.waitForEvent('popup');
    await link.focus();
    await page.keyboard.press('Enter');
    const tab = await opened;
    await tab.waitForLoadState('domcontentloaded');
    expect(tab.url()).toBe(href);
    await tab.close();
  }
  await page.screenshot({ path: '/tmp/hamster-map-place-popup.png', animations: 'disabled' });
  await page.setViewportSize({ width: 390, height: 844 });
  await placePopup.scrollIntoViewIfNeeded();
  const popupBounds = await placePopup.boundingBox();
  for (const link of await placePopup.locator('.activity-map-place-links a').all()) {
    const bounds = await link.boundingBox();
    expect(bounds.x - 4).toBeGreaterThanOrEqual(popupBounds.x);
    expect(bounds.x + bounds.width + 4).toBeLessThanOrEqual(popupBounds.x + popupBounds.width);
  }
  await placePopup.getByRole('button', { name: 'Add to day 3', exact: true }).scrollIntoViewIfNeeded();
  await expect(placePopup.getByRole('button', { name: 'Add to day 3', exact: true })).toBeInViewport();
  await placePopup.getByRole('button', { name: 'Add to day 3', exact: true }).click({ trial: true });
  await page.screenshot({ path: '/tmp/hamster-map-place-popup-mobile.png', animations: 'disabled' });
  await page.setViewportSize({ width: 1440, height: 1000 });
  await placePopup.getByRole('button', { name: 'Add to day 3', exact: true }).focus();
  await page.keyboard.press('Enter');
  await expect(page.locator('#activity-map-editor')).toHaveCount(0);
  const addedPlace = page.locator('[data-map-activity]').filter({ hasText: 'Map cafe' });
  await expect(addedPlace).toBeVisible();
  await page.reload();
  await expect(addedPlace).toBeVisible();
  const savedPlace = (await snapshot(page)).pins.find(pin => pin.kind === 'activity' && pin.name === 'Map cafe');
  expect(savedPlace.day).toBe(2);
  expect(savedPlace.address).toBe("Fetched cafe street, Hamburg");
  expect(savedPlace.lat).toBeCloseTo(53.547, 4);
  expect(savedPlace.lon).toBeCloseTo(9.9885, 4);
  page.once('dialog', dialog => dialog.accept());
  await addedPlace.getByRole('button', { name: 'Delete', exact: true }).click();
  await expect(addedPlace).toHaveCount(0);
  await page.locator('#activity-map-sidebar-day').selectOption('1');
  await expect(pins(page, 'activity')).toHaveCount(2);
  await planner.getByRole('button', { name: 'Next day', exact: true }).click();
  await expect(pins(page, 'activity')).toHaveCount(1);
  await expect(pins(page, 'activity')).toHaveAttribute('data-day', '1');

  const tiergarten = (await snapshot(page)).pins.find(pin => pin.name === 'Tiergarten');
  const originalPoint = { lat: tiergarten.lat, lon: tiergarten.lon };
  const tiergartenPin = page.locator(`[data-map-pin="${tiergarten.id}"]`);
  await tiergartenPin.scrollIntoViewIfNeeded();
  const markerBounds = await tiergartenPin.boundingBox();
  const start = { x: markerBounds.x + markerBounds.width / 2, y: markerBounds.y + markerBounds.height / 2 };
  await page.mouse.move(start.x, start.y);
  await page.mouse.down();
  await page.mouse.move(start.x + 65, start.y + 35, { steps: 10 });
  await page.mouse.up();
  await page.waitForTimeout(300);
  await page.reload();
  await expect(page.locator('#activity-map-canvas')).toHaveAttribute('data-map-ready', 'true');
  const afterDrag = (await snapshot(page)).pins.find(pin => pin.id === tiergarten.id);
  expect({ lat: afterDrag.lat, lon: afterDrag.lon }).toEqual(originalPoint);

  await page.setViewportSize({ width: 390, height: 844 });
  await tiergartenPin.scrollIntoViewIfNeeded();
  const touchBounds = await tiergartenPin.boundingBox();
  const touchStart = { x: touchBounds.x + touchBounds.width / 2, y: touchBounds.y + touchBounds.height / 2 };
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [touchStart] });
  for (let step = 1; step <= 8; step++) {
    await cdp.send('Input.dispatchTouchEvent', {
      type: 'touchMove', touchPoints: [{ x: touchStart.x + 60 * step / 8, y: touchStart.y + 25 * step / 8 }],
    });
  }
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  await cdp.detach();
  await page.waitForTimeout(300);
  await page.reload();
  await expect(page.locator('#activity-map-canvas')).toHaveAttribute('data-map-ready', 'true');
  const afterTouch = (await snapshot(page)).pins.find(pin => pin.id === tiergarten.id);
  expect({ lat: afterTouch.lat, lon: afterTouch.lon }).toEqual(originalPoint);

  const tiergartenCard = page.locator('[data-map-activity]').filter({ hasText: 'Tiergarten' });
  await tiergartenCard.getByRole('button', { name: 'Move pin', exact: true }).click();
  await expect(page.locator('#activity-map-placement')).toBeInViewport();
  await page.screenshot({ path: '/tmp/hamster-button-pin-mobile.png', animations: 'disabled' });
  await page.keyboard.press('Escape');
  await expect(page.locator('#activity-map-placement')).toBeHidden();
  await page.setViewportSize({ width: 1440, height: 1000 });
  await tiergartenCard.getByRole('button', { name: 'Move pin', exact: true }).click();
  await page.screenshot({ path: '/tmp/hamster-button-pin-desktop.png', animations: 'disabled' });
  await page.locator('#activity-map-canvas canvas').click({ position: { x: 180, y: 170 } });
  await expect(page.locator('#activity-map-placement')).toBeHidden();
  await expect.poll(async () => {
    const pin = (await snapshot(page)).pins.find(pin => pin.id === tiergarten.id);
    return { lat: pin.lat, lon: pin.lon };
  }).not.toEqual(originalPoint);
  const moved = (await snapshot(page)).pins.find(pin => pin.id === tiergarten.id);
  await page.reload();
  await expect(page.locator('#activity-map-canvas')).toHaveAttribute('data-map-ready', 'true');
  const afterReload = (await snapshot(page)).pins.find(pin => pin.id === tiergarten.id);
  expect({ lat: afterReload.lat, lon: afterReload.lon }).toEqual({ lat: moved.lat, lon: moved.lon });

  const dayPicker = page.locator('#map-move-activity-modal');
  await tiergartenCard.getByRole('button', { name: 'Move to day', exact: true }).click();
  await expect(page.locator('#map-move-activity-modal-container')).toBeVisible();
  await expect(dayPicker).toContainText('Tiergarten');
  await expect(dayPicker.locator('[data-day-index="1"]')).toBeDisabled();
  await page.screenshot({ path: '/tmp/hamster-activity-move-day-desktop.png', animations: 'disabled' });
  await dayPicker.locator('[data-day-index="2"]').click();
  await expect(dayPicker).toHaveCount(0);
  await expect(tiergartenCard).toHaveCount(0);
  await expect(page.locator('#activity-map-sidebar-day')).toHaveValue('2');
  await page.locator('#activity-map-sidebar-day').selectOption('3');
  await expect(page.locator('.activity-map-card-main strong')).toHaveText(['Harbour', 'Tiergarten']);
  expect((await snapshot(page)).pins.find(pin => pin.id === tiergarten.id).day).toBe(2);

  await page.setViewportSize({ width: 390, height: 844 });
  await page.evaluate(() => document.documentElement.classList.add('dark'));
  await tiergartenCard.getByRole('button', { name: 'Move to day', exact: true }).click();
  await expect(dayPicker.locator('[data-day-index="2"]')).toBeDisabled();
  await expect(page.locator('#map-move-activity-modal-container')).toBeVisible();
  const dialogBounds = await page.getByRole('dialog', { name: 'Move to day', exact: true }).boundingBox();
  expect(dialogBounds.x).toBeGreaterThanOrEqual(0);
  expect(dialogBounds.x + dialogBounds.width).toBeLessThanOrEqual(390);
  await page.screenshot({ path: '/tmp/hamster-activity-move-day-mobile-dark.png', animations: 'disabled' });
  await page.keyboard.press('Escape');
  await expect(dayPicker).toHaveCount(0);
  await expect(tiergartenCard).toBeVisible();
  await page.evaluate(() => document.documentElement.classList.remove('dark'));
  await page.setViewportSize({ width: 1440, height: 1000 });
  await planner.getByRole('button', { name: 'Expand map', exact: true }).click();
  await tiergartenCard.getByRole('button', { name: 'Move to day', exact: true }).click();
  await expect(dayPicker.locator('[role="dialog"]')).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(dayPicker).toHaveCount(0);
  await expect(planner).toHaveClass(/is-expanded/);
  await tiergartenCard.getByRole('button', { name: 'Move to day', exact: true }).click();
  await dayPicker.locator('[data-day-index="1"]').click();
  await expect(dayPicker).toHaveCount(0);
  await expect(tiergartenCard).toHaveCount(0);
  await page.keyboard.press('Escape');
  await expect(planner).not.toHaveClass(/is-expanded/);
  await page.locator('#activity-map-sidebar-day').selectOption('2');
  await expect(tiergartenCard).toBeVisible();
  expect((await snapshot(page)).pins.find(pin => pin.id === tiergarten.id).lat).toBe(moved.lat);

  await page.getByRole('button', { name: 'Plan as list', exact: true }).click();
  const listTiergarten = page.locator(`[data-activity-id="${tiergarten.entity_id}"]`);
  await listTiergarten.getByRole('button', { name: 'Move to day', exact: true }).click();
  await expect(page.getByRole('dialog', { name: 'Move to day', exact: true })).toContainText('Tiergarten');
  await page.keyboard.press('Escape');
  await expect(page.getByRole('dialog', { name: 'Move to day', exact: true })).toHaveCount(0);
  await page.getByRole('button', { name: 'Plan as map', exact: true }).click();
  await planner.getByRole('button', { name: 'One day', exact: true }).click();
  await page.locator('#activity-map-sidebar-day').selectOption('2');

  await planner.getByRole('button', { name: 'Previous day', exact: true }).click();
  await expect(pins(page, 'activity')).toHaveCount(2);
  expect((await snapshot(page)).pins.find(pin => pin.name === 'Museum Island').color).toBe(firstColor);
  await page.getByRole('button', { name: 'Plan as list', exact: true }).click();
  await page.getByRole('button', { name: 'Plan as map', exact: true }).click();
  await expect(planner.getByRole('button', { name: 'All days', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await expect(pins(page, 'activity')).toHaveCount(4);

  const museum = page.locator('[data-map-activity]').filter({ hasText: 'Museum Island' });
  const actions = museum.locator('.activity-map-card-actions');
  await expect(planner.locator('[data-photo-upload-button]')).toHaveCount(0);
  const editBox = await actions.getByRole('button', { name: 'Edit activity', exact: true }).boundingBox();
  const pinBox = await actions.getByRole('button', { name: 'Move pin', exact: true }).boundingBox();
  const calendarBox = await actions.getByRole('button', { name: 'Move to day', exact: true }).boundingBox();
  const deleteBox = await actions.getByRole('button', { name: 'Delete', exact: true }).boundingBox();
  expect(pinBox.x).toBeGreaterThanOrEqual(editBox.x + editBox.width);
  expect(calendarBox.x).toBeGreaterThanOrEqual(pinBox.x + pinBox.width);
  expect(deleteBox.x).toBeGreaterThanOrEqual(calendarBox.x + calendarBox.width);
  const cardBox = await museum.boundingBox();
  expect(deleteBox.y + deleteBox.height).toBeLessThanOrEqual(cardBox.y + cardBox.height);
  expect(pinBox.y).toBe(editBox.y);expect(deleteBox.y).toBe(editBox.y);
  const addressBox = await museum.locator('.activity-map-address').first().boundingBox();
  expect(editBox.y).toBeGreaterThanOrEqual(addressBox.y + addressBox.height);
  const compactHeight = (await museum.boundingBox()).height;
  await museum.locator('.activity-map-card-main').click();
  await expect(museum).toHaveClass(/is-selected/);
  expect((await museum.boundingBox()).height).toBe(compactHeight);
  await expect(museum).not.toContainText('A very nice museum');
  await expect(museum.locator('.activity-map-details')).toHaveCount(0);
  await expect(museum.getByRole('button', { name: 'Move activity down', exact: true })).toBeVisible();
  const up = museum.getByRole('button', { name: 'Move activity up', exact: true });
  const down = museum.getByRole('button', { name: 'Move activity down', exact: true });
  await expect(up).toHaveCount(0);
  await down.click();
  await expect(page.locator('.activity-map-card-main strong')).toHaveText(['Brandenburg Gate', 'Museum Island', 'Family walk']);
  expect((await snapshot(page)).legs[0].to).toEqual({ lat: 52.5163, lon: 13.3777 });
  await expect(hotelLegs.first()).toHaveText('20 min · 1.6 km');
  await expect(up).toBeVisible();
  const numberBox = await museum.locator('.activity-map-stop').boundingBox();
  const upBox = await up.boundingBox(), downBox = await down.boundingBox();
  expect(upBox.y).toBeGreaterThanOrEqual(numberBox.y + numberBox.height);
  expect(downBox.y).toBeGreaterThanOrEqual(upBox.y + upBox.height);
  expect(Math.abs(upBox.x + upBox.width / 2 - numberBox.x - numberBox.width / 2)).toBeLessThan(2);
  await down.click();
  await expect(page.locator('.activity-map-card-main strong')).toHaveText(['Brandenburg Gate', 'Family walk', 'Museum Island']);
  await expect(down).toHaveCount(0);
  await up.click();
  await up.click();
  await expect(page.locator('.activity-map-card-main strong')).toHaveText(['Museum Island', 'Brandenburg Gate', 'Family walk']);
  await expect(up).toHaveCount(0);
  const canvas = await page.locator('#activity-map-canvas canvas').elementHandle();
  const form = page.locator('form[id^=activity-form-]');
  await museum.getByRole('button', { name: 'Edit activity', exact: true }).click();
  await expect(page.locator('#activity-map-editor')).toBeVisible();
  await expect(page.locator('#activity-map-view')).toBeHidden();
  await expect(page.locator('.activity-map-sidebar')).toBeVisible();
  await expect(page.locator('#activity-map-form-modal')).toHaveCount(0);
  expect((await form.locator('input[name="activity[name]"]').boundingBox()).width).toBeGreaterThan(180);
  await form.locator('input[name="activity[name]"]').fill('Discarded edit');
  await form.getByRole('button', { name: 'Cancel', exact: true }).filter({ visible: true }).click();
  await expect(page.locator('#activity-map-view')).toBeVisible();
  await expect(museum).toContainText('Museum Island');
  expect(await canvas.evaluate(el => el.isConnected)).toBe(true);
  await museum.getByRole('button', { name: 'Edit activity', exact: true }).click();
  await page.screenshot({ path: '/tmp/hamster-map-form-e2e-desktop.png', animations: 'disabled' });
  await expect(form.locator('input[name*=lat],input[name*=lon],input[name*=manual_location]')).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Plan as list', exact: true })).toBeDisabled();
  await form.locator('input[name="activity[name]"]').fill('Museum Island edited');
  await form.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(form).toHaveCount(0);
  await expect(museum).toContainText('Museum Island edited');
  await expect(page.locator('#activity-map-view')).toBeVisible();
  expect(await canvas.evaluate(el => el.isConnected)).toBe(true);

  await planner.getByRole('button', { name: 'Add activity', exact: true }).click();
  await form.locator('input[name="activity[name]"]').fill('Unscheduled cafe');
  await form.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(form).toHaveCount(0);
  const unscheduled = page.locator('[data-map-activity]').filter({ hasText: 'Unscheduled cafe' });
  await expect(unscheduled).toContainText('No map pin');
  await expect(unscheduled.locator('.activity-map-price')).toHaveCount(0);
  await planner.getByRole('button', { name: 'Add activity', exact: true }).click();
  await form.locator('input[name="activity[name]"]').fill('Temporary stop');
  await form.getByRole('button', { name: 'Save', exact: true }).click();
  const temporary = page.locator('[data-map-activity]').filter({ hasText: 'Temporary stop' });
  await expect(temporary.getByRole('button', { name: 'Delete', exact: true })).toBeVisible();
  page.once('dialog', dialog => dialog.dismiss());
  await temporary.getByRole('button', { name: 'Delete', exact: true }).click();
  await expect(temporary).toHaveCount(1);
  const selectedBeforeDelete = (await snapshot(page)).selected;
  page.once('dialog', dialog => dialog.accept());
  await temporary.getByRole('button', { name: 'Delete', exact: true }).click();
  await expect(temporary).toHaveCount(0);
  expect((await snapshot(page)).selected).toBe(selectedBeforeDelete);
  const walk = page.locator('[data-map-activity]').filter({ hasText: 'Family walk' });
  await walk.getByRole('button', { name: 'Place on map', exact: true }).click();
  await expect(page.locator('#activity-map-placement')).toBeVisible();
  await page.locator('#activity-map-canvas canvas').click({ position: { x: 180, y: 170 } });
  await expect(pins(page, 'activity')).toHaveCount(5);
  await expect(walk).not.toContainText('No map pin');
  await page.reload();
  await expect(page.locator('#activity-map-canvas')).toHaveAttribute('data-map-ready', 'true');
  await expect(planner.locator('[phx-click=map_route_mode][phx-value-mode=driving]').first()).toHaveAttribute('aria-pressed', 'true');
  await expect(page.locator('[data-map-hotel-endpoint=start] [phx-click=map_hotel_route_mode][phx-value-mode=driving]')).toHaveAttribute('aria-pressed', 'true');
  await page.context().setOffline(true);
  await expect(page.locator('body')).toHaveAttribute('data-offline-readonly', '');
  await expect(page.locator('[data-map-leg-kind=activity] [data-map-leg-status]').first()).toHaveText('Reconnect to load routes');
  expect(await planner.locator('[phx-click=map_add]').evaluate(el => !!el.closest('[inert]'))).toBe(true);
  await expect(pins(page, 'activity')).toHaveCount(5);
  await page.context().setOffline(false);
  await expect(page.locator('body')).not.toHaveAttribute('data-offline-readonly', '');
  await expect(page.locator('[data-map-leg-kind=activity] [data-map-leg-status]').first()).toHaveText('8 min · 2.4 km');
  for (const name of ['Fit', 'Expand map', 'Export map']) {
    await expect(planner.getByRole('button', { name, exact: true })).toHaveText('');
  }
  await expect(planner.getByRole('button', { name: 'Bookmarks', exact: true })).toHaveText('0');
  await planner.scrollIntoViewIfNeeded();
  await page.screenshot({ path: '/tmp/hamster-map-e2e-desktop.png', animations: 'disabled' });
  await page.evaluate(() => document.documentElement.classList.add('dark'));
  await page.setViewportSize({ width: 390, height: 844 });
  await expect.poll(async () => (await snapshot(page)).scope).toBe('day');
  await expect(planner.getByRole('group', { name: 'Map display' })).toBeHidden();
  await expect(page.locator('.activity-map-legend')).toHaveCount(0);
  await expect(pins(page, 'activity')).toHaveCount(3);
  const dayPickerBox = await page.locator('#activity-map-sidebar-day').boundingBox();
  const mapBox = await page.locator('#activity-map-canvas').boundingBox();
  expect(dayPickerBox.y).toBeLessThan(mapBox.y);
  expect(mapBox.height).toBe(440);

  const museumTitle = museum.locator('.activity-map-card-title');
  await expect(museumTitle.locator('.activity-map-price')).toHaveText('€2,000.00');
  const nameBox = await museumTitle.locator('strong').boundingBox();
  const priceBox = await museumTitle.locator('.activity-map-price').boundingBox();
  expect(priceBox.x).toBeGreaterThanOrEqual(nameBox.x + nameBox.width);
  expect(Math.abs(priceBox.y - nameBox.y)).toBeLessThan(5);

  const mobileActions = await museum.locator('.activity-map-card-toolbar :is(a, button)').evaluateAll(controls =>
    controls.map(control => {
      const { top, width, height } = control.getBoundingClientRect();
      return { top, width, height };
    })
  );
  expect(mobileActions).toHaveLength(6);
  expect(new Set(mobileActions.map(({ top }) => top)).size).toBe(1);
  expect(mobileActions.every(({ width, height }) => width >= 44 && height >= 44)).toBe(true);

  await page.context().grantPermissions(['clipboard-read', 'clipboard-write']);
  const museumPin = pins(page, 'activity').filter({ hasText: /^1$/ });
  await museumPin.click();
  const popup = page.locator('.activity-map-popup');
  const notification = page.locator('#app-notification > span');
  await popup.getByRole('button', { name: 'Copy address', exact: true }).click();
  await expect(notification).toBeVisible();
  await expect(notification).toHaveText('Address copied');
  await expect(popup).not.toContainText('Address copied');
  expect(await page.evaluate(() => navigator.clipboard.readText())).toBe('Museum Island, Berlin');
  const transit = new URL(await popup.getByRole('link', { name: 'Transit in Google Maps' }).getAttribute('href'));
  expect(transit.pathname).toBe('/maps/dir/');
  expect(transit.searchParams.get('travelmode')).toBe('transit');
  expect(transit.searchParams.get('destination')).toBe('52.516,13.402');
  expect(transit.searchParams.has('origin')).toBe(false);
  await page.screenshot({ path: '/tmp/hamster-mobile-map-transit.png', animations: 'disabled' });
  await page.locator('.mapboxgl-popup-close-button').click();
  await expect(notification).toBeHidden();
  const cardHeight = (await museum.boundingBox()).height;
  const copyAddress = museum.getByRole('button', { name: 'Copy address', exact: true });
  await copyAddress.click();
  await expect(notification).toHaveText('Address copied');
  expect((await museum.boundingBox()).height).toBe(cardHeight);
  await page.evaluate(() => {
    navigator.clipboard.writeText = () => Promise.reject(new Error('Clipboard unavailable'));
  });
  await copyAddress.click();
  await expect(notification).toHaveText('Could not copy address');
  await page.evaluate(() => { delete navigator.clipboard.writeText; });
  const today = planner.getByRole('button', { name: 'Today', exact: true });
  await expect(today).toHaveCount(0);
  await page.clock.setFixedTime(new Date('2023-06-12T16:30:00Z'));
  await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')));
  await expect(today).toBeVisible();
  await today.click();
  await expect(page.locator('#activity-map-sidebar-day')).toHaveValue('2');
  await expect(today).toHaveAttribute('aria-current', 'date');
  await expect(pins(page, 'activity')).toHaveCount(1);
  const phone = devices['iPhone 16 Plus'];
  const mapCanvas = page.locator('#activity-map-canvas');
  await page.setViewportSize(phone.viewport);
  await expect(mapCanvas).toHaveCSS('height', '440px');
  await today.scrollIntoViewIfNeeded();
  await page.screenshot({ path: '/tmp/hamster-map-today-mobile.png', animations: 'disabled' });

  const dayPinDistance = () => mapCanvas.evaluate(canvas => {
    const activity = canvas.querySelector('[data-kind="activity"]').getBoundingClientRect();
    const hotel = canvas.querySelector('[data-kind="hotel"]').getBoundingClientRect();
    return Math.hypot(activity.x - hotel.x, activity.y - hotel.y);
  });
  const fittedDistance = await dayPinDistance();
  await planner.locator('.mapboxgl-ctrl-zoom-in').click();
  await expect.poll(dayPinDistance).toBeGreaterThan(fittedDistance * 1.8);

  // The available viewport height changes when the mobile browser controls move.
  await page.evaluate(() => window.scrollBy(0, 100));
  await page.setViewportSize(phone.screen);
  await expect(mapCanvas).toHaveCSS('height', '440px');
  expect(await dayPinDistance()).toBeGreaterThan(fittedDistance * 1.5);

  await page.setViewportSize({ width: 390, height: 844 });
  await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
  expect(await dayPinDistance()).toBeGreaterThan(fittedDistance * 1.5);
  await planner.getByRole('button', { name: 'Fit', exact: true }).click();
  await expect.poll(dayPinDistance).toBeLessThan(fittedDistance * 1.1);

  await page.locator('#activity-map-sidebar-day').selectOption('3');
  await expect(pins(page, 'activity')).toHaveCount(1);
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
  await page.locator('.activity-map-panel').scrollIntoViewIfNeeded();
  await page.screenshot({ path: '/tmp/hamster-map-e2e-mobile-dark.png', animations: 'disabled' });
  await planner.getByRole('button', { name: 'Add activity', exact: true }).click();
  await expect(page.locator('#activity-map-view')).toBeHidden();
  await expect(page.locator('#activity-map-editor')).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
  await page.locator('#activity-map-editor').scrollIntoViewIfNeeded();
  await page.screenshot({ path: '/tmp/hamster-map-form-e2e-mobile-dark.png', animations: 'disabled' });
  await form.getByRole('button', { name: 'Cancel', exact: true }).filter({ visible: true }).click();
  await expect(page.locator('#activity-map-view')).toBeVisible();
  await expect(page.locator('#activity-map-sidebar-day')).toHaveValue('3');
  await page.locator('.activity-map-card-main').click();
  await expect(page.locator('[phx-click=map_reorder]')).toHaveCount(0);
  await expect(planner.locator('[data-map-expand]')).toBeHidden();
  await expect(planner).not.toHaveClass(/is-expanded/);
  expect(errors).toEqual([]);

  // A visitor can inspect the public map; write controls remain absent.
  const visitor = await browser.newContext({ viewport: { width: 1440, height: 1000 } });
  try {
    const failure = { failRoutes: true };
    await mapProvider(visitor, failure);
    const readOnly = await visitor.newPage();
    await login(readOnly, process.env.E2E_MAP_READER_EMAIL);
    await readOnly.goto(`${url}&view=map`);
    await expect(pins(readOnly, 'activity')).toHaveCount(5);
    await expect(readOnly.locator('[phx-click=map_add], [phx-click=map_edit]')).toHaveCount(0);
    await expect(readOnly.locator('[data-map-leg-kind=activity] [data-map-leg-status]').first()).toHaveText('Route unavailable');
    failure.failRoutes = false;
    await readOnly.locator('[data-map-leg-kind=hotel] [data-map-retry]').first().click();
    await expect(readOnly.locator('[data-map-leg-kind=hotel] [data-map-leg-status]').first()).toHaveText('8 min · 2.4 km');
    await readOnly.locator('[data-map-leg-kind=activity] [data-map-retry]').first().click();
    await expect(readOnly.locator('[data-map-leg-kind=activity] [data-map-leg-status]').first()).toHaveText('8 min · 2.4 km');
  } finally { await visitor.close(); }

  const unavailable = await browser.newContext({ storageState: await page.context().storageState() });
  try {
    await mapProvider(unavailable, { failMap: true });
    const fallback = await unavailable.newPage();
    await fallback.goto(`${url}&view=map`);
    await expect(fallback.locator('#activity-map-message')).toContainText('Map is unavailable');
    await expect(fallback.locator('[data-map-activity]')).toHaveCount(4);
    await fallback.getByRole('button', { name: 'Plan as list', exact: true }).click();
    await expect(fallback.locator('[data-activity-id]')).toHaveCount(6);
  } finally { await unavailable.close(); }

  await page.goto(`${url}&view=map&scope=day&day=1`);
  await page.locator('[data-locale-switch][data-target-locale="ru"]').click();
  await expect(page.locator('html')).toHaveAttribute('lang', 'ru');
  const hotel = page.locator('[data-map-hotel-endpoint=start]');
  await expect(hotel.getByRole('link', { name: 'Общественный транспорт в Google Картах' })).toBeVisible();
  await expect(hotel.getByRole('button', { name: 'Копировать адрес' })).toBeVisible();
  await expect(hotel.locator('[data-map-leg-status]')).toContainText('км');
  await hotel.evaluate(el => el.scrollIntoView({ block: 'start' }));
  await page.screenshot({ path: '/tmp/hamster-map-itinerary-compact-ru.png', animations: 'disabled' });
  await page.setViewportSize({ width: 320, height: 700 });
  await expect(museum.getByRole('button', { name: 'Копировать адрес' })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320);

});
