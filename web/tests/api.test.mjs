import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createAppServer } from '../server/index.mjs';

function makeTempDB() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'tft-web-test-'));
  return { dir, dbPath: path.join(dir, 'test.sqlite') };
}

test('TFTOverlay Web Portal API: auth, VietQR checkout, signed webhook, device limit & download', async (t) => {
  const { dir, dbPath } = makeTempDB();
  const fakeZip = path.join(dir, 'fake_app.zip');
  fs.writeFileSync(fakeZip, Buffer.from('PK\x03\x04TESTZIPCONTENT'));
  process.env.RELEASE_ZIP_PATH = fakeZip;
  process.env.PAYMENT_WEBHOOK_SECRET = 'test_secret_123';
  process.env.ADMIN_EMAIL = 'admin@tftoverlay.vn';

  const server = createAppServer({ dbPath });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const addr = server.address();
  const baseUrl = `http://127.0.0.1:${addr.port}`;

  t.after(async () => {
    await new Promise((resolve) => server.close(resolve));
    fs.rmSync(dir, { recursive: true, force: true });
    delete process.env.RELEASE_ZIP_PATH;
  });

  // 1. Health & Meta summary & Plans
  const healthRes = await fetch(`${baseUrl}/api/health`);
  assert.equal(healthRes.status, 200);
  const health = await healthRes.json();
  assert.equal(health.ok, true);

  const metaRes = await fetch(`${baseUrl}/api/meta/summary`);
  assert.equal(metaRes.status, 200);
  const meta = await metaRes.json();
  assert.ok(meta.comps.length >= 5, 'Should return real Set 19 meta comps');

  // 2. Register user & create VietQR Checkout Order
  const regRes = await fetch(`${baseUrl}/api/auth/register`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'player1@tft.vn', displayName: 'Player1', password: 'password123' })
  });
  assert.equal(regRes.status, 201);
  const regData = await regRes.json();
  assert.equal(regData.user.role, 'user');
  const token = regData.token;

  const ckRes = await fetch(`${baseUrl}/api/billing/checkout`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
    body: JSON.stringify({ planId: 'pro_season', paymentMethod: 'vietqr' })
  });
  assert.equal(ckRes.status, 201);
  const ckData = await ckRes.json();
  assert.equal(ckData.order.amountVND, 199000);
  assert.ok(ckData.vietqr.memo.includes(ckData.order.orderCode));

  // 3. Reject invalid webhook signature, accept valid HMAC webhook -> issues TFTP key
  const hookPayload = JSON.stringify({ orderCode: ckData.order.orderCode });
  const badHook = await fetch(`${baseUrl}/api/webhooks/payment`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-webhook-signature': 'bad_sig' },
    body: hookPayload
  });
  assert.equal(badHook.status, 401);

  const validSig = crypto.createHmac('sha256', 'test_secret_123').update(hookPayload).digest('hex');
  const goodHook = await fetch(`${baseUrl}/api/webhooks/payment`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-webhook-signature': validSig },
    body: hookPayload
  });
  assert.equal(goodHook.status, 200);
  const hookJson = await goodHook.json();
  assert.match(hookJson.licenseKey, /^TFTP-[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{4}$/);

  // 4. macOS Client Activation -> allows 2 Macs, blocks 3rd Mac with 409, unbind allows 3rd Mac
  for (const [idx, hw] of ['hw-mac-1', 'hw-mac-2'].entries()) {
    const act = await fetch(`${baseUrl}/api/v1/client/activate`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        licenseKey: hookJson.licenseKey,
        hardwareId: hw,
        deviceName: `MacBook-${idx + 1}`,
        macosVersion: '15.2'
      })
    });
    assert.equal(act.status, 200);
    const actData = await act.json();
    assert.equal(actData.valid, true);
    assert.equal(actData.activeDevices, idx + 1);
    assert.ok(actData.otaHudLayouts['2560x1440_ui100']);
  }

  const thirdMac = await fetch(`${baseUrl}/api/v1/client/activate`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ licenseKey: hookJson.licenseKey, hardwareId: 'hw-mac-3', deviceName: 'MacMini-3' })
  });
  assert.equal(thirdMac.status, 409);

  // Unbind device 1 via dashboard API
  const dashRes = await fetch(`${baseUrl}/api/dashboard`, { headers: { Authorization: `Bearer ${token}` } });
  const dashData = await dashRes.json();
  assert.equal(dashData.devices.length, 2);

  const delRes = await fetch(`${baseUrl}/api/licenses/devices/${dashData.devices[0].id}`, {
    method: 'DELETE',
    headers: { Authorization: `Bearer ${token}` }
  });
  assert.equal(delRes.status, 200);

  const retryThird = await fetch(`${baseUrl}/api/v1/client/activate`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ licenseKey: hookJson.licenseKey, hardwareId: 'hw-mac-3', deviceName: 'MacMini-3' })
  });
  assert.equal(retryThird.status, 200);

  // 5. Release .zip download & download counter
  const dlRes = await fetch(`${baseUrl}/api/releases/download`);
  assert.equal(dlRes.status, 200);
  const dlBuf = Buffer.from(await dlRes.arrayBuffer());
  assert.ok(dlBuf.toString().includes('TESTZIPCONTENT'));

  const relMeta = await (await fetch(`${baseUrl}/api/releases/latest`)).json();
  assert.equal(relMeta.downloadCount, 1);

  // 6. Admin Console isolation & Direct Grant
  const nonAdminRes = await fetch(`${baseUrl}/api/admin/overview`, { headers: { Authorization: `Bearer ${token}` } });
  assert.equal(nonAdminRes.status, 403);

  const adminReg = await fetch(`${baseUrl}/api/auth/register`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'admin@tftoverlay.vn', displayName: 'Founder', password: 'adminpassword123' })
  });
  const adminToken = (await adminReg.json()).token;
  const adminOv = await fetch(`${baseUrl}/api/admin/overview`, { headers: { Authorization: `Bearer ${adminToken}` } });
  assert.equal(adminOv.status, 200);
  const adminData = await adminOv.json();
  assert.equal(adminData.stats.revenueVND, 199000);
  assert.equal(adminData.stats.downloadsCount, 1);
});
