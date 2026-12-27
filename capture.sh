#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CAPTURE_URL="${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
CAPTURE_DIR="${CAPTURE_DIR:?Set CAPTURE_DIR outside the project for capture evidence}"
RUNTIME_DIR="${RUNTIME_DIR:-${PROJECT_DIR}/.omgithub}"
PLAYWRIGHT_ROOT="${HOME}/.local/share/omgithub-playwright"

case "$(cd "$(dirname "$CAPTURE_DIR")" && pwd)/$(basename "$CAPTURE_DIR")/" in
  "$PROJECT_DIR"/*) echo 'CAPTURE_DIR must be outside the project directory.' >&2; exit 1 ;;
esac

/usr/bin/time -p mkdir -p "$CAPTURE_DIR"
/usr/bin/time -p node --input-type=module - "$CAPTURE_URL" "$CAPTURE_DIR" "$PLAYWRIGHT_ROOT" <<'NODE'
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const [url, output, root] = process.argv.slice(2);
const require = createRequire(join(root, 'package.json'));
let chromium;
try {
  ({ chromium } = require('playwright'));
} catch (error) {
  console.error(`Playwright runtime unavailable: ${error.message}`);
  process.exit(75);
}

const configPath = join(root, process.platform === 'darwin' ? 'metal.json' : 'linux.json');
let config;
try {
  config = JSON.parse(readFileSync(configPath, 'utf8'));
} catch (error) {
  console.error(`Browser configuration unavailable: ${error.message}`);
  process.exit(75);
}
if (process.platform === 'linux') {
  try { process.env.DISPLAY ||= ':' + readFileSync(join(root, 'display'), 'utf8').trim(); }
  catch (error) { console.error(`Browser display unavailable: ${error.message}`); process.exit(75); }
}

const transient = error => Object.assign(error, { exitCode: 75 });
let browser;
let exitCode = 0;
try {
  browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }).catch(error => { throw transient(error); });
  for (const [name, width, height, isMobile] of [
    ['desktop', 1440, 900, false],
    ['mobile', 390, 844, true]
  ]) {
    let page;
    try {
      page = await browser.newPage({ viewport: { width, height }, isMobile, hasTouch: isMobile });
    } catch (error) { throw transient(error); }
    page.setDefaultTimeout(30000);
    const pageErrors = [];
    page.on('pageerror', error => pageErrors.push(error.message));
    let response;
    try {
      response = await page.goto(url, { waitUntil: 'load', timeout: 45000 });
    } catch (error) { throw transient(error); }
    if (!response) throw transient(new Error(`No response navigating to ${url}`));
    if (!response.ok()) {
      const status = response.status();
      throw Object.assign(new Error(`Preview returned HTTP ${status}: ${url}`), { exitCode: status >= 500 ? 75 : 1 });
    }
    try {
      await page.locator('body').waitFor({ state: 'visible' });
      await page.waitForFunction(() => {
        const body = document.body;
        const canvas = document.querySelector('canvas');
        return !!body && body.innerText.trim().length > 0 && !!canvas && canvas.width > 0 && canvas.height > 0;
      }, { timeout: 15000 });
      await page.waitForTimeout(900);
    } catch (error) {
      throw new Error(`Rendered-content check failed for ${name}: ${error.message}`);
    }
    if (pageErrors.length) throw new Error(`JavaScript error on ${name}: ${pageErrors.join('; ')}`);
    try {
      await page.screenshot({ path: join(output, `final-${name}.png`), timeout: 30000 });
    } catch (error) {
      if (error.name === 'TimeoutError' || !browser.isConnected()) throw transient(error);
      throw error;
    } finally {
      await page.close().catch(() => {});
    }
    console.log(`Captured ${name} (${width}x${height}) from ${url}`);
  }
} catch (error) {
  console.error(error);
  exitCode = error.exitCode || 1;
} finally {
  try { await browser?.close(); }
  catch (error) { console.error(`Browser close failed: ${error.message}`); exitCode ||= 75; }
}
process.exitCode = exitCode;
NODE
