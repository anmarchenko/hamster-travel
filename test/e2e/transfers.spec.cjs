const { expect, test } = require('@playwright/test');

test('transfer station names support search, editing and free text across modes', async ({ page, browser }) => {
  test.skip(!process.env.E2E_PLACES_TRIP, 'Uses the dedicated mocked Places server');
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  await page.goto('/users/log_in');
  const csrf = await page.locator('#login-form input[name="_csrf_token"]').getAttribute('value');
  await page.request.post('/users/log_in', { form: {
    _csrf_token: csrf, 'user[email]': process.env.E2E_EMAIL, 'user[password]': process.env.E2E_PASSWORD,
  }, maxRedirects: 0 });
  await page.goto(`/trips/${process.env.E2E_PLACES_TRIP}?tab=itinerary`);
  await expect(page.locator('[data-phx-main].phx-connected')).toBeAttached();
  const form = page.locator('form[id^=transfer-form-]');
  const from = form.locator('input[name="transfer[departure_station]"]');
  const to = form.locator('input[name="transfer[arrival_station]"]');
  const mode = form.locator('select[name="transfer[transport_mode]"]');
  const save = form.getByRole('button', { name: 'Save', exact: true });
  const fromRoot = form.locator('[id^=transfer-departure-station-][phx-hook]');
  const toRoot = form.locator('[id^=transfer-arrival-station-][phx-hook]');
  const add = page.getByRole('link', { name: 'Add transfer', exact: true }).filter({ visible: true }).first();
  async function city(endpoint, query) {
    const root = form.locator(`[id^="${endpoint}-city-input-"][id$="-live-select"]`);
    await root.locator('input[type=text]').fill(query);
    const option = root.locator('[data-idx]').filter({ hasText: query }).first();
    await expect(option.locator('img')).toBeVisible();
    await expect(option.locator('a')).toHaveCount(0);
    await option.click();
    await expect(root.locator(`input[name="transfer[${endpoint}_city]"]`)).not.toHaveValue('');
  }
  async function newTransfer(transport) {
    await add.click();
    await mode.selectOption(transport);
    await city('departure', 'Berlin');
    await city('arrival', 'Frankfurt');
    await form.locator('input[name="transfer[departure_time]"]').fill('08:15');
    await form.locator('input[name="transfer[arrival_time]"]').fill('10:45');
    await form.locator('input[name="transfer[expense][price][amount]"]').fill('25');
    await expect(form.locator('input[name*=address]')).toHaveCount(0);
    await expect(form.locator('input[name*=location]')).toHaveCount(0);
  }
  async function choose(input, root, query, name, keyboard = false, selectedName = name) {
    await input.fill(query);
    await expect(root).toHaveAttribute('data-search-phase', 'full');
    await expect(root.getByRole('option')).toHaveCount(1);
    await expect(root).not.toContainText('NEVER DISPLAY');
    await expect(root.getByRole('option')).toHaveText(name);
    if (keyboard) { await input.press('ArrowDown'); await input.press('Enter'); }
    else await root.getByRole('option').click();
    await expect(input).toHaveValue(selectedName);
  }
  async function submit() {
    await save.click();
    await expect(form).toHaveCount(0);
    await page.reload();
    await expect(page.locator('[data-phx-main].phx-connected')).toBeAttached();
  }

  await newTransfer('flight');
  await form.locator('input[type=checkbox][name="transfer[plus_one_day]"]').check();
  await form.locator('input[name="transfer[carrier]"]').fill('Demo Air');
  await form.locator('input[name="transfer[vessel_number]"]').fill('HT42');
  await form.locator('input[name="transfer[expense][price][amount]"]').fill('120');
  await form.locator('.tiptap').fill('Keep the family booking');
  await choose(from, fromRoot, 'BER', 'Berlin Brandenburg Airport', true, 'BER — Berlin Brandenburg Airport');
  await choose(to, toRoot, 'FRA', 'Frankfurt Airport', false, 'FRA — Frankfurt Airport');
  await expect(form.locator('input[name="transfer[carrier]"]')).toHaveValue('Demo Air');
  await expect(form.locator('.tiptap')).toContainText('Keep the family booking');
  await expect(form.locator('input[type=checkbox][name="transfer[plus_one_day]"]')).toBeChecked();
  await form.screenshot({ path: '/tmp/hamster-transfer-search-mobile.png' });
  await page.setViewportSize({ width: 1440, height: 1000 });
  await page.evaluate(() => document.documentElement.classList.add('dark'));
  await form.screenshot({ path: '/tmp/hamster-transfer-search-desktop.png' });
  await page.evaluate(() => document.documentElement.classList.remove('dark'));
  await page.setViewportSize({ width: 390, height: 844 });
  await submit();
  const flight = page.locator('[data-transfer-id]').filter({ hasText: 'Berlin Brandenburg Airport' });
  await expect(flight).toContainText('Frankfurt Airport');
  await expect(flight).not.toContainText('NEVER DISPLAY');
  const departureAirport = flight.locator('[data-transfer-endpoint=departure] button');
  const arrivalAirport = flight.locator('[data-transfer-endpoint=arrival] button');
  const departureTooltip = flight.locator('[role=tooltip]').filter({ hasText: 'Berlin Brandenburg Airport' });
  const arrivalTooltip = flight.locator('[role=tooltip]').filter({ hasText: 'Frankfurt Airport' });
  await expect(departureAirport).toHaveText(/Berlin\s+BER/);
  await expect(arrivalAirport).toHaveText(/Frankfurt am Main\s+FRA/);
  await expect(departureTooltip).toHaveText('BER — Berlin Brandenburg Airport');
  await expect(arrivalTooltip).toHaveText('FRA — Frankfurt Airport');
  await expect(departureTooltip).toBeHidden();
  await expect(arrivalTooltip).toBeHidden();
  const desktop = await browser.newContext({
    viewport: { width: 1440, height: 1000 },
    isMobile: false,
    hasTouch: false,
    deviceScaleFactor: 1,
    storageState: await page.context().storageState(),
  });
  try {
    const desktopPage = await desktop.newPage();
    await desktopPage.goto(page.url());
    await expect(desktopPage.locator('[data-phx-main].phx-connected')).toBeAttached();
    const desktopFlight = desktopPage.locator('[data-transfer-id]').filter({ hasText: 'Berlin Brandenburg Airport' });
    const desktopTrigger = desktopFlight.locator('[data-transfer-endpoint=departure] button');
    const desktopTooltip = desktopFlight.locator('[role=tooltip]').filter({ hasText: 'Berlin Brandenburg Airport' });
    await expect(desktopTooltip).toBeHidden();
    await desktopTrigger.locator('[data-transfer-city]').hover();
    await expect(desktopTooltip).toBeVisible();
    await expect(desktopTooltip).toHaveCSS('opacity', '1');
    await desktopPage.mouse.move(0, 0);
    await expect(desktopTooltip).toBeHidden();
  } finally { await desktop.close(); }
  await departureAirport.tap();
  await expect(departureTooltip).toBeVisible();
  await departureAirport.evaluate(el => el.blur());
  await expect(departureTooltip).toBeHidden();
  await departureAirport.focus();
  await expect(departureTooltip).toBeVisible();
  await page.keyboard.press('Tab');
  await expect(arrivalAirport).toBeFocused();
  await expect(arrivalTooltip).toBeVisible();
  await expect(departureTooltip).toBeHidden();
  await flight.locator('[phx-click=edit]').click();
  await expect(from).toHaveValue('BER — Berlin Brandenburg Airport');
  await expect(to).toHaveValue('FRA — Frankfurt Airport');
  await to.fill('Meet at terminal 2');
  await form.locator('.tiptap').fill('Flight booking updated');
  await form.locator('input[name="transfer[expense][price][amount]"]').fill('150');
  await submit();
  await expect(flight).toContainText('Meet at terminal 2');
  await expect(flight.locator('[data-transfer-endpoint=arrival] [data-airport-code]')).toHaveCount(0);

  await newTransfer('train');
  await choose(from, fromRoot, 'Berlin Hbf', 'Berlin Hbf station');
  await choose(to, toRoot, 'Frankfurt Hbf', 'Frankfurt Hbf station');
  await submit();
  const train = page.locator('[data-transfer-id]').filter({ hasText: 'Berlin Hbf station' });
  await expect(train.locator('[data-transfer-endpoint=departure]')).toBeVisible();
  await expect(train).toContainText('Frankfurt Hbf station');
  await train.locator('[phx-click=edit]').click();
  await expect(from).toHaveValue('Berlin Hbf station');
  await expect(to).toHaveValue('Frankfurt Hbf station');
  await form.locator('.tiptap').fill('Board at the main concourse. Keep the family tickets together.');
  await submit();
  await expect(train).toContainText('Keep the family tickets together.');

  await newTransfer('bus');
  await from.fill('error');
  await expect(fromRoot.getByRole('status')).toContainText('Search is unavailable');
  await choose(from, fromRoot, 'Berlin ZOB', 'Berlin Central Bus Station');
  await to.fill('Platform 8');
  await submit();
  const bus = page.locator('[data-transfer-id]').filter({ hasText: 'Berlin Central Bus Station' });
  await expect(bus).toContainText('Platform 8');
  await bus.locator('[phx-click=edit]').click();
  await expect(from).toHaveValue('Berlin Central Bus Station');
  const customAddress = 'Our bus meeting point, 7-13 Souemoncho, Chuo Ward, Osaka, 542-0084, Japan';
  await from.fill(customAddress);
  await submit();
  const customBus = page.locator('[data-transfer-id]').filter({ hasText: customAddress });
  await expect(customBus).toContainText('Platform 8');
  const addressBox = await customBus.locator('[data-transfer-endpoint=departure]').boundingBox();
  expect(addressBox.x + addressBox.width).toBeLessThanOrEqual(page.viewportSize().width);
  await customBus.locator('[phx-click=edit]').click();
  await expect(from).toHaveValue(customAddress);
  await submit();

  await newTransfer('boat');
  await choose(from, fromRoot, 'Ferry terminal', 'City Ferry Terminal');
  await choose(to, toRoot, 'Port terminal', 'City Harbour');
  await submit();
  const ferry = page.locator('[data-transfer-id]').filter({ hasText: 'City Ferry Terminal' });
  await expect(ferry).toContainText('City Harbour');
  await ferry.locator('[phx-click=edit]').click();
  await expect(from).toHaveValue('City Ferry Terminal');
  await expect(to).toHaveValue('City Harbour');
  await to.fill('West Harbour, Passenger Terminal 2, Dock 3');
  await submit();
  await expect(ferry).toContainText('West Harbour, Passenger Terminal 2, Dock 3');
  const endpointCases = [
    [flight, 'Berlin BER', 'Frankfurt am Main', 'BER — Berlin Brandenburg Airport', 'Meet at terminal 2'],
    [train, 'Berlin', 'Frankfurt am Main', 'Berlin Hbf station', 'Frankfurt Hbf station'],
    [customBus, 'Berlin', 'Frankfurt am Main', customAddress, 'Platform 8'],
    [ferry, 'Berlin', 'Frankfurt am Main', 'City Ferry Terminal', 'West Harbour, Passenger Terminal 2, Dock 3'],
  ];
  for (const [transfer, departureCity, arrivalCity, departureStation, arrivalStation] of endpointCases) {
    for (const [endpoint, cityName, stationName] of [
      ['departure', departureCity, departureStation], ['arrival', arrivalCity, arrivalStation],
    ]) {
      const endpointRoot = transfer.locator(`[data-transfer-endpoint=${endpoint}]`);
      const trigger = endpointRoot.getByRole('button');
      const tooltip = endpointRoot.getByRole('tooltip', { includeHidden: true });
      await expect(trigger).toHaveText(cityName);
      await expect(tooltip).toHaveText(stationName);
      await trigger.tap();
      await expect(tooltip).toBeVisible();
      await expect(tooltip).toHaveCSS('opacity', '1');
      await trigger.evaluate(el => el.blur());
      await expect(tooltip).toBeHidden();
      await trigger.focus();
      await expect(tooltip).toBeVisible();
      await expect(tooltip).toHaveCSS('opacity', '1');
      await trigger.evaluate(el => el.blur());
    }
  }
  const stationDesktop = await browser.newContext({
    viewport: { width: 1440, height: 1000 }, isMobile: false, hasTouch: false,
    storageState: await page.context().storageState(),
  });
  try {
    const desktopPage = await stationDesktop.newPage();
    await desktopPage.goto(page.url());
    await expect(desktopPage.locator('[data-phx-main].phx-connected')).toBeAttached();
    for (const [transfer] of endpointCases) {
      const id = await transfer.getAttribute('data-transfer-id');
      const row = desktopPage.locator(`[data-transfer-id="${id}"]`);
      for (const endpoint of ['departure', 'arrival']) {
        const root = row.locator(`[data-transfer-endpoint=${endpoint}]`);
        await expect(root.getByRole('tooltip', { includeHidden: true })).toBeHidden();
        await root.locator('[data-transfer-city]').hover();
        await expect(root.getByRole('tooltip', { includeHidden: true })).toBeVisible();
        await expect(root.getByRole('tooltip', { includeHidden: true })).toHaveCSS('opacity', '1');
        await desktopPage.mouse.move(0, 0);
        await expect(root.getByRole('tooltip', { includeHidden: true })).toBeHidden();
      }
    }
    await desktopPage.screenshot({path: '/tmp/hamster-transfer-city-tooltips-desktop.png'});
  } finally { await stationDesktop.close(); }
  for (const width of [390, 320]) {
    await page.setViewportSize({ width, height: 844 });
    for (const [modeName, transfer] of [['flight', flight], ['train', train], ['bus', customBus], ['boat', ferry]]) {
      await transfer.evaluate(el => el.scrollIntoView({ block: 'center' }));
      const { scroll, client } = await transfer.evaluate(el => ({ scroll: el.scrollWidth, client: el.clientWidth }));
      expect(scroll).toBeLessThanOrEqual(client);
      await transfer.screenshot({ path: `/tmp/hamster-transfer-show-${modeName}-${width}.png` });
    }
  }
  expect(errors).toEqual([]);
});
