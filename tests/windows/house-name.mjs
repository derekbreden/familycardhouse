// Run against the disposable local Worker described in relay/README.md.
import assert from 'node:assert/strict';
import { chromium } from 'playwright-core';

const origin = 'http://127.0.0.1:' + Number(process.argv[2] || 8964);
const create = await fetch(origin + '/v1/managed/create', {
  method: 'POST',
  headers: { Authorization: 'Bearer fch-local-practice-only', 'Content-Type': 'application/json' },
  body: JSON.stringify({ name: 'Sunday Pitch', host_name: 'Grandpa' }),
});
assert.equal(create.status, 201);
const { house_id, admin_token } = await create.json();
const base = origin + '/v1/managed/' + house_id;
const browser = await chromium.launch({ channel: process.platform === 'win32' ? 'msedge' : 'chrome' });
try {
  const host = await browser.newPage();
  const guest = await browser.newPage({ viewport: { width: 390, height: 844 } });
  const errors = [];
  for (const page of [host, guest]) {
    page.setDefaultTimeout(8000);
    page.on('pageerror', error => errors.push(error.message));
  }
  const plan = await fetch(base + '/api/admin/invitation', {
    method: 'PUT',
    headers: { Authorization: 'Bearer ' + admin_token, 'Content-Type': 'application/json' },
    body: JSON.stringify({ game: 'pitch' }),
  });
  assert.equal(plan.status, 200);
  const house = async () => (await fetch(base + '/api/house', {
    headers: { Authorization: 'Bearer ' + admin_token },
  })).json();
  const { invite_url } = await house();
  await host.goto(base + '/#admin=' + admin_token);
  await host.locator('#lobby-brand').waitFor();
  assert.equal(await host.title(), 'Family Card House');
  assert.equal(await host.innerText('#lobby-brand strong'), 'Family Cardhouse');
  assert.equal(await host.innerText('#house-title'), 'Sunday Pitch');
  const name = host.locator('#host-edit-name');
  const slug = host.locator('#host-edit-slug');
  const edit = host.locator('#host-edit-identity summary');
  const save = host.locator('#host-save-identity');
  const open = async () => {
    const refreshed = host.waitForResponse(r => r.url() === base + '/api/house');
    await host.locator('#btn-host-drawer').click();
    await refreshed;
    await edit.click();
  };
  await open();
  assert.equal(await name.getAttribute('autocorrect'), 'off');
  await guest.goto(invite_url);
  await guest.locator('#guest-name').fill('May');
  await guest.locator('#door-auto-audio').uncheck();
  await guest.locator('#door-auto-video').uncheck();

  for (const spelling of ['Family Cardhouse', 'Family Card House']) {
    await name.fill(spelling);
    await slug.focus();
    if (spelling === 'Family Cardhouse') {
      await guest.locator('#btn-sit').click();
      await guest.locator('#lobby-brand').waitFor();
      await host.waitForFunction(() => document.querySelector('#lobby-view').textContent.includes('May'));
    } else {
      await guest.reload();
      await guest.locator('#lobby-brand').waitFor();
    }
    assert.equal(await name.inputValue(), spelling);
    const request = host.waitForRequest(r => r.url() === base + '/api/admin/house' && r.method() === 'PUT');
    await save.click();
    assert.deepEqual((await request).postDataJSON(), { name: spelling });
    await guest.waitForFunction(s => document.querySelector('#house-title').textContent === s, spelling);
    assert.equal((await house()).invite_url, invite_url);
    assert.equal(await guest.innerText('#lobby-brand strong'), 'Family Cardhouse');
    await edit.click();
  }
  // Before the first save reaches the server, put the space back. The draft
  // now matches the original by coincidence, but is a new edit.
  let release;
  const hold = new Promise(resolve => { release = resolve; });
  await host.route('**/api/admin/house', async route => {
    await hold;
    await route.continue();
  }, { times: 1 });
  await name.fill('Family Cardhouse');
  const sending = host.waitForRequest(r => r.url() === base + '/api/admin/house');
  await save.click();
  await sending;
  await name.fill('Family Card House');
  await slug.focus();
  release();
  await guest.waitForFunction(() => document.querySelector('#house-title').textContent === 'Family Cardhouse');
  await host.waitForFunction(() => !document.querySelector('#host-save-identity').disabled);
  assert.equal(await name.inputValue(), 'Family Card House');
  assert.equal(await name.isVisible(), true);
  await save.click();
  await guest.waitForFunction(() => document.querySelector('#house-title').textContent === 'Family Card House');
  assert.equal((await house()).invite_url, invite_url);
  await edit.click();
  await name.fill('Temporary');
  await host.keyboard.press('Escape');
  await open();
  assert.equal(await name.inputValue(), 'Family Card House');
  assert.deepEqual(errors, []);
  console.log('One invitation, both spellings, with an arrival, a return and an edit during Save.');
} finally {
  await browser.close();
}
