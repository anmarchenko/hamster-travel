const { expect, test } = require('@playwright/test');
const { readFile } = require('node:fs/promises');
const { join } = require('node:path');

async function photoDrag(page, files) {
  return page.evaluateHandle(files => {
    const transfer = new DataTransfer();
    for (const { name, mimeType, content } of files) {
      const bytes = Uint8Array.from(atob(content), character => character.charCodeAt(0));
      transfer.items.add(new File([bytes], name, { type: mimeType }));
    }
    return transfer;
  }, files.map(({ name, mimeType, buffer }) => ({ name, mimeType, content: buffer.toString('base64') })));
}

async function dropPhotos(page, card, files, screenshot) {
  const dataTransfer = await photoDrag(page, files);
  await card.dispatchEvent('dragenter', { dataTransfer });
  await card.dispatchEvent('dragover', { dataTransfer });
  await expect(card).toHaveClass(/is-photo-drag-over/);
  await expect(card.locator('.photo-drop-hint')).toBeVisible();
  if (screenshot) await page.screenshot({ path: screenshot, scale: 'css', animations: 'disabled' });
  await card.dispatchEvent('drop', { dataTransfer });
  await expect(card).not.toHaveClass(/is-photo-drag-over/);
  await dataTransfer.dispose();
  await expect(page.locator('#trip-photo-dialog')).not.toBeVisible();
}

async function setDarkTheme(page, dark) {
  if (await page.locator('html').evaluate(el => el.classList.contains('dark')) !== dark) {
    await page.locator('[data-theme-toggle]:visible').click();
  }
}

async function expectGalleryTheme(dialog, dark) {
  await expect(dialog).toBeVisible();
  await expect(dialog).toHaveCSS('color-scheme', dark ? 'dark' : 'light');
  const brightness = await dialog.evaluate(el => {
    const canvas = document.createElement('canvas').getContext('2d');
    const sample = color => {
      canvas.fillStyle = color;
      canvas.fillRect(0, 0, 1, 1);
      const [r, g, b] = canvas.getImageData(0, 0, 1, 1).data;
      return (r + g + b) / (3 * 255);
    };
    return {
      background: sample(getComputedStyle(el).backgroundColor),
      title: sample(getComputedStyle(el.querySelector('#photo-gallery-title')).color),
    };
  });
  if (dark) {
    expect(brightness.background).toBeLessThan(0.1);
    expect(brightness.title).toBeGreaterThan(0.9);
  } else {
    expect(brightness.background).toBeGreaterThan(0.95);
    expect(brightness.title).toBeLessThan(0.2);
  }
}

test('uploads entity photos and browses a labeled trip gallery on desktop and phone', async ({ page }, testInfo) => {
  test.skip(!process.env.E2E_PHOTOS_TRIP, 'Uses the dedicated photo trip');
  test.setTimeout(60_000);
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  await page.goto('/users/log_in');
  const csrf = await page.locator('#login-form input[name="_csrf_token"]').getAttribute('value');
  await page.request.post('/users/log_in', { form: {
    _csrf_token: csrf, 'user[email]': process.env.E2E_EMAIL, 'user[password]': process.env.E2E_PASSWORD,
  }, maxRedirects: 0 });
  await page.setViewportSize({ width: 1440, height: 1000 });
  await page.goto(`/trips/${process.env.E2E_PHOTOS_TRIP}?tab=activities`);
  await expect(page.locator('[data-phx-main].phx-connected')).toBeAttached();
  await setDarkTheme(page, false);
  const dialog = page.locator('#trip-photo-dialog');
  const counter = dialog.locator('header [aria-live="polite"]');
  const currentPhoto = dialog.locator('nav [aria-current="true"]');
  await expect(page.locator('[data-photo-strip]')).toHaveCount(0);
  await page.locator('#trip-open-gallery').click();
  await expect(dialog).toBeVisible();
  await expect(dialog).toContainText('No photos yet');
  await expect(dialog.locator('input[type=file]')).toBeDisabled();
  await expect(dialog.locator('#photo-upload-entity option')).toHaveCount(4);
  await expectGalleryTheme(dialog, false);
  await expect(dialog.locator('#photo-upload-entity')).toHaveCSS('background-color', 'rgb(255, 255, 255)');
  await page.screenshot({ path: testInfo.outputPath('empty-trip-gallery.png'), scale: 'css' });
  await page.keyboard.press('Escape');
  await expect(dialog).not.toBeVisible();
  await expect(page.locator('#trip-open-gallery')).toBeFocused();

  const activityStrip = page.locator('[data-photo-strip^="activity-"]').first();
  const activityCard = page.locator('[data-photo-drop-type="activity"]').first();
  const jpeg = await readFile(join(__dirname, 'fixtures/rotated.jpg'));
  const textDrag = await page.evaluateHandle(() => {
    const transfer = new DataTransfer();
    transfer.setData('text/plain', 'reorder activity');
    return transfer;
  });
  await activityCard.dispatchEvent('dragover', { dataTransfer: textDrag });
  await expect(activityCard).not.toHaveClass(/is-photo-drag-over/);
  await expect(dialog).not.toBeVisible();
  await textDrag.dispose();
  const cancelledDrag = await photoDrag(page, [{ name: 'cancelled.jpg', mimeType: 'image/jpeg', buffer: jpeg }]);
  await activityCard.dispatchEvent('dragenter', { dataTransfer: cancelledDrag });
  await expect(activityCard).toHaveClass(/is-photo-drag-over/);
  await activityCard.dispatchEvent('dragleave', { relatedTarget: null });
  await expect(activityCard).not.toHaveClass(/is-photo-drag-over/);
  await expect(dialog).not.toBeVisible();
  await cancelledDrag.dispose();
  await dropPhotos(page, activityCard, Array.from({ length: 5 }, (_, i) => ({
    name: `walk-${i}.jpg`, mimeType: 'image/jpeg', buffer: jpeg,
  })), testInfo.outputPath('activity-drop-target.png'));
  await expect(page.locator('#trip-open-gallery')).toContainText('5 photos');
  await expect(activityCard.locator('[data-photo-uploader] progress')).toHaveCount(0);
  await expect(activityStrip).not.toBeVisible();
  await activityCard.getByRole('button', { name: 'Toggle activity details', exact: true }).click();
  await expect(activityStrip).toBeVisible();
  const photoBox = await activityStrip.boundingBox();
  const descriptionBox = await activityCard.getByText('A very nice museum', { exact: true }).boundingBox();
  expect(photoBox.y + photoBox.height).toBeLessThanOrEqual(descriptionBox.y);
  await activityStrip.locator('button').first().click();
  await expect(dialog).toContainText('Activity · Morning walk');
  await expect(dialog.getByRole('progressbar')).toHaveCount(0, { timeout: 20_000 });
  await expect(counter).toHaveText('1 of 5');
  await expect(currentPhoto).toHaveAccessibleName('Photo 1: Activity · Morning walk');
  await expect(dialog.locator('[data-gallery-image]')).toBeVisible();
  await expect.poll(() => dialog.locator('[data-gallery-image]').evaluate(img => img.naturalWidth)).toBeGreaterThan(0);
  await page.keyboard.press('ArrowRight');
  await expect(counter).toHaveText('2 of 5');
  await expect(currentPhoto).toHaveAccessibleName('Photo 2: Activity · Morning walk');
  await expect(dialog.locator('[data-photo-image-wrap]')).toHaveAttribute('data-state', 'loaded');
  await page.screenshot({ path: testInfo.outputPath('desktop-gallery.png') });
  await dialog.getByRole('button', { name: 'Close gallery', exact: true }).click();
  await setDarkTheme(page, true);
  await activityStrip.locator('button').first().click();
  await expectGalleryTheme(dialog, true);
  await page.screenshot({ path: testInfo.outputPath('desktop-gallery-dark.png'), scale: 'css' });
  await page.keyboard.press('Escape');
  await expect(dialog).not.toBeVisible();
  await setDarkTheme(page, false);
  await expect(activityStrip.locator('img')).toHaveCount(4);
  await expect(activityStrip).toContainText('+1');
  await page.screenshot({ path: testInfo.outputPath('desktop-previews.png') });
  await activityCard.getByRole('button', { name: 'Toggle activity details', exact: true }).click();
  await expect(activityStrip).not.toBeVisible();

  await page.goto(`/trips/${process.env.E2E_PHOTOS_TRIP}`);
  await expect(page.locator('[data-phx-main].phx-connected')).toBeAttached();
  await dropPhotos(page, page.locator('[data-photo-drop-type="accommodation"]').first(), [{
    name: 'phone.HEIC', mimeType: 'image/heic', buffer: await readFile(join(__dirname, 'fixtures/phone.HEIC')),
  }], testInfo.outputPath('hotel-drop-target.png'));
  const hotelStrip = page.locator('[data-photo-strip^="accommodation-"]').first();
  await expect(hotelStrip.locator('img')).toHaveCount(1, { timeout: 20_000 });
  await hotelStrip.locator('button').first().click();
  await expect(dialog).toContainText('1 of 1', { timeout: 20_000 });
  await expect.poll(() => dialog.locator('[data-gallery-image]').evaluate(img => img.naturalWidth)).toBeGreaterThan(0);
  await dialog.getByRole('button', { name: 'Close gallery', exact: true }).click();
  await dropPhotos(page, page.locator('[data-photo-drop-type="transfer"]').first(), [{
    name: 'train.jpg', mimeType: 'image/jpeg', buffer: jpeg,
  }], testInfo.outputPath('transfer-drop-target.png'));
  const transferStrip = page.locator('[data-photo-strip^="transfer-"]').first();
  await expect(transferStrip.locator('img')).toHaveCount(1);
  await transferStrip.locator('button').first().click();
  await expect(dialog).toContainText('1 of 1');
  await dialog.getByRole('button', { name: 'Close gallery', exact: true }).click();
  await page.reload();
  await expect(page.locator('[data-phx-main].phx-connected')).toBeAttached();
  await page.locator('#trip-open-gallery').click();
  await expect(counter).toHaveText('1 of 7');
  await expect(dialog.getByRole('navigation', { name: 'Photos', exact: true }).getByRole('button')).toHaveCount(7);
  await dialog.getByRole('button', { name: /Photo 6: Hotel · Riverside hotel/ }).click();
  await expect(dialog.locator('[data-photo-label]')).toHaveText('Hotel · Riverside hotel');
  await page.keyboard.press('ArrowRight');
  await expect(dialog.locator('[data-photo-label]')).toContainText('Transfer · Berlin → Hamburg');
  await expect(counter).toHaveText('7 of 7');
  await page.setViewportSize({ width: 390, height: 844 });
  await expect.poll(() => dialog.evaluate(el => Math.round(el.getBoundingClientRect().width))).toBe(390);
  await page.screenshot({ path: testInfo.outputPath('phone-gallery.png') });
  await page.keyboard.press('Tab');
  expect(await dialog.evaluate(el => el.contains(document.activeElement))).toBe(true);
  const image = dialog.locator('[data-gallery-image]');
  const imageBox = await image.boundingBox();
  const client = await page.context().newCDPSession(page);
  const y = imageBox.y + imageBox.height / 2;
  await client.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x: 300, y }] });
  await client.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x: 100, y }] });
  await client.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  await client.detach();
  await expect(counter).toHaveText('1 of 7');
  await expect(currentPhoto).toHaveAccessibleName('Photo 1: Activity · Morning walk');
  page.once('dialog', confirmation => confirmation.accept());
  await dialog.getByRole('button', { name: 'Remove photo', exact: true }).click();
  await expect(dialog).toContainText('of 6');
  await dialog.getByRole('button', { name: 'Close gallery', exact: true }).click();
  await expect(page.locator('#trip-open-gallery')).toBeFocused();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
  await page.screenshot({ path: testInfo.outputPath('phone-previews.png') });

  await page.goto(`/trips/${process.env.E2E_PHOTOS_TRIP}?tab=activities`);
  await expect(page.locator('[data-phx-main].phx-connected')).toBeAttached();
  await dropPhotos(page, page.locator('[data-photo-drop-type="activity"]').first(), [{
    name: 'invalid.txt', mimeType: 'text/plain', buffer: Buffer.from('bad'),
  }]);
  await expect(page.locator('#flash')).toContainText('Unsupported file type');
  await page.locator('#flash button').click();
  await dropPhotos(page, page.locator('[data-photo-drop-type="activity"]').first(), [{
    name: 'broken.jpg', mimeType: 'image/jpeg', buffer: Buffer.from('bad'),
  }]);
  await expect(page.locator('#flash')).toContainText('Upload failed', { timeout: 15_000 });
  const notification = await page.locator('#flash').boundingBox();
  expect(notification.y).toBe(8);
  expect(Math.abs(notification.x + notification.width - 382)).toBeLessThan(1);
  await expect(dialog).not.toBeVisible();
  await expect(page.locator('[data-photo-uploader] progress')).toHaveCount(0);
  await page.screenshot({ path: testInfo.outputPath('phone-upload-error.png'), scale: 'css' });
  await page.locator('#flash button').click();

  await page.locator('#trip-open-gallery').click();
  const destination = dialog.locator('#photo-upload-entity');
  let total = 6;
  for (const [type, label] of [['activity', 'Activity · Morning walk'], ['accommodation', 'Hotel · Riverside hotel'], ['transfer', 'Transfer · Berlin → Hamburg']]) {
    const value = await destination.locator(`option[value^="${type}:"]`).first().getAttribute('value');
    await destination.selectOption(value);
    await expect(dialog.locator('input[type=file]')).toBeEnabled();
    await dialog.locator('input[type=file]').setInputFiles({ name: `picker-${type}.jpg`, mimeType: 'image/jpeg', buffer: jpeg });
    total += 1;
    await expect(dialog).toContainText(`of ${total}`);
    await expect(dialog.locator('[data-photo-label]')).toContainText(label);
    await expect(dialog.locator('#photo-gallery-title')).toHaveText('Trip photos');
    await expect(destination).toBeEnabled();
  }
  await page.screenshot({ path: testInfo.outputPath('phone-trip-picker.png'), scale: 'css' });
  await dialog.getByRole('button', { name: 'Close gallery', exact: true }).click();
  await page.route('**/photo_display.jpg*', route => route.abort());
  await page.locator('#trip-open-gallery').click();
  await expect(dialog.locator('[data-photo-image-wrap]')).toHaveAttribute('data-state', 'error');
  await expect(dialog).toContainText('This photo could not be loaded.');
  await page.context().setOffline(true);
  await page.keyboard.press('Escape');
  await expect(dialog).not.toBeVisible();
  await page.context().setOffline(false);
  expect(errors).toEqual([]);
});
