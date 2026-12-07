import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { createAppServer } from '../server/index.mjs';
import { RELEASE_VERSION, FALLBACK_WIN_RELEASE_URL } from '../server/releaseService.mjs';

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

  const fullDbRes = await fetch(`${baseUrl}/api/meta/database`);
  assert.equal(fullDbRes.status, 200);
  const fullDb = await fullDbRes.json();
  assert.ok(fullDb.comps.length >= 40, 'Should return full 63 Set 19 comps');
  assert.ok(fullDb.comps[0].steps.length >= 4, 'Comps should include level steps');
  assert.ok(fullDb.units.length >= 80, 'Should return full Set 19 units');
  assert.ok(fullDb.items.length >= 100, 'Should return full Set 19 items');
  assert.ok(fullDb.augments.length >= 300, 'Should return full Set 19 augments');
  assert.equal(fullDb.components.length, 10, 'Should return 10 base components');
  assert.ok(fullDb.artifacts.length >= 20, 'Should return Set 19 Ornn artifacts');
  assert.ok(fullDb.encounters.length >= 15, 'Should return Set 19 encounters');
  assert.ok(fullDb.cashoutTables.length >= 5, 'Should return Set 19 mechanic cashout tables');
  assert.ok(fullDb.earlyOpeners.length >= 5, 'Should return Set 19 Stage 2 early openers');
  assert.ok(Array.isArray(fullDb.earlyOpeners[0].slammableItems) && fullDb.earlyOpeners[0].slammableItems.length >= 1, 'Openers should include slammableItems for TFTFlow');
  assert.ok(fullDb.earlyOpeners.some((op) => (op.pivotComps || []).length >= 2), 'Openers should branch to 2+ pivotComps');
  assert.ok(fullDb.units.some((u) => Array.isArray(u.itemDeltas) && u.itemDeltas.length >= 1), 'Units should expose conditional itemDeltas');
  assert.ok(Array.isArray(fullDb.comps[0].componentCounts) && fullDb.comps[0].componentCounts.length >= 1, 'Comps should include componentCounts');
  assert.ok(typeof fullDb.units[0].code === 'string' && fullDb.units[0].code.length >= 1, 'Units should include team builder code');
  assert.ok(typeof fullDb.comps[0].splashUrl === 'string' && fullDb.comps[0].splashUrl.includes('championsplashes'), 'Comps should include hero splash art URL');
  assert.ok(Array.isArray(fullDb.comps[0].activeTraits) && fullDb.comps[0].activeTraits.length >= 1, 'Comps should include structured activeTraits with tierStyle');
  assert.ok(typeof fullDb.traits[0].iconUrl === 'string' && fullDb.traits[0].iconUrl.includes('/traits/'), 'Traits should include official trait icon URL');
  assert.ok(typeof fullDb.units[0].splashUrl === 'string' && fullDb.units[0].splashUrl.includes('championsplashes'), 'Units should include splashUrl');
  assert.ok(Array.isArray(fullDb.curatedPlaybooks) && fullDb.curatedPlaybooks.length >= 7, 'Should return >= 7 curated Challenger playbooks');
  assert.ok(fullDb.comps[0].augmentsByRarity && Array.isArray(fullDb.comps[0].augmentsByRarity.Silver), 'Comps should include augmentsByRarity buckets');
  assert.ok(Array.isArray(fullDb.comps[0].steps[0].activeTraits), 'Comp steps should include activeTraits');
  assert.ok((fullDb.comps[0].units[0]?.items?.length || 0) > 0, 'Carries with items should appear first in comp units');
  const linkedCuratedComp = fullDb.comps.find((c) => c.id === '430001');
  assert.equal(linkedCuratedComp?.isCurated, true, 'Linked comp 430001 should include curatedGuide metadata');
  assert.ok((linkedCuratedComp?.curatedGuide?.commitWhen || []).length >= 2, 'Curated comp should include commit triggers');

  // 1b. v5.4 Hybrid TFTAcademy Intelligence checks
  assert.ok(fullDb.units.filter((u) => u.curatedBIS?.coreCraftables?.length === 3).length >= 80, 'Units should include 3-item Challenger core craftable BIS');
  assert.ok(fullDb.units.filter((u) => u.curatedBIS?.coreCraftables?.length === 3 && u.curatedBIS?.radiants?.length >= 1).length >= 35, 'Carry/tank units should include 4-layer Challenger BIS with Radiant upgrades');
  assert.ok(fullDb.items.some((i) => i.category === 'Ánh Sáng' && i.proTier), 'Items should include Radiant items with Pro Tier');
  assert.ok(fullDb.items.some((i) => i.proTier === 'S'), 'Items should include Challenger S-tier ratings');
  assert.ok(fullDb.augments.some((a) => a.stageTiers && a.stageTiers['2-1'] && a.stageTiers['4-2']), 'Augments should include stage-split tiers (2-1/3-2/4-2)');
  assert.ok(fullDb.comps.filter((c) => Array.isArray(c.augmentPriority) && c.augmentPriority.length >= 2 && c.stageNotes?.stage2VI).length >= 40, 'Comps should include TFTAcademy augment priority & Stage 2-4 notes');
  assert.ok(fullDb.comps.some((c) => c.isSituational === true && c.proTier === 'X'), 'Comps should expose situational X-tier markers');
  assert.ok(fullDb.comps.some((c) => Array.isArray(c.proCarouselChain) && c.proCarouselChain.length >= 2 && Array.isArray(c.maxCapSwaps) && c.maxCapSwaps.length >= 1), 'Comps should include pro carousel chain & Lv9/10 Max Cap swaps');

  const pbRes = await fetch(`${baseUrl}/api/meta/playbooks`);
  assert.equal(pbRes.status, 200);
  const pbData = await pbRes.json();
  assert.equal(pbRes.ok, true);
  assert.ok(pbData.count >= 7 && pbData.playbooks.length >= 7, 'Playbooks endpoint should return 7+ curated playbooks from SQLite');
  assert.ok(pbData.playbooks[0].curatedGuide.unlockSecrets.length >= 3, 'Curated playbooks should include Set 19 unlock secrets');

  const guestUserComps = await (await fetch(`${baseUrl}/api/user-comps`)).json();
  assert.equal(guestUserComps.authenticated, false);
  assert.deepEqual(guestUserComps.comps, []);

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

  const removedHw = dashData.devices[0].hardwareId;
  const keptHw = dashData.devices[1].hardwareId;

  const delRes = await fetch(`${baseUrl}/api/licenses/devices/${dashData.devices[0].id}`, {
    method: 'DELETE',
    headers: { Authorization: `Bearer ${token}` }
  });
  assert.equal(delRes.status, 200);

  // Verify endpoint rejects unbound device with 403 and accepts active device
  const verifyUnbound = await fetch(`${baseUrl}/api/v1/client/verify`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ licenseKey: hookJson.licenseKey, hardwareId: removedHw })
  });
  assert.equal(verifyUnbound.status, 403);

  const verifyBound = await fetch(`${baseUrl}/api/v1/client/verify`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ licenseKey: hookJson.licenseKey, hardwareId: keptHw })
  });
  assert.equal(verifyBound.status, 200);
  const verifyData = await verifyBound.json();
  assert.equal(verifyData.valid, true);

  const retryThird = await fetch(`${baseUrl}/api/v1/client/activate`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ licenseKey: hookJson.licenseKey, hardwareId: 'hw-mac-3', deviceName: 'MacMini-3' })
  });
  assert.equal(retryThird.status, 200);

  // 5. Release .zip HEAD + GET download & download counter
  const headLocalRes = await fetch(`${baseUrl}/api/releases/download`, { method: 'HEAD' });
  assert.equal(headLocalRes.status, 200);

  const dlRes = await fetch(`${baseUrl}/api/releases/download`);
  assert.equal(dlRes.status, 200);
  const dlBuf = Buffer.from(await dlRes.arrayBuffer());
  assert.ok(dlBuf.toString().includes('TESTZIPCONTENT'));

  const relMeta = await (await fetch(`${baseUrl}/api/releases/latest`)).json();
  assert.equal(relMeta.downloadCount, 1);

  // Docker/Cloud fallback: when no local zip exists, HEAD & GET /api/releases/download respond with 302 to GitHub Release
  process.env.RELEASE_ZIP_PATH = path.join(dir, 'missing_docker_zip.zip');
  const cloudMeta = await (await fetch(`${baseUrl}/api/releases/latest`)).json();
  assert.equal(cloudMeta.available, true);
  assert.ok(cloudMeta.externalRedirectUrl && cloudMeta.externalRedirectUrl.includes(`releases/download/v${RELEASE_VERSION}`));
  const headRedirect = await fetch(`${baseUrl}/api/releases/download`, { method: 'HEAD', redirect: 'manual' });
  assert.equal(headRedirect.status, 302);
  const redirectRes = await fetch(`${baseUrl}/api/releases/download`, { redirect: 'manual' });
  assert.equal(redirectRes.status, 302);
  assert.ok((redirectRes.headers.get('location') || '').includes(`TFTOverlay-macOS-arm64-v${RELEASE_VERSION}.zip`));
  process.env.RELEASE_ZIP_PATH = fakeZip;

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
  assert.equal(adminData.stats.downloadsCount, 2);

  // 7. Custom User Comps CRUD (/api/user-comps)
  const saveCompRes = await fetch(`${baseUrl}/api/user-comps`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
    body: JSON.stringify({
      id: 'my-test-jazz',
      title: 'Test Jazz Custom',
      playstyle: 'Fast 9',
      teamCode: '02001002TFTSet19',
      slots: [
        { row: 0, col: 1, apiName: 'DA_Rell19', star: 2, isCore: true, items: ['Giáp Máu Warmog'] },
        { row: 3, col: 6, apiName: 'DA_19_Ahri', star: 2, isCore: true, items: ['Bùa Xanh'] }
      ]
    })
  });
  assert.equal(saveCompRes.status, 200);
  const savedComp = await saveCompRes.json();
  assert.equal(savedComp.ok, true);
  assert.equal(savedComp.comp.slots.length, 2);

  const listCompRes = await (await fetch(`${baseUrl}/api/user-comps`, { headers: { Authorization: `Bearer ${token}` } })).json();
  assert.equal(listCompRes.authenticated, true);
  assert.equal(listCompRes.comps.length, 1);
  assert.equal(listCompRes.comps[0].title, 'Test Jazz Custom');

  const delCompRes = await fetch(`${baseUrl}/api/user-comps/my-test-jazz`, {
    method: 'DELETE',
    headers: { Authorization: `Bearer ${token}` }
  });
  assert.equal(delCompRes.status, 200);
  const listAfterDel = await (await fetch(`${baseUrl}/api/user-comps`, { headers: { Authorization: `Bearer ${token}` } })).json();
  assert.equal(listAfterDel.comps.length, 0);

  // 8. Synced 5-Axis GPI + 8-Player EoG Forensics Report (/api/v1/client/gpi-reports)
  const gpiPost = await fetch(`${baseUrl}/api/v1/client/gpi-reports`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      playerName: 'TestMacVN#19',
      profile: {
        gamesCount: 5,
        avgPlacement: 3.2,
        top4Rate: 80.0,
        winRate: 20.0,
        avgGPI: { overall: 86, economy: 88, tempo: 84, itemization: 90, upgrade: 85, survivability: 83 },
        topPlaybookTitle: 'Cổ Điển Jhin & Vladimir',
        primaryLeakVI: 'Ổn định các trục chính.'
      },
      report: {
        id: '990042',
        placement: 2,
        playerName: 'TestMacVN#19',
        coachInsightsVI: ['🏆 Top #2 • Giữ lãi tốt Stage 3.'],
        lobbyStandings: [
          { placement: 1, playerName: 'Opp1', isMe: false, units: [{ apiName: 'DA_19_Ahri', nameVI: 'Ahri', starLevel: 2 }], contestedUnitsVI: [], contestedCopiesCount: 0 },
          { placement: 2, playerName: 'TestMacVN#19', isMe: true, units: [{ apiName: 'DA_Jhin19', nameVI: 'Jhin', starLevel: 2 }], contestedUnitsVI: [], contestedCopiesCount: 0 }
        ]
      }
    })
  });
  assert.equal(gpiPost.status, 201);
  const gpiPosted = await gpiPost.json();
  assert.ok(gpiPosted.id && gpiPosted.id.startsWith('gpi_'));

  const gpiFetch = await fetch(`${baseUrl}/api/v1/client/gpi-reports/${gpiPosted.id}`);
  assert.equal(gpiFetch.status, 200);
  const gpiBody = await gpiFetch.json();
  assert.equal(gpiBody.playerName, 'TestMacVN#19');
  assert.equal(gpiBody.report.lobbyStandings.length, 2);
});

test('v5.0 Player Lookup, Leaderboards, Lobby Scout & Admin Riot Key Dual-Provider', async (t) => {
  const { dir, dbPath } = makeTempDB();
  let riotStatusCalls = 0;
  let trackerHits = 0;

  const mockPlayerNextData = {
    props: {
      pageProps: {
        initialData: {
          playerInfo: {
            profileIconId: 7011,
            name: 'SSC MeoM3o',
            region: 'vn2',
            tag: '3636',
            puuid: 'mock-puuid-meom3o',
            localRank: [1, 0.001],
            rankedLeague: ['CHALLENGER I', 1245]
          },
          queueSeasonStats: {
            '1100': { games: 120, avgPlace: 3.45, top4: 84, win: 34 }
          },
          rankHistory: [[1796548000, 'CHALLENGER I', 1245, 120], [1796540000, 'CHALLENGER I', 1190, 118]],
          matches: [
            {
              id: 'VN2_9001',
              dateTime: 1796549000000,
              duration: 2100,
              queueId: 1100,
              info: {
                level: 9,
                lastRound: 35,
                placement: 1,
                units: [
                  { id: 'DA_Jhin19', tier: 2, items2: ['DA_InfinityEdge', 'DA_LastWhisper', 'DA_GiantSlayer'] },
                  { id: 'DA_Vladimir19', tier: 2, items2: ['DA_WarmogsArmor'] },
                  { id: 'DA_Thresh19', tier: 2, items2: [] }
                ]
              }
            }
          ]
        }
      }
    }
  };

  const mockLeaderboardNextData = {
    props: {
      pageProps: {
        data: {
          date: '2026-12-06T10:00:00Z',
          thresholds: [600, 300],
          entries: [
            {
              num: 0,
              region: 'vn2',
              playerName: 'SSC MeoM3o',
              tag: '3636',
              rank: ['CHALLENGER I', 1245],
              games: 120,
              top4: 84,
              won: 34,
              mostPlayedUnits: ['DA_Jhin19', 'DA_Vladimir19']
            }
          ]
        }
      }
    }
  };

  const mockFetch = async (url, opts = {}) => {
    const u = String(url);
    if (u.includes('platform-data')) {
      riotStatusCalls += 1;
      return new Response(JSON.stringify({ id: 'VN2', name: 'Vietnam' }), { status: 200 });
    }
    if (u.includes('asia.api.riotgames.com/riot/account/v1/accounts/by-riot-id/')) {
      return new Response(JSON.stringify({ puuid: 'riot-puuid-demo', gameName: 'RiotDemo', tagLine: 'VN2' }), { status: 200 });
    }
    if (u.includes('asia.api.riotgames.com/riot/account/v1/accounts/by-puuid/')) {
      return new Response(JSON.stringify({ puuid: 'chal-puuid-1', gameName: 'SSC MeoM3o', tagLine: '3636' }), { status: 200 });
    }
    if (u.includes('/tft/league/v1/challenger')) {
      return new Response(JSON.stringify({ tier: 'CHALLENGER', entries: [{ puuid: 'chal-puuid-1', leaguePoints: 1300, wins: 84, losses: 36 }] }), { status: 200 });
    }
    if (u.includes('/tft/league/v1/grandmaster') || u.includes('/tft/league/v1/master')) {
      return new Response(JSON.stringify({ entries: [] }), { status: 200 });
    }
    if (u.includes('/tft/league/v1/by-puuid/')) {
      return new Response(JSON.stringify([{ queueType: 'RANKED_TFT', tier: 'GRANDMASTER', rank: 'I', leaguePoints: 612, wins: 40, losses: 30 }]), { status: 200 });
    }
    if (u.includes('/tft/summoner/v1/summoners/by-puuid/')) {
      return new Response(JSON.stringify({ puuid: 'riot-puuid-demo', profileIconId: 28 }), { status: 200 });
    }
    if (u.includes('/tft/match/v1/matches/by-puuid/')) {
      return new Response(JSON.stringify(['VN2_MATCH_1']), { status: 200 });
    }
    if (u.includes('/tft/match/v1/matches/VN2_MATCH_1')) {
      return new Response(JSON.stringify({
        info: {
          game_datetime: 1796549000000,
          game_length: 2050,
          queue_id: 1100,
          participants: [
            {
              puuid: 'riot-puuid-demo',
              riotIdGameName: 'RiotDemo',
              riotIdTagline: 'VN2',
              level: 8,
              last_round: 32,
              placement: 2,
              units: [
                { character_id: 'DA_Jhin19', tier: 2, itemNames: ['DA_InfinityEdge', 'DA_LastWhisper'] },
                { character_id: 'DA_Thresh19', tier: 2, itemNames: [] },
                { character_id: 'DA_Vladimir19', tier: 2, itemNames: ['DA_WarmogsArmor'] }
              ]
            },
            {
              puuid: 'opp-puuid-1',
              riotIdGameName: 'OpponentOne',
              riotIdTagline: 'VN2',
              level: 8,
              last_round: 34,
              placement: 1,
              units: [{ character_id: 'DA_Jhin19', tier: 2, itemNames: ['DA_GuinsoosRageblade'] }]
            }
          ]
        }
      }), { status: 200 });
    }
    if (u.includes('tactics.tools/leaderboards/vn')) {
      trackerHits += 1;
      const html = `<html><script id="__NEXT_DATA__" type="application/json">${JSON.stringify(mockLeaderboardNextData)}</script></html>`;
      return new Response(html, { status: 200 });
    }
    if (u.includes('tactics.tools/player/vn/')) {
      trackerHits += 1;
      const html = `<html><script id="__NEXT_DATA__" type="application/json">${JSON.stringify(mockPlayerNextData)}</script></html>`;
      return new Response(html, { status: 200 });
    }
    return new Response('Not found', { status: 404 });
  };

  process.env.ADMIN_EMAIL = 'admin@tftoverlay.vn';
  const server = createAppServer({ dbPath, fetchImpl: mockFetch });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const addr = server.address();
  const baseUrl = `http://127.0.0.1:${addr.port}`;

  t.after(async () => {
    await new Promise((resolve) => server.close(resolve));
    fs.rmSync(dir, { recursive: true, force: true });
  });

  // 1. Zero-Key Live Tracker Lookup + SQLite Cache
  const pRes = await fetch(`${baseUrl}/api/players/lookup?region=VN2&riotId=${encodeURIComponent('SSC MeoM3o#3636')}`);
  assert.equal(pRes.status, 200);
  const prof = await pRes.json();
  assert.equal(prof.riotId, 'SSC MeoM3o#3636');
  assert.equal(prof.matches.length, 1);
  assert.equal(prof.matches[0].units[0].nameVI, 'Jhin');
  assert.ok(prof.gpi.economy >= 50 && prof.gpi.itemization >= 50);

  const hitsAfterFirst = trackerHits;
  const cachedRes = await fetch(`${baseUrl}/api/players/lookup?region=VN2&riotId=${encodeURIComponent('SSC MeoM3o#3636')}`);
  assert.equal(cachedRes.status, 200);
  const cachedProf = await cachedRes.json();
  assert.equal(cachedProf.cached, true);
  assert.equal(trackerHits, hitsAfterFirst, 'Second lookup must hit SQLite cache');

  // 2. Regional Leaderboard
  const lbRes = await fetch(`${baseUrl}/api/players/leaderboard?region=VN2&limit=10`);
  assert.equal(lbRes.status, 200);
  const lb = await lbRes.json();
  assert.equal(lb.entries[0].riotId, 'SSC MeoM3o#3636');
  assert.equal(lb.entries[0].topUnits[0].nameVI, 'Jhin');

  // 3. Multi-Search Lobby Scout + Recent List
  const scoutRes = await fetch(`${baseUrl}/api/players/lobby-scout`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ region: 'VN2', players: ['SSC MeoM3o#3636'] })
  });
  assert.equal(scoutRes.status, 200);
  const scoutData = await scoutRes.json();
  assert.equal(scoutData.players[0].found, true);
  assert.equal(scoutData.players[0].rankShortBadge, 'TĐ 1245');

  const recentRes = await fetch(`${baseUrl}/api/players/recent`);
  assert.equal(recentRes.status, 200);
  const recentData = await recentRes.json();
  assert.ok(recentData.recent.length >= 1);

  // 4. Admin Riot Key hot-config & Riot Official API switching
  const admReg = await fetch(`${baseUrl}/api/auth/register`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'admin@tftoverlay.vn', displayName: 'Admin', password: 'password123' })
  });
  const admToken = (await admReg.json()).token;

  const saveKeyRes = await fetch(`${baseUrl}/api/admin/riot-key`, {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${admToken}` },
    body: JSON.stringify({ apiKey: 'RGAPI-11111111-2222-3333-4444-555555555555' })
  });
  assert.equal(saveKeyRes.status, 200);
  const saveKeyData = await saveKeyRes.json();
  assert.equal(saveKeyData.testOk, true);
  assert.equal(riotStatusCalls, 1);

  const riotPlayerRes = await fetch(`${baseUrl}/api/players/lookup?region=VN2&riotId=${encodeURIComponent('RiotDemo#VN2')}`);
  assert.equal(riotPlayerRes.status, 200);
  const riotProf = await riotPlayerRes.json();
  assert.equal(riotProf.source, 'Riot Official API');
  assert.equal(riotProf.tier, 'GRANDMASTER');
  assert.equal(riotProf.lp, 612);
  assert.ok(riotProf.summonerIconUrl && riotProf.summonerIconUrl.includes('/28.jpg'));
  assert.equal(riotProf.carryUnits[0].nameVI, 'Jhin');
  assert.equal(riotProf.matches[0].participants.length, 2);
  assert.ok(riotProf.matches[0].participants[0].contestedUnitsVI.includes('Jhin'));

  const hybridLbRes = await fetch(`${baseUrl}/api/players/leaderboard?region=VN2&limit=10&refresh=1`);
  assert.equal(hybridLbRes.status, 200);
  const hybridLb = await hybridLbRes.json();
  assert.equal(hybridLb.entries[0].riotId, 'SSC MeoM3o#3636');
  assert.equal(hybridLb.entries[0].lp, 1300);
  assert.ok(hybridLb.entries[0].topUnits.length >= 2, 'Hybrid leaderboard should preserve topUnits even with RIOT_API_KEY active');

  // 5. Domain verification /riot.txt route + admin endpoint
  const riotTxt404 = await fetch(`${baseUrl}/riot.txt`);
  assert.equal(riotTxt404.status, 404);
  const saveTxtRes = await fetch(`${baseUrl}/api/admin/riot-txt`, {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${admToken}` },
    body: JSON.stringify({ token: 'riot-verify-token-998877' })
  });
  assert.equal(saveTxtRes.status, 200);
  const riotTxt200 = await fetch(`${baseUrl}/riot.txt`);
  assert.equal(riotTxt200.status, 200);
  assert.equal(await riotTxt200.text(), 'riot-verify-token-998877');
});

test('v5.5 Set 19 Pure Player Engine, 8-Player Match Detail API, BXH TierCounts & Chat Lobby Sanitizer', async (t) => {
  const { dir, dbPath } = makeTempDB();
  let matchDetailFetches = 0;

  const mockStats2 = {
    playerInfo: {
      profileIconId: 7128,
      name: 'SSC Inusaki',
      region: 'vn2',
      tag: 'giang',
      puuid: 'puuid-inusaki',
      localRank: [26, 0.0000372],
      rankedLeague: ['GRANDMASTER I', 520],
      setsRanks: [
        { set: 190, ranked: [1796600000, 'GRANDMASTER I', 520, 99], played: true },
        { set: 180, ranked: [1790000000, 'CHALLENGER I', 810, 220], played: true }
      ]
    },
    queueSeasonStats: {
      1100: { games: 99, avgPlace: 3.35, top4: 71, win: 32 }
    },
    rankHistory: [[1796600000, 'GRANDMASTER I', 520, 99], [1796580000, 'GRANDMASTER I', 478, 98]],
    matches: [
      {
        id: 'VN2_SET19_1',
        dateTime: 1796600000000,
        duration: 2150,
        patch: 16240,
        queueId: 1100,
        rankAfter: ['GRANDMASTER I', 520],
        lpDiff: 42,
        info: {
          level: 9,
          lastRound: 34,
          placement: 1,
          units: [
            { id: 'DA_Jhin19', tier: 2, items2: ['DA_InfinityEdge', 'DA_Component_RecurveBow'] },
            { id: 'DA_Vladimir19', tier: 2, items2: ['DA_WarmogsArmor'] },
            { id: 'DA_Thresh19', tier: 2, items2: [] },
            { id: 'DA_19_Ahri', tier: 2, items2: [] }
          ]
        }
      },
      {
        id: 'VN2_OLD_SET18',
        dateTime: 1793000000000,
        duration: 1900,
        patch: 16220,
        queueId: 1090,
        info: {
          level: 8,
          lastRound: 29,
          placement: 7,
          units: [{ id: 'DA_18_Kennen', tier: 2, items2: [] }]
        }
      }
    ]
  };

  const mockMatch8P = {
    id: 'VN2_SET19_1',
    ranks: {
      'SSC Inusaki': ['GRANDMASTER I', 520],
      'Opponent B': ['CHALLENGER I', 740]
    },
    info: {
      queueId: 1100,
      dateTime: 1796600000000,
      duration: 2150,
      patch: 16240,
      participants: Array.from({ length: 8 }, (_, idx) => ({
        name: idx === 0 ? 'SSC Inusaki' : (idx === 1 ? 'Opponent B' : `Nhà Số ${idx + 1}`),
        tag: idx === 0 ? 'giang' : 'VN2',
        placement: idx + 1,
        level: 9 - (idx > 4 ? 1 : 0),
        lastRound: 34 - idx,
        totalDamageToPlayers: 140 - idx * 10,
        units: [
          {
            id: idx <= 1 ? 'DA_Jhin19' : 'DA_Rell19',
            tier: 2,
            items2: idx === 0 ? ['DA_InfinityEdge', 'DA_LastWhisper'] : []
          }
        ]
      }))
    }
  };

  const mockLeaderboardNextData = {
    props: {
      pageProps: {
        data: {
          date: '2026-12-07T10:00:00Z',
          thresholds: [500, 200],
          entries: [
            { num: 0, region: 'vn2', playerName: 'SSC Inusaki', tag: 'giang', rank: ['GRANDMASTER I', 520], games: 99, top4: 71, won: 32, patchGames: 25, patchTop4: 20, patchWon: 9, mostPlayedUnits: ['DA_Jhin19'] },
            { num: 1, region: 'vn2', playerName: 'Opponent B', tag: 'VN2', rank: ['CHALLENGER I', 740], games: 120, top4: 84, won: 30, patchGames: 40, patchTop4: 28, patchWon: 10, mostPlayedUnits: ['DA_Jhin19'] }
          ]
        }
      }
    }
  };

  const mockFetch = async (url) => {
    const u = String(url);
    if (u.includes('ap.tft.tools/player/stats2/vn2/SSC%20Inusaki/giang/190/1000')) {
      return new Response(JSON.stringify(mockStats2), { status: 200 });
    }
    if (u.includes('ap.tft.tools/player/stats2/vn2/Opponent%20B/VN2/190/1000')) {
      return new Response(JSON.stringify({
        ...mockStats2,
        playerInfo: { ...mockStats2.playerInfo, name: 'Opponent B', tag: 'VN2', puuid: 'puuid-opp-b', rankedLeague: ['CHALLENGER I', 740] }
      }), { status: 200 });
    }
    if (u.includes('api.tft.tools/match/VN2_SET19_1')) {
      matchDetailFetches += 1;
      return new Response(JSON.stringify(mockMatch8P), { status: 200 });
    }
    if (u.includes('tactics.tools/leaderboards/vn')) {
      return new Response(`<html><script id="__NEXT_DATA__" type="application/json">${JSON.stringify(mockLeaderboardNextData)}</script></html>`, { status: 200 });
    }
    return new Response('Not found', { status: 404 });
  };

  const server = createAppServer({ dbPath, fetchImpl: mockFetch });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const baseUrl = `http://127.0.0.1:${server.address().port}`;
  t.after(async () => {
    await new Promise((resolve) => server.close(resolve));
    fs.rmSync(dir, { recursive: true, force: true });
  });

  // 1. Set 19 Pure Player Engine strips Set 18 & resolves component names + stageLabel + lpDiff + tiny topPct
  const pRes = await fetch(`${baseUrl}/api/players/lookup?region=VN2&riotId=${encodeURIComponent('SSC Inusaki#giang')}`);
  assert.equal(pRes.status, 200);
  const prof = await pRes.json();
  assert.equal(prof.schemaVer, 4);
  assert.equal(prof.seasonStats.games, 99);
  assert.equal(prof.seasonStats.winRate, 32.3, 'seasonStats.winRate must preserve authoritative 32/99 full-season winRate');
  assert.equal(prof.recentStats.winRate, 100, 'recentStats.winRate reflects loaded recent matches separately');
  assert.equal(prof.analyticsWindows.season.games, 1);
  assert.ok(prof.pastSetRanks.length >= 2);
  assert.equal(prof.pastSetRanks[0].tier, 'GRANDMASTER');
  assert.equal(prof.pastSetRanks[0].shortBadge, 'ĐCT 520');
  assert.ok(prof.tierEmblemUrl && prof.tierEmblemUrl.includes('grandmaster.png'));
  assert.equal(prof.localRank.topPct, 0.004);
  assert.equal(prof.archivedMatchCount, 1);
  assert.equal(prof.matches.length, 1);
  assert.ok(prof.matches[0].boardGold > 0);
  assert.equal(prof.matches[0].stageLabel, 'Stage 6-2');
  assert.equal(prof.matches[0].lpDiff, 42);
  assert.equal(prof.matches[0].rankAfterShort, 'ĐCT 520');
  assert.equal(prof.matches[0].canLoadParticipants, true);
  assert.ok(prof.matches[0].units[0].items.some((it) => it.nameVI === 'Cung Gỗ'));
  assert.ok(!prof.topUnits.some((u) => u.apiName.includes('18')));

  // 2. 8-Player Match Detail API + SQLite cache
  const mRes1 = await fetch(`${baseUrl}/api/players/match?region=VN2&matchId=VN2_SET19_1&self=${encodeURIComponent('SSC Inusaki#giang')}`);
  assert.equal(mRes1.status, 200);
  const det1 = await mRes1.json();
  assert.equal(det1.participants.length, 8);
  assert.equal(det1.participants[0].isMe, true);
  assert.equal(det1.participants[1].rankShortBadge, 'TĐ 740');
  assert.ok(det1.participants[1].contestedUnitsVI.includes('Jhin'));
  assert.equal(matchDetailFetches, 1);

  const mRes2 = await fetch(`${baseUrl}/api/players/match?region=VN2&matchId=VN2_SET19_1&self=${encodeURIComponent('Opponent B#VN2')}`);
  assert.equal(mRes2.status, 200);
  const det2 = await mRes2.json();
  assert.equal(det2.cached, true);
  assert.equal(det2.participants[1].isMe, true);
  assert.equal(matchDetailFetches, 1, 'Second match detail lookup must serve from SQLite cache');

  // 3. BXH tierCounts & Featured Candidates + Dirty Chat Lobby Scout + Conflict Detection
  const lbRes = await fetch(`${baseUrl}/api/players/leaderboard?region=VN2&limit=150`);
  assert.equal(lbRes.status, 200);
  const lb = await lbRes.json();
  assert.equal(lb.tierCounts.challenger, 1);
  assert.equal(lb.tierCounts.grandmaster, 1);
  assert.equal(lb.entries[0].rankShortBadge, 'ĐCT 520');
  assert.ok(lb.entries[0].rankEmblemUrl && lb.entries[0].rankEmblemUrl.includes('grandmaster.png'));
  assert.equal(lb.entries[0].patchGames, 25);
  assert.equal(lb.entries[0].patchWinRate, 36);
  assert.ok(lb.entries[0].heroSplashUrl.includes('da_jhin19'));

  const recRes = await fetch(`${baseUrl}/api/players/recent?region=VN2`);
  const rec = await recRes.json();
  assert.equal(rec.featured[0].riotId, 'SSC Inusaki#giang');

  const scoutRes = await fetch(`${baseUrl}/api/players/lobby-scout`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      region: 'VN2',
      players: ['[12:04] SSC Inusaki#giang đã tham gia phòng', '• Opponent B#VN2']
    })
  });
  assert.equal(scoutRes.status, 200);
  const scout = await scoutRes.json();
  assert.equal(scout.players.length, 2);
  assert.ok(scout.players.every((p) => p.found));
  assert.ok(scout.lobbyConflicts.some((c) => c.label === 'Jhin' && c.players.length === 2));
});

test('v5.6 Multi-OS Releases, Windows Device Activation, Order Polling & Direct Server Entry', async (t) => {
  const { dir, dbPath } = makeTempDB();
  process.env.PAYMENT_WEBHOOK_SECRET = 'test_secret_123';
  const server = createAppServer({ dbPath });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const baseUrl = `http://127.0.0.1:${server.address().port}`;

  t.after(async () => {
    await new Promise((resolve) => server.close(resolve));
    fs.rmSync(dir, { recursive: true, force: true });
  });

  // 1. Multi-OS release metadata & Windows redirect + download event logging
  const winRelRes = await fetch(`${baseUrl}/api/releases/latest?platform=windows`);
  assert.equal(winRelRes.status, 200);
  const winRel = await winRelRes.json();
  assert.equal(winRel.selectedPlatform, 'windows');
  assert.equal(winRel.platformId, 'windows-x64');
  assert.ok(winRel.platforms?.macos && winRel.platforms?.windows);

  const winDlRes = await fetch(`${baseUrl}/api/releases/download?platform=windows`, { redirect: 'manual' });
  assert.equal(winDlRes.status, 302);
  assert.equal(winDlRes.headers.get('location'), FALLBACK_WIN_RELEASE_URL);
  const dlRow = server.db.prepare("SELECT platform FROM download_events WHERE platform = 'windows-x64'").get();
  assert.equal(dlRow?.platform, 'windows-x64');

  // 2. Order status polling endpoint & IDOR check
  const reg1 = await fetch(`${baseUrl}/api/auth/register`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'win1@test.local', displayName: 'WinUser1', password: 'password123' })
  });
  const u1 = await reg1.json();

  const reg2 = await fetch(`${baseUrl}/api/auth/register`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'win2@test.local', displayName: 'WinUser2', password: 'password123' })
  });
  const u2 = await reg2.json();

  const ckRes = await fetch(`${baseUrl}/api/billing/checkout`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${u1.token}` },
    body: JSON.stringify({ planId: 'pro_monthly', paymentMethod: 'vietqr' })
  });
  assert.equal(ckRes.status, 201);
  const ck = await ckRes.json();
  const orderCode = ck.order.orderCode;

  const pollPending = await fetch(`${baseUrl}/api/billing/orders/${orderCode}`, {
    headers: { Authorization: `Bearer ${u1.token}` }
  });
  assert.equal(pollPending.status, 200);
  assert.equal((await pollPending.json()).status, 'pending');

  const pollOtherUser = await fetch(`${baseUrl}/api/billing/orders/${orderCode}`, {
    headers: { Authorization: `Bearer ${u2.token}` }
  });
  assert.equal(pollOtherUser.status, 404, 'Must block reading another user order status');

  const hookPayload = JSON.stringify({ orderCode, status: 'paid' });
  const sig = crypto.createHmac('sha256', 'test_secret_123').update(hookPayload).digest('hex');
  const hookRes = await fetch(`${baseUrl}/api/webhooks/payment`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-webhook-signature': sig },
    body: hookPayload
  });
  assert.equal(hookRes.status, 200);
  const hookData = await hookRes.json();

  const pollPaid = await fetch(`${baseUrl}/api/billing/orders/${orderCode}`, {
    headers: { Authorization: `Bearer ${u1.token}` }
  });
  assert.equal(pollPaid.status, 200);
  const paidOrder = await pollPaid.json();
  assert.equal(paidOrder.status, 'paid');
  assert.equal(paidOrder.licenseKey, hookData.licenseKey);

  // 3. Windows device activation & dashboard visibility
  const actRes = await fetch(`${baseUrl}/api/v1/client/activate`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      licenseKey: paidOrder.licenseKey,
      hardwareId: 'win-hw-guid-sha256-001',
      deviceName: 'DESKTOP-GAMING',
      osPlatform: 'windows',
      osVersion: 'Windows 11 24H2',
      appVersion: '5.5.0'
    })
  });
  assert.equal(actRes.status, 200);
  const actData = await actRes.json();
  assert.equal(actData.osPlatform, 'windows');

  const dashRes = await fetch(`${baseUrl}/api/dashboard`, {
    headers: { Authorization: `Bearer ${u1.token}` }
  });
  const dash = await dashRes.json();
  assert.equal(dash.devices[0].osPlatform, 'windows');
  assert.equal(dash.devices[0].osVersion, 'Windows 11 24H2');

  // 4. Direct entry execution (`isDirectRun`) on Windows path
  const directDir = fs.mkdtempSync(path.join(os.tmpdir(), 'tft-direct-run-'));
  const serverEntry = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', 'server', 'index.mjs');
  const directPort = 4399 + crypto.randomInt(1, 500);
  const child = spawn(process.execPath, ['--no-warnings', serverEntry], {
    env: {
      ...process.env,
      VERIFY_PORT: String(directPort),
      HOST: '127.0.0.1',
      VERIFY_DATABASE_URL: path.join(directDir, 'direct.sqlite')
    },
    stdio: ['ignore', 'pipe', 'pipe']
  });

  try {
    let ready = false;
    for (let i = 0; i < 40; i++) {
      try {
        const h = await fetch(`http://127.0.0.1:${directPort}/api/health`);
        if (h.ok) {
          ready = true;
          break;
        }
      } catch { /* wait */ }
      await new Promise((r) => setTimeout(r, 100));
    }
    assert.equal(ready, true, 'Direct node web/server/index.mjs invocation should listen on Windows');
  } finally {
    child.kill('SIGTERM');
    await new Promise((resolve) => child.once('exit', resolve));
    fs.rmSync(directDir, { recursive: true, force: true });
  }
});
