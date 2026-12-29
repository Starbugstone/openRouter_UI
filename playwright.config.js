import { defineConfig, devices } from '@playwright/test';
// SITE_URL points the same tests at an already running build, such as the Apache release in
// tests/o2switch/site-test.sh, instead of the dev server.
const siteUrl = process.env.SITE_URL;
export default defineConfig({
  testDir: './tests/e2e',
  fullyParallel: true,
  forbidOnly: Boolean(process.env.CI),
  retries: process.env.CI ? 1 : 0,
  use: { baseURL: siteUrl || 'http://127.0.0.1:4178', trace: 'retain-on-failure' },
  projects: [{ name: 'chromium', use: { ...devices['Desktop Chrome'] } }],
  webServer: siteUrl ? undefined : { command: 'npm run dev -- --host 0.0.0.0 --port 4178 --strictPort', url: 'http://127.0.0.1:4178', reuseExistingServer: !process.env.CI }
});
