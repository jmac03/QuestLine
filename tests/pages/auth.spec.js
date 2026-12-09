import { test, expect } from '@playwright/test';
import { openPage } from '../helpers/open-page.mjs';

test.describe('Authentication flow', () => {
  test('opens the sign-in dialog for a protected destination', async ({ page }) => {
    await openPage(page, '/index.html?auth=required&next=number-roll.html', { authenticated: false });
    await expect(page.locator('#auth-dialog')).toBeVisible();
    await expect(page.locator('#auth-submit')).toHaveText('Sign in');
  });

  test('switches between sign-in and account-creation modes', async ({ page }) => {
    await openPage(page, '/index.html?auth=required&mode=signup', { authenticated: false });
    await expect(page.locator('#auth-title')).toHaveText('Create your account');
    await expect(page.locator('#sign-up-tab')).toHaveAttribute('aria-pressed', 'true');
    await expect(page.locator('#auth-submit')).toHaveText('Create account');
    await expect(page.locator('#demo-account-tab')).toHaveAttribute('aria-pressed', 'false');
    await page.locator('#demo-account-tab').click();
    await expect(page.locator('#auth-title')).toHaveText('Try QuestLine first');
    await expect(page.locator('#demo-account-submit')).toHaveText('Start demo account');
    await expect(page.locator('#demo-account-view')).toContainText('automatically deleted after 600 minutes');
    await page.locator('#sign-in-tab').click();
    await expect(page.locator('#auth-title')).toHaveText('Welcome back');
  });

  test('creates a temporary demo account with the deletion notice shown', async ({ page }) => {
    await openPage(page, '/index.html?auth=required', { authenticated: false });
    await page.locator('#demo-account-tab').click();
    await page.locator('#demo-account-submit').click();
    await expect(page.locator('#auth-dialog')).toBeHidden();
    await expect.poll(() => page.evaluate(() => window.__mockCalls.some((call) => call.type === 'anonymous-sign-in'))).toBe(true);
  });
});
