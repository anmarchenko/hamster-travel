const { expect, test } = require('@playwright/test');
test.use({ actionTimeout: 10_000 });

// The real Mapbox SDK renders markers and routes. Provider responses are deterministic.
async function mapProvider(context, options = {}) {
  await context.route('https://maps.example.test/style.json', route => options.failMap
    ? route.abort()
    : route.fulfill({ json: { version: 8, sources: {}, layers: [
      { id: 'background', type: 'background', paint: { 'background-color': '#e5eee4' } },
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
  await pins(page, 'activity').filter({ hasText: '1.1' }).click();
  await expect(page.locator('#activity-map-sidebar-day')).toHaveValue('1');
  await expect(page.locator('[data-map-activity].is-selected')).toContainText('Museum Island');

  await pins(page, 'hotel').first().click();
  await expect(page.locator('.activity-map-popup')).toContainText('Checkout');
  await page.locator('.mapboxgl-popup-close-button').click();
  await pins(page, 'station').first().click();
  await expect(page.locator('.activity-map-popup')).not.toContainText('PRIVATE STATION ADDRESS');
  await page.locator('.mapboxgl-popup-close-button').click();
  await planner.getByRole('button', { name: 'By city', exact: true }).click();
  await expect(pins(page, 'activity')).toHaveCount(3);
  await expect(pins(page, 'station')).toHaveCount(2);
  const airportPin = page.locator('[data-map-pin][aria-label="BER — Berlin Brandenburg Airport"]');
  await expect(airportPin).toHaveCount(1);
  await expect(airportPin).not.toBeInViewport();
  await expect(pins(page, 'activity').first()).toBeInViewport();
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
  await planner.getByRole('button', { name: 'One day', exact: true }).click();
  await expect(pins(page, 'station')).toHaveCount(0);
  await expect(page.locator('#activity-map-day')).toHaveCount(0);
  await expect(page.locator('#activity-map-sidebar-day')).toHaveValue('3');
  await expect(pins(page, 'activity')).toHaveCount(1);
  await expect(pins(page, 'hotel')).toHaveAttribute('aria-label', 'Hamburg hotel');
  await page.locator('#activity-map-sidebar-day').selectOption('1');
  await expect(pins(page, 'activity')).toHaveCount(2);
  await planner.getByRole('button', { name: 'Next day', exact: true }).click();
  await expect(pins(page, 'activity')).toHaveCount(1);
  await expect(pins(page, 'activity')).toHaveAttribute('data-day', '1');
  await planner.getByRole('button', { name: 'Previous day', exact: true }).click();
  await expect(pins(page, 'activity')).toHaveCount(2);
  expect((await snapshot(page)).pins.find(pin => pin.name === 'Museum Island').color).toBe(firstColor);
  await page.getByRole('button', { name: 'Plan as list', exact: true }).click();
  await page.getByRole('button', { name: 'Plan as map', exact: true }).click();
  await expect(planner.getByRole('button', { name: 'All days', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await expect(pins(page, 'activity')).toHaveCount(4);

  const museum = page.locator('[data-map-activity]').filter({ hasText: 'Museum Island' });
  const actions = museum.locator('.activity-map-card-actions');
  const editBox = await actions.getByRole('button', { name: 'Edit activity', exact: true }).boundingBox();
  const pinBox = await actions.getByRole('button', { name: 'Move pin', exact: true }).boundingBox();
  const deleteBox = await actions.getByRole('button', { name: 'Delete', exact: true }).boundingBox();
  expect(pinBox.y).toBeGreaterThanOrEqual(editBox.y + editBox.height);
  expect(deleteBox.y).toBeGreaterThanOrEqual(pinBox.y + pinBox.height);
  expect(pinBox.x).toBe(editBox.x);expect(deleteBox.x).toBe(editBox.x);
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
  await expect(page.locator('[data-map-activity]').filter({ hasText: 'Unscheduled cafe' })).toContainText('No map pin');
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
  await planner.scrollIntoViewIfNeeded();
  await page.screenshot({ path: '/tmp/hamster-map-e2e-desktop.png', animations: 'disabled' });
  await page.evaluate(() => document.documentElement.classList.add('dark'));
  await page.setViewportSize({ width: 390, height: 844 });
  await planner.getByRole('button', { name: 'By city', exact: true }).click();
  await expect(cityTabs).toBeVisible();
  await expect(page.locator('#activity-map-city')).toHaveCount(0);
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
  await expect(cityTabs.getByRole('button', { name: 'Hamburg', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await page.locator('.activity-map-card-main').click();
  await expect(page.locator('[phx-click=map_reorder]')).toHaveCount(0);
  await planner.getByRole('button', { name: 'Expand map', exact: true }).click();
  await expect(planner).toHaveClass(/is-expanded/);
  await page.keyboard.press('Escape');
  await expect(planner).not.toHaveClass(/is-expanded/);
  expect(errors).toEqual([]);

  // A visitor can inspect the public map; write controls remain absent.
  const visitor = await browser.newContext();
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
});
