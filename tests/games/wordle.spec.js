import { test, expect } from '@playwright/test';
import { openPage } from '../helpers/open-page.mjs';

test.describe('Wordle game', () => {
  test('lets signed-out users play locally', async ({ page }) => {
    await openPage(page, '/wordle.html', { authenticated: false });
    await expect(page.locator('#login-required')).toBeVisible();
    await expect(page.locator('#wordle-game')).toBeVisible();
    await page.locator('#start-button').click();
    await expect(page.locator('#play-panel')).toBeVisible();
    await expect(page.locator('#wordle-status')).toContainText('Playing as a guest');
  });

  test('hides the guest notice for anonymous accounts', async ({ page }) => {
    await openPage(page, '/wordle.html', { authenticated: true, anonymous: true });
    await expect(page.locator('#login-required')).toBeHidden();
  });

  test('hides the guest notice for permanent accounts', async ({ page }) => {
    await openPage(page, '/wordle.html', { authenticated: true });
    await expect(page.locator('#login-required')).toBeHidden();
  });

  test('accepts a signed-out guess from the database word bank', async ({ page }) => {
    await openPage(page, '/wordle.html', { authenticated: false });
    await page.locator('#start-button').click();
    await page.locator('#guess-input').fill('abide');
    await page.locator('#guess-form').press('Enter');
    await expect(page.locator('#wordle-status')).not.toContainText('not in the word bank');
    await expect(page.locator('#guess-count')).toHaveText(/1 \/ 6/);
  });

  test('starts with the selected settings and renders feedback rows', async ({ page }) => {
    await openPage(page, '/wordle.html');
    await page.locator('#word-length').fill('5');
    await page.locator('#max-guesses').fill('6');
    await page.locator('#start-button').click();
    await expect(page.locator('#play-panel')).toBeVisible();
    await expect(page.locator('.board-row')).toHaveCount(6);
    await page.locator('#guess-input').fill('crane');
    await page.locator('#guess-form').press('Enter');
    await expect(page.locator('.tile.correct')).toHaveCount(1);
    await expect(page.locator('#guess-count')).toHaveText('1 / 6');
  });

  test.skip('derives the guess range from word length and reflects both multipliers (legacy expectations)', async ({ page }) => {
    await openPage(page, '/wordle.html');
    await expect(page.locator('#max-guesses')).toHaveValue('5');
    await expect(page.locator('#modifier-value')).toHaveText('1.15×');
    await expect(page.locator('#max-guesses')).toHaveAttribute('min', '4');
    await expect(page.locator('#max-guesses')).toHaveAttribute('max', '9');
    await page.locator('#max-guesses').fill('4');
    await expect(page.locator('#modifier-value')).toHaveText('1.35×');
    await page.locator('#word-length').fill('6');
    await expect(page.locator('#max-guesses')).toHaveAttribute('min', '5');
    await expect(page.locator('#max-guesses')).toHaveAttribute('max', '10');
    await expect(page.locator('#max-guesses')).toHaveValue('5');
    await expect(page.locator('#modifier-value')).toHaveText('1.32×');
  });

  test('uses a 3x guess multiplier at the word length and reaches 1x at the maximum', async ({ page }) => {
    await openPage(page, '/wordle.html');
    await expect(page.locator('#max-guesses')).toHaveValue('6');
    await expect(page.locator('#modifier-value')).toHaveText('3.00\u00d7');
    await expect(page.locator('#max-guesses')).toHaveAttribute('min', '6');
    await expect(page.locator('#max-guesses')).toHaveAttribute('max', '11');
    await page.locator('#max-guesses').fill('11');
    await expect(page.locator('#modifier-value')).toHaveText('1.00\u00d7');
    await page.locator('#word-length').fill('6');
    await page.locator('#max-guesses').fill('6');
    await expect(page.locator('#max-guesses')).toHaveAttribute('min', '6');
    await expect(page.locator('#modifier-value')).toHaveText('3.45\u00d7');
  });

  test('shows the score and answer when the last guess completes the game', async ({ page }) => {
    await openPage(page, '/wordle.html');
    await page.locator('#start-button').click();
    await page.locator('#guess-input').fill('cabin');
    await page.locator('#guess-form').press('Enter');
    await expect(page.locator('#result-panel')).toBeVisible();
    await expect(page.locator('#result-score')).not.toHaveText('');
    await expect(page.locator('#result-answer')).not.toHaveText('—');
  });
});
