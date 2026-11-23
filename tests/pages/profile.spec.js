import { test, expect } from '@playwright/test';
import { openPage } from '../helpers/open-page.mjs';

test.describe('Profile page', () => {
  test('renders the signed-in account and music preferences', async ({ page }) => {
    await openPage(page, '/profile.html');
    await expect(page.locator('#profile-account')).toBeVisible();
    await expect(page.locator('#profile-account-email')).toHaveText('tester@example.com');
    await expect(page.locator('#master-volume')).toBeVisible();
    await expect(page.locator('#auto-run-in-game')).toBeVisible();
  });

  test('redirects signed-out users to authentication', async ({ page }) => {
    await openPage(page, '/profile.html', { authenticated: false });
    await expect.poll(() => page.url()).toContain('auth=required');
  });

  test('keeps guest and signed-in music preferences in separate storage keys', async ({ page }) => {
    await openPage(page, '/typing.html', { authenticated: false });
    await page.locator('.music-song-select').selectOption('number-roller');
    const signedPage = await page.context().newPage();
    await openPage(signedPage, '/profile.html');
    await signedPage.locator('.music-song-select').selectOption('number-roller');
    const keys = await page.evaluate(() => Object.keys(localStorage));
    expect(keys.some(key => key.endsWith('guest'))).toBe(true);
    expect(keys.some(key => key.endsWith('11111111-1111-4111-8111-111111111111'))).toBe(true);
    await signedPage.close();
  });
});
