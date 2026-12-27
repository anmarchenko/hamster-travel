const { expect, test } = require('@playwright/test');

test('MCP location snapshots render and survive editing in the app', async ({ page, browser }) => {
  test.skip(!process.env.E2E_MCP_TRIP, 'Uses the dedicated MCP fixture');
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  await page.goto('/users/log_in');
  const csrf = await page.locator('#login-form input[name="_csrf_token"]').getAttribute('value');
  await page.request.post('/users/log_in', { form: {
    _csrf_token: csrf, 'user[email]': process.env.E2E_EMAIL, 'user[password]': process.env.E2E_PASSWORD,
  }, maxRedirects: 0 });
  const tripUrl = `/trips/${process.env.E2E_MCP_TRIP}`;
  await page.goto(`${tripUrl}?tab=itinerary`);
  await expect(page.locator('[data-phx-main].phx-connected')).toBeAttached();
  const flight = page.locator('[data-transfer-id]');
  await expect(flight.locator('[data-transfer-endpoint=departure] [data-airport-code]')).toHaveText('BER');
  await expect(flight.locator('[data-transfer-endpoint=arrival] [data-airport-code]')).toHaveText('FRA');
  await expect(flight).toContainText('09:15');
  await expect(flight).toContainText('10:25');
  await expect(flight).not.toContainText('5 Rue de Rivoli');
  const hotel = page.getByRole('heading', { name: 'MCP hotel', exact: true }).first().locator('xpath=../../..');
  await expect(hotel).toContainText('6-6-2 Nishi-Shinjuku, Tokyo');
  await flight.evaluate(el => el.scrollIntoView({ block: 'center', behavior: 'instant' }));
  await page.screenshot({ path: '/tmp/hamster-mcp-locations-mobile.png', animations: 'disabled' });

  const desktop = await browser.newContext({ viewport: { width: 1440, height: 1000 },
    isMobile: false, hasTouch: false, storageState: await page.context().storageState() });
  try {
    const desktopPage = await desktop.newPage();
    await desktopPage.goto(page.url());
    await expect(desktopPage.locator('[data-phx-main].phx-connected')).toBeAttached();
    const desktopFlight = desktopPage.locator('[data-transfer-id]');
    const tooltip = desktopFlight.locator('[role=tooltip]').filter({ hasText: 'Berlin Brandenburg Airport' });
    await expect(tooltip).toBeHidden();
    await desktopFlight.locator('[data-transfer-endpoint=departure] [data-transfer-city]').hover();
    await expect(tooltip).toBeVisible();
    await expect(tooltip).toHaveCSS('opacity', '1');
    await expect(tooltip).toHaveText('BER — Berlin Brandenburg Airport');
    await desktopPage.evaluate(() => document.documentElement.classList.add('dark'));
    await desktopPage.screenshot({ path: '/tmp/hamster-mcp-locations-desktop.png', animations: 'disabled' });
  } finally { await desktop.close(); }

  await flight.locator('[phx-click=edit]').click();
  const transferForm = page.locator('form[id^=transfer-form-]');
  await expect(transferForm.locator('input[name*=address]')).toHaveCount(0);
  await expect(transferForm.locator('input[name="transfer[departure_time]"]')).toHaveValue('09:15');
  await expect(transferForm.locator('input[name="transfer[arrival_time]"]')).toHaveValue('10:25');
  await expect(transferForm.locator('input[name="transfer[departure_station]"]')).toHaveValue('BER — Berlin Brandenburg Airport');
  await transferForm.locator('input[name="transfer[carrier]"]').fill('MCP edited carrier');
  await transferForm.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(transferForm).toHaveCount(0);
  await expect(flight).toContainText('09:15');
  await expect(flight).toContainText('10:25');

  await hotel.locator('[phx-click=edit]').click();
  const hotelForm = page.locator('form[id^=accommodation-form-]');
  await expect(hotelForm.locator('input[name="accommodation[location][address]"]')).toHaveValue('6-6-2 Nishi-Shinjuku, Tokyo');
  await hotelForm.locator('input[name="accommodation[name]"]').fill('MCP hotel edited');
  await hotelForm.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(hotelForm).toHaveCount(0);

  await page.goto(`${tripUrl}?tab=activities`);
  const activity = page.locator('[data-activity-id]');
  await expect(activity).toContainText('MCP museum');
  await activity.locator('[data-activity-toggle]').click();
  await expect(activity).toContainText('5 Rue de Rivoli, Paris');
  await activity.locator('[phx-click=edit]').click();
  const activityForm = page.locator('form[id^=activity-form-]');
  await expect(activityForm.locator('input[name="activity[location][address]"]')).toHaveValue('5 Rue de Rivoli, Paris');
  await expect(activityForm.locator('.tiptap')).toContainText('Bring the family tickets.');
  await activityForm.locator('input[name="activity[name]"]').fill('MCP museum edited');
  await activityForm.getByRole('button', { name: 'Save', exact: true }).filter({ visible: true }).click();
  await expect(activityForm).toHaveCount(0);
  // Trip-wide MCP bookmarks remain outside the day list and use the plain-text web editor.
  await expect(page.locator('[data-activity-id]')).toHaveCount(1);
  await page.goto(`${tripUrl}?tab=activities&view=map`);
  await page.locator('[phx-click=map_bookmarks_toggle]').click();
  const bookmark=page.locator('[data-bookmark-item]').filter({hasText:'MCP bookmark'});
  await expect(bookmark).toContainText('5 Rue de Rivoli, Paris');
  await bookmark.locator('[phx-click=map_edit_bookmark]').click();
  const bookmarkForm=page.locator('#bookmarked-place-form');
  await expect(bookmarkForm.locator('textarea')).toHaveValue('Open 09:00–18:00.\nA < B & C. Visit the quiet garden.');
  await bookmarkForm.locator('input[name="bookmarked_place[name]"]').fill('MCP bookmark edited');
  await bookmarkForm.getByRole('button',{name:'Save',exact:true}).click();
  await expect(bookmarkForm).toHaveCount(0);
  await page.reload();
  await page.locator('[phx-click=map_bookmarks_toggle]').click();
  await expect(page.locator('[data-bookmark-item]')).toContainText('MCP bookmark edited');
  await page.getByRole('button',{name:'Plan as list',exact:true}).click();
  await expect(page.locator('[data-activity-id]')).toHaveCount(1);
  await expect(page.locator('[data-activity-id]')).not.toContainText('MCP bookmark');
  expect(errors).toEqual([]);
});
