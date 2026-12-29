const { expect, test } = require('@playwright/test');

test('MCP photo uploads appear on each entity and in the labeled trip gallery', async ({ page }, testInfo) => {
  test.skip(!process.env.E2E_MCP_PHOTOS_TRIP, 'Uses the MCP photo fixture');
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  await page.goto('/users/log_in');
  const csrf = await page.locator('#login-form input[name="_csrf_token"]').getAttribute('value');
  await page.request.post('/users/log_in', { form: {
    _csrf_token: csrf, 'user[email]': process.env.E2E_EMAIL, 'user[password]': process.env.E2E_PASSWORD,
  }, maxRedirects: 0 });
  await page.setViewportSize({ width: 1440, height: 1000 });
  const url = `/trips/${process.env.E2E_MCP_PHOTOS_TRIP}`;
  await page.goto(url);
  await expect(page.locator('[data-phx-main].phx-connected')).toBeAttached();
  for (const type of ['transfer', 'accommodation']) {
    const image = page.locator(`[data-photo-strip^="${type}-"] img`).first();
    await expect.poll(() => image.evaluate(img => img.naturalWidth)).toBeGreaterThan(0);
  }
  await page.screenshot({ path: testInfo.outputPath('mcp-hotel-transfer-photos.png') });
  await page.goto(url + '?tab=activities');
  const image = page.locator('[data-photo-strip^="activity-"] img');
  await expect(image).not.toBeVisible();
  await page.getByRole('button', { name: 'Toggle activity details', exact: true }).click();
  await expect(image).toBeVisible();
  await expect.poll(() => image.evaluate(img => img.naturalWidth)).toBeGreaterThan(0);
  await page.locator('#trip-open-gallery').click();
  const dialog = page.locator('#trip-photo-dialog');
  await expect(dialog).toContainText('1 of 3');
  await expect(dialog.locator('[data-photo-label]')).toHaveText('Activity · Museum visit');
  await expect.poll(() => dialog.locator('[data-gallery-image]').evaluate(img => img.naturalWidth)).toBeGreaterThan(0);
  await page.screenshot({ path: testInfo.outputPath('mcp-trip-photo-gallery.png') });
  await page.keyboard.press('ArrowRight');
  await expect(dialog.locator('[data-photo-label]')).toHaveText('Hotel · Canal hotel');
  await page.keyboard.press('ArrowRight');
  await expect(dialog.locator('[data-photo-label]')).toContainText('Transfer · Berlin → Hamburg');
  await page.keyboard.press('Escape');
  await expect(dialog).not.toBeVisible();
  expect(errors).toEqual([]);
});
