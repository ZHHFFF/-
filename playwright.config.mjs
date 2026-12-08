import { defineConfig, devices } from '@playwright/test';

const executablePath = process.env.CHROMIUM_EXECUTABLE;
const proxy = process.env.PLAYWRIGHT_PROXY_SERVER;
const proxyCaPin = process.env.PLAYWRIGHT_TRUST_PROXY_CA_SPKI;
export default defineConfig({
  testDir: './test',
  testMatch: 'browser.spec.mjs',
  timeout: 65000,
  workers: 1,
  use: {
    ...devices['Pixel 7'],
    baseURL: 'http://127.0.0.1:4173',
    ...(proxy ? { proxy: { server: proxy, bypass: '127.0.0.1,localhost' } } : {}),
    launchOptions: {
      ...(executablePath ? { executablePath } : {}),
      ...(proxyCaPin ? { args: ['--ignore-certificate-errors-spki-list=' + proxyCaPin] } : {}),
    },
  },
  webServer: {
    command: 'npm run build && npm run serve',
    url: 'http://127.0.0.1:4173',
  },
});
