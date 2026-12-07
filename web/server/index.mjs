import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { openDatabase, WEB_ROOT, REPO_ROOT } from './db.mjs';
import {
  hashPassword,
  verifyPassword,
  createSession,
  getAuthenticatedUser,
  extractSessionToken,
  hashToken,
  buildSessionCookie,
  buildClearSessionCookie
} from './auth.mjs';
import {
  PLANS,
  PLANS_BY_ID,
  generateOrderCode,
  issueLicenseForOrder,
  grantLicenseDirect,
  activateClientDevice,
  verifyClientDevice,
  verifyWebhookSignature
} from './licensing.mjs';
import { getMetaSummary, getFullMetaDatabase, getCuratedPlaybooks } from './metaService.mjs';
import {
  getLatestReleaseMetadata,
  detectRequestedPlatform,
  resolveReleaseArtifact,
  RELEASE_VERSION
} from './releaseService.mjs';
import { syncLiveMetaToDisk, startBackgroundMetaSync } from './liveMetaWorker.mjs';
import {
  REGION_CONFIGS,
  getRiotApiStatus,
  saveAndTestRiotApiKey,
  getRiotTxtToken,
  saveRiotTxtToken,
  lookupPlayerProfile,
  getRegionalLeaderboard,
  getMatchDetail,
  getFeaturedRegionalPlayers,
  scoutLiveLobby,
  getRecentLookups
} from './playerService.mjs';

const PUBLIC_DIR = path.join(WEB_ROOT, 'public');
const SCREENSHOTS_DIR = path.join(REPO_ROOT, 'docs', 'screenshots');

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon'
};

function sendJSON(res, statusCode, payload, extraHeaders = {}) {
  const body = JSON.stringify(payload);
  res.writeHead(statusCode, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    ...extraHeaders
  });
  res.end(body);
}

async function readBody(req, maxBytes = 1_048_576) {
  const chunks = [];
  let total = 0;
  for await (const chunk of req) {
    total += chunk.length;
    if (total > maxBytes) {
      throw new Error('PAYLOAD_TOO_LARGE');
    }
    chunks.push(chunk);
  }
  return Buffer.concat(chunks).toString('utf8');
}

function safeParseJSON(raw) {
  try {
    return raw ? JSON.parse(raw) : {};
  } catch {
    return null;
  }
}

function buildVietQRInfo(order) {
  const bankId = process.env.VIETQR_BANK_ID || 'MB';
  const accountNo = process.env.VIETQR_ACCOUNT_NO || '0987654321';
  const accountName = process.env.VIETQR_ACCOUNT_NAME || 'TFT OVERLAY PRO';
  const memo = `TFT ${order.order_code}`;
  const qrUrl = `https://img.vietqr.io/image/${encodeURIComponent(bankId)}-${encodeURIComponent(accountNo)}-compact2.png?amount=${order.amount_vnd}&addInfo=${encodeURIComponent(memo)}&accountName=${encodeURIComponent(accountName)}`;
  return { bankId, accountNo, accountName, memo, amountVND: order.amount_vnd, qrUrl };
}

function getUserDashboardData(db, userId) {
  const licenses = db.prepare(`
    SELECT id, license_key, plan_id, status, max_devices, expires_at, created_at
    FROM licenses WHERE user_id = ? ORDER BY id DESC
  `).all(userId);

  const devices = db.prepare(`
    SELECT d.id, d.license_id, d.hardware_id, d.device_name, d.os_platform, d.os_version, d.macos_version, d.app_version, d.last_seen_at, d.created_at,
           l.license_key
    FROM device_activations d
    JOIN licenses l ON l.id = d.license_id
    WHERE l.user_id = ?
    ORDER BY d.last_seen_at DESC
  `).all(userId);

  const orders = db.prepare(`
    SELECT id, order_code, plan_id, amount_vnd, amount_usd, payment_method, status, paid_at, created_at
    FROM orders WHERE user_id = ? ORDER BY id DESC LIMIT 20
  `).all(userId);

  return {
    licenses: licenses.map((l) => ({
      id: l.id,
      licenseKey: l.license_key,
      planId: l.plan_id,
      planName: PLANS_BY_ID[l.plan_id]?.name || l.plan_id,
      status: l.status,
      maxDevices: l.max_devices,
      expiresAt: l.expires_at,
      createdAt: l.created_at
    })),
    devices: devices.map((d) => ({
      id: d.id,
      licenseId: d.license_id,
      licenseKey: d.license_key,
      hardwareId: d.hardware_id,
      deviceName: d.device_name,
      osPlatform: d.os_platform || 'macos',
      osVersion: d.os_version || d.macos_version || '',
      macosVersion: d.macos_version,
      appVersion: d.app_version,
      lastSeenAt: d.last_seen_at,
      createdAt: d.created_at
    })),
    orders: orders.map((o) => ({
      id: o.id,
      orderCode: o.order_code,
      planId: o.plan_id,
      planName: PLANS_BY_ID[o.plan_id]?.name || o.plan_id,
      amountVND: o.amount_vnd,
      amountUSD: o.amount_usd,
      paymentMethod: o.payment_method,
      status: o.status,
      paidAt: o.paid_at,
      createdAt: o.created_at
    }))
  };
}

export function createAppServer({ dbPath, fetchImpl = globalThis.fetch } = {}) {
  const db = openDatabase(dbPath);
  const sandboxAllowed = process.env.NODE_ENV !== 'production' || process.env.ALLOW_SANDBOX_CONFIRM === '1';
  const adminEmail = (process.env.ADMIN_EMAIL || 'admin@tftoverlay.vn').toLowerCase();

  const server = http.createServer(async (req, res) => {
    try {
      const url = new URL(req.url || '/', `http://${req.headers.host || '127.0.0.1'}`);
      const pathname = url.pathname;
      const method = (req.method || 'GET').toUpperCase();

      // 1. Public Info & Meta Endpoints
      if (method === 'GET' && pathname === '/api/health') {
        return sendJSON(res, 200, { ok: true, service: 'tft-overlay-web', version: RELEASE_VERSION });
      }

      if (method === 'GET' && pathname === '/api/plans') {
        return sendJSON(res, 200, { plans: PLANS, sandboxAllowed });
      }

      if (method === 'GET' && pathname === '/api/meta/summary') {
        return sendJSON(res, 200, getMetaSummary(db));
      }

      if (method === 'GET' && pathname === '/api/meta/database') {
        return sendJSON(res, 200, getFullMetaDatabase(db));
      }

      if (method === 'GET' && pathname === '/api/meta/playbooks') {
        const playbooks = getCuratedPlaybooks(db);
        return sendJSON(res, 200, { ok: true, count: playbooks.length, playbooks });
      }

      // 1b. Player Lookup, Regional Leaderboards & Live Lobby Scouting
      if (method === 'GET' && pathname === '/api/players/recent') {
        const limit = Number(url.searchParams.get('limit') || 8);
        const region = url.searchParams.get('region') || 'VN2';
        return sendJSON(res, 200, {
          regions: Object.values(REGION_CONFIGS).map((r) => ({ region: r.region, defaultTag: r.defaultTag, labelVI: r.labelVI })),
          recent: getRecentLookups(db, limit),
          featured: getFeaturedRegionalPlayers(db, region, 6),
          riotStatus: {
            configured: getRiotApiStatus(db).configured,
            activeEngine: getRiotApiStatus(db).activeEngine
          }
        });
      }

      if (method === 'GET' && pathname === '/api/players/leaderboard') {
        const region = url.searchParams.get('region') || 'VN2';
        const limit = Number(url.searchParams.get('limit') || 150);
        const forceRefresh = url.searchParams.get('refresh') === '1';
        try {
          const lb = await getRegionalLeaderboard(db, { region, limit, forceRefresh, fetchImpl });
          return sendJSON(res, 200, lb);
        } catch (err) {
          return sendJSON(res, err?.status || 502, { error: err?.message || 'Không tải được bảng xếp hạng khu vực.' });
        }
      }

      if (method === 'GET' && pathname === '/api/players/lookup') {
        const region = url.searchParams.get('region') || 'VN2';
        const riotId = url.searchParams.get('riotId') || '';
        const gameName = url.searchParams.get('gameName') || '';
        const tagLine = url.searchParams.get('tagLine') || '';
        const forceRefresh = url.searchParams.get('refresh') === '1';
        try {
          const prof = await lookupPlayerProfile(db, { region, riotId, gameName, tagLine, forceRefresh, fetchImpl });
          return sendJSON(res, 200, prof);
        } catch (err) {
          return sendJSON(res, err?.status || 502, { error: err?.message || 'Không tra cứu được hồ sơ người chơi.' });
        }
      }

      if (method === 'GET' && pathname === '/api/players/match') {
        const region = url.searchParams.get('region') || 'VN2';
        const matchId = url.searchParams.get('matchId') || '';
        const selfRiotId = url.searchParams.get('self') || '';
        try {
          const detail = await getMatchDetail(db, { region, matchId, selfRiotId, fetchImpl });
          return sendJSON(res, 200, detail);
        } catch (err) {
          return sendJSON(res, err?.status || 502, { error: err?.message || 'Không tải được chi tiết 8 nhà trong ván.' });
        }
      }

      if (method === 'POST' && pathname === '/api/players/lobby-scout') {
        const body = safeParseJSON(await readBody(req, 131_072));
        if (!body || !Array.isArray(body.players)) {
          return sendJSON(res, 400, { error: 'Thiếu danh sách người chơi (players).' });
        }
        try {
          const scouted = await scoutLiveLobby(db, {
            region: body.region || 'VN2',
            players: body.players,
            fetchImpl
          });
          return sendJSON(res, 200, scouted);
        } catch (err) {
          return sendJSON(res, err?.status || 502, { error: err?.message || 'Không quét được sảnh đấu.' });
        }
      }

      // Saved Custom User Comps (Team Builder <-> My Comps)
      if (method === 'GET' && pathname === '/api/user-comps') {
        const user = getAuthenticatedUser(db, req);
        if (!user) {
          return sendJSON(res, 200, { authenticated: false, comps: [] });
        }
        const rows = db.prepare(`
          SELECT id, title, playstyle, team_code, payload_json, updated_at
          FROM user_saved_comps
          WHERE user_id = ?
          ORDER BY updated_at DESC
          LIMIT 50
        `).all(user.id);
        const comps = rows.map((r) => {
          let payload = {};
          try { payload = JSON.parse(r.payload_json || '{}'); } catch { payload = {}; }
          return {
            ...payload,
            id: r.id,
            title: r.title,
            playstyle: r.playstyle,
            teamCode: r.team_code,
            updatedAt: r.updated_at
          };
        });
        return sendJSON(res, 200, { authenticated: true, comps });
      }

      if (method === 'POST' && pathname === '/api/user-comps') {
        const user = getAuthenticatedUser(db, req);
        if (!user) return sendJSON(res, 401, { error: 'Vui lòng đăng nhập để lưu đội hình lên tài khoản.' });
        const body = safeParseJSON(await readBody(req));
        if (!body) return sendJSON(res, 400, { error: 'JSON không hợp lệ' });

        const title = String(body.title || '').trim();
        if (title.length < 1 || title.length > 80) {
          return sendJSON(res, 400, { error: 'Tên đội hình cần từ 1 đến 80 ký tự.' });
        }
        const playstyle = String(body.playstyle || 'Fast 8').trim().slice(0, 40) || 'Fast 8';
        const teamCode = String(body.teamCode || '').trim().slice(0, 80);
        const rawSlots = Array.isArray(body.slots) ? body.slots.slice(0, 28) : [];
        const slots = rawSlots
          .filter((s) => s && typeof s.apiName === 'string' && Number.isInteger(s.row) && Number.isInteger(s.col) && s.row >= 0 && s.row < 4 && s.col >= 0 && s.col < 7)
          .map((s) => ({
            row: s.row,
            col: s.col,
            apiName: String(s.apiName).slice(0, 80),
            star: Math.max(1, Math.min(3, Number(s.star || (s.star3 ? 3 : 1)))),
            isCore: Boolean(s.isCore),
            items: Array.isArray(s.items) ? s.items.slice(0, 3).map((x) => String(x)).filter(Boolean) : []
          }));

        let compId = String(body.id || '').trim().replace(/[^A-Za-z0-9_-]/g, '').slice(0, 64);
        if (!compId) compId = `ucomp_${crypto.randomBytes(6).toString('hex')}`;

        const existingOwner = db.prepare('SELECT user_id FROM user_saved_comps WHERE id = ?').get(compId);
        if (existingOwner && existingOwner.user_id !== user.id) {
          compId = `ucomp_${crypto.randomBytes(6).toString('hex')}`;
        } else if (!existingOwner) {
          const countRow = db.prepare('SELECT COUNT(*) AS cnt FROM user_saved_comps WHERE user_id = ?').get(user.id);
          if ((countRow?.cnt || 0) >= 50) {
            return sendJSON(res, 400, { error: 'Mỗi tài khoản tối đa lưu 50 đội hình.' });
          }
        }

        const nowIso = new Date().toISOString();
        const savedPayload = {
          id: compId,
          title,
          playstyle,
          teamCode,
          slots,
          stages: body.stages && typeof body.stages === 'object' ? body.stages : undefined,
          emblems: Number.isInteger(body.emblems) ? Math.max(0, Math.min(5, body.emblems)) : 0,
          notes: String(body.notes || '').slice(0, 500),
          updatedAt: nowIso
        };

        db.prepare(`
          INSERT OR REPLACE INTO user_saved_comps (id, user_id, title, playstyle, team_code, payload_json, updated_at)
          VALUES (?, ?, ?, ?, ?, ?, ?)
        `).run(compId, user.id, title, playstyle, teamCode, JSON.stringify(savedPayload), nowIso);

        return sendJSON(res, 200, { ok: true, comp: savedPayload });
      }

      const deleteSavedCompMatch = method === 'DELETE' ? pathname.match(/^\/api\/user-comps\/([A-Za-z0-9_-]{1,80})$/) : null;
      if (deleteSavedCompMatch) {
        const user = getAuthenticatedUser(db, req);
        if (!user) return sendJSON(res, 401, { error: 'Vui lòng đăng nhập.' });
        const compId = deleteSavedCompMatch[1];
        db.prepare('DELETE FROM user_saved_comps WHERE id = ? AND user_id = ?').run(compId, user.id);
        return sendJSON(res, 200, { ok: true });
      }

      if (method === 'GET' && pathname === '/api/releases/latest') {
        const platform = detectRequestedPlatform(url.searchParams.get('platform'), req.headers['user-agent']);
        return sendJSON(res, 200, getLatestReleaseMetadata(db, { platform }));
      }

      if ((method === 'GET' || method === 'HEAD') && pathname === '/api/releases/download') {
        const platform = detectRequestedPlatform(url.searchParams.get('platform'), req.headers['user-agent']);
        const artifact = resolveReleaseArtifact(platform);
        if (method === 'GET') {
          const rawIp = req.socket.remoteAddress || 'unknown';
          const ipHash = crypto.createHash('sha256').update(rawIp).digest('hex').slice(0, 16);
          db.prepare('INSERT INTO download_events (version, platform, ip_hash, created_at) VALUES (?, ?, ?, ?)').run(
            RELEASE_VERSION,
            artifact.platformId,
            ipHash,
            new Date().toISOString()
          );
        }
        if (!artifact.localPath || !fs.existsSync(artifact.localPath)) {
          res.writeHead(302, {
            Location: artifact.fallbackUrl,
            'Cache-Control': 'no-store'
          });
          res.end();
          return;
        }
        const stat = fs.statSync(artifact.localPath);
        res.writeHead(200, {
          'Content-Type': artifact.contentType,
          'Content-Length': stat.size,
          'Content-Disposition': `attachment; filename="${artifact.fileName}"`,
          'Cache-Control': 'no-store'
        });
        if (method === 'HEAD') {
          res.end();
          return;
        }
        fs.createReadStream(artifact.localPath).pipe(res);
        return;
      }

      // 2. Authentication Endpoints
      if (method === 'POST' && pathname === '/api/auth/register') {
        const body = safeParseJSON(await readBody(req));
        if (!body) return sendJSON(res, 400, { error: 'JSON không hợp lệ' });

        const email = String(body.email || '').trim().toLowerCase();
        const displayName = String(body.displayName || '').trim();
        const password = String(body.password || '');

        if (!email.includes('@') || email.length < 5) {
          return sendJSON(res, 400, { error: 'Email không hợp lệ.' });
        }
        if (displayName.length < 2 || displayName.length > 50) {
          return sendJSON(res, 400, { error: 'Tên hiển thị cần từ 2 đến 50 ký tự.' });
        }
        if (password.length < 6) {
          return sendJSON(res, 400, { error: 'Mật khẩu cần tối thiểu 6 ký tự.' });
        }

        const existing = db.prepare('SELECT id FROM users WHERE email = ?').get(email);
        if (existing) {
          return sendJSON(res, 409, { error: 'Email này đã được đăng ký.' });
        }

        const role = email === adminEmail ? 'admin' : 'user';
        const nowIso = new Date().toISOString();
        const passHash = hashPassword(password);
        const info = db.prepare(`
          INSERT INTO users (email, display_name, password_hash, role, created_at)
          VALUES (?, ?, ?, ?, ?)
        `).run(email, displayName, passHash, role, nowIso);

        const userId = Number(info.lastInsertRowid);
        const { rawToken } = createSession(db, userId);

        return sendJSON(
          res,
          201,
          {
            user: { id: userId, email, displayName, role, createdAt: nowIso },
            token: rawToken
          },
          { 'Set-Cookie': buildSessionCookie(rawToken) }
        );
      }

      if (method === 'POST' && pathname === '/api/auth/login') {
        const body = safeParseJSON(await readBody(req));
        if (!body) return sendJSON(res, 400, { error: 'JSON không hợp lệ' });

        const email = String(body.email || '').trim().toLowerCase();
        const password = String(body.password || '');
        const user = db.prepare('SELECT * FROM users WHERE email = ?').get(email);
        if (!user || !verifyPassword(password, user.password_hash)) {
          return sendJSON(res, 401, { error: 'Email hoặc mật khẩu không chính xác.' });
        }

        const { rawToken } = createSession(db, user.id);
        return sendJSON(
          res,
          200,
          {
            user: {
              id: user.id,
              email: user.email,
              displayName: user.display_name,
              role: user.role,
              createdAt: user.created_at
            },
            token: rawToken
          },
          { 'Set-Cookie': buildSessionCookie(rawToken) }
        );
      }

      if (method === 'POST' && pathname === '/api/auth/logout') {
        const token = extractSessionToken(req);
        if (token) {
          db.prepare('DELETE FROM sessions WHERE token_hash = ?').run(hashToken(token));
        }
        return sendJSON(res, 200, { ok: true }, { 'Set-Cookie': buildClearSessionCookie() });
      }

      if (method === 'GET' && pathname === '/api/auth/me') {
        const user = getAuthenticatedUser(db, req);
        return sendJSON(res, 200, { user });
      }

      // 3. Billing & Webhook Endpoints
      if (method === 'POST' && pathname === '/api/billing/checkout') {
        const user = getAuthenticatedUser(db, req);
        if (!user) return sendJSON(res, 401, { error: 'Vui lòng đăng nhập để thanh toán.' });

        const body = safeParseJSON(await readBody(req));
        if (!body) return sendJSON(res, 400, { error: 'JSON không hợp lệ' });

        const plan = PLANS_BY_ID[String(body.planId || '')];
        if (!plan || plan.priceVND <= 0) {
          return sendJSON(res, 400, { error: 'Vui lòng chọn gói Pro trả phí hợp lệ.' });
        }
        const paymentMethod = body.paymentMethod === 'card' ? 'card' : 'vietqr';
        const orderCode = generateOrderCode();
        const nowIso = new Date().toISOString();

        const info = db.prepare(`
          INSERT INTO orders (order_code, user_id, plan_id, amount_vnd, amount_usd, payment_method, status, created_at)
          VALUES (?, ?, ?, ?, ?, ?, 'pending', ?)
        `).run(orderCode, user.id, plan.id, plan.priceVND, plan.priceUSD, paymentMethod, nowIso);

        const order = db.prepare('SELECT * FROM orders WHERE id = ?').get(info.lastInsertRowid);
        return sendJSON(res, 201, {
          order: {
            id: order.id,
            orderCode: order.order_code,
            planId: order.plan_id,
            planName: plan.name,
            amountVND: order.amount_vnd,
            amountUSD: order.amount_usd,
            paymentMethod: order.payment_method,
            status: order.status
          },
          vietqr: buildVietQRInfo(order),
          sandboxAllowed
        });
      }

      if (method === 'POST' && pathname === '/api/billing/sandbox-confirm') {
        if (!sandboxAllowed) {
          return sendJSON(res, 403, { error: 'Sandbox disabled in production.' });
        }
        const user = getAuthenticatedUser(db, req);
        if (!user) return sendJSON(res, 401, { error: 'Chưa đăng nhập.' });

        const body = safeParseJSON(await readBody(req));
        if (!body) return sendJSON(res, 400, { error: 'JSON không hợp lệ' });

        const orderCode = String(body.orderCode || '').trim();
        const order = db.prepare('SELECT * FROM orders WHERE order_code = ? AND user_id = ?').get(orderCode, user.id);
        if (!order) return sendJSON(res, 404, { error: 'Không tìm thấy đơn hàng.' });

        const license = issueLicenseForOrder(db, order);
        return sendJSON(res, 200, {
          ok: true,
          orderCode: order.order_code,
          licenseKey: license.license_key,
          planId: license.plan_id,
          planName: PLANS_BY_ID[license.plan_id]?.name || license.plan_id,
          expiresAt: license.expires_at,
          maxDevices: license.max_devices
        });
      }

      const orderStatusMatch = method === 'GET' ? pathname.match(/^\/api\/billing\/orders\/(TFT[A-Za-z0-9_-]{4,20})$/) : null;
      if (orderStatusMatch) {
        const user = getAuthenticatedUser(db, req);
        if (!user) return sendJSON(res, 401, { error: 'Vui lòng đăng nhập.' });
        const order = db.prepare(`
          SELECT id, order_code, plan_id, amount_vnd, amount_usd, payment_method, status, paid_at, created_at
          FROM orders WHERE order_code = ? AND user_id = ?
        `).get(orderStatusMatch[1], user.id);
        if (!order) return sendJSON(res, 404, { error: 'Không tìm thấy đơn hàng.' });

        const lic = order.status === 'paid'
          ? db.prepare('SELECT license_key, expires_at, max_devices FROM licenses WHERE order_id = ?').get(order.id)
          : null;
        return sendJSON(res, 200, {
          orderCode: order.order_code,
          status: order.status,
          paidAt: order.paid_at,
          planId: order.plan_id,
          planName: PLANS_BY_ID[order.plan_id]?.name || order.plan_id,
          licenseKey: lic?.license_key || null,
          expiresAt: lic?.expires_at || null,
          maxDevices: lic?.max_devices || null
        });
      }

      if (method === 'POST' && pathname === '/api/webhooks/payment') {
        const rawBody = await readBody(req);
        const sig = req.headers['x-webhook-signature'];
        if (!verifyWebhookSignature(rawBody, sig)) {
          return sendJSON(res, 401, { error: 'Invalid webhook signature' });
        }
        const body = safeParseJSON(rawBody);
        if (!body) return sendJSON(res, 400, { error: 'Invalid JSON' });

        const orderCode = String(body.orderCode || '').trim();
        const order = db.prepare('SELECT * FROM orders WHERE order_code = ?').get(orderCode);
        if (!order) return sendJSON(res, 404, { error: 'Order not found' });

        const license = issueLicenseForOrder(db, order);
        return sendJSON(res, 200, { ok: true, licenseKey: license.license_key });
      }

      // 4. Customer Dashboard & Device Unbind
      if (method === 'GET' && pathname === '/api/dashboard') {
        const user = getAuthenticatedUser(db, req);
        if (!user) return sendJSON(res, 401, { error: 'Vui lòng đăng nhập.' });
        return sendJSON(res, 200, {
          user,
          ...getUserDashboardData(db, user.id)
        });
      }

      const deviceDeleteMatch = method === 'DELETE' ? pathname.match(/^\/api\/licenses\/devices\/(\d+)$/) : null;
      if (deviceDeleteMatch) {
        const user = getAuthenticatedUser(db, req);
        if (!user) return sendJSON(res, 401, { error: 'Vui lòng đăng nhập.' });
        const devId = Number(deviceDeleteMatch[1]);
        const owned = db.prepare(`
          SELECT d.id FROM device_activations d
          JOIN licenses l ON l.id = d.license_id
          WHERE d.id = ? AND l.user_id = ?
        `).get(devId, user.id);
        if (!owned) return sendJSON(res, 404, { error: 'Không tìm thấy thiết bị.' });
        db.prepare('DELETE FROM device_activations WHERE id = ?').run(devId);
        return sendJSON(res, 200, { ok: true });
      }

      // 5. macOS Client Activation, Verification & OTA HUD Endpoints
      if (method === 'POST' && pathname === '/api/v1/client/activate') {
        const body = safeParseJSON(await readBody(req));
        if (!body) return sendJSON(res, 400, { error: 'JSON không hợp lệ' });
        const result = activateClientDevice(db, body);
        if (!result.ok) {
          return sendJSON(res, result.statusCode, { valid: false, error: result.error });
        }
        return sendJSON(res, 200, result.data);
      }

      if (method === 'POST' && pathname === '/api/v1/client/verify') {
        const body = safeParseJSON(await readBody(req));
        if (!body) return sendJSON(res, 400, { error: 'JSON không hợp lệ' });
        const result = verifyClientDevice(db, body);
        if (!result.ok) {
          return sendJSON(res, result.statusCode, { valid: false, error: result.error });
        }
        return sendJSON(res, 200, result.data);
      }

      if (method === 'GET' && pathname === '/api/v1/client/hud-layouts') {
        const row = db.prepare('SELECT payload_json, updated_at FROM ota_configs WHERE key = ?').get('hud_layouts_v2');
        return sendJSON(res, 200, {
          updatedAt: row?.updated_at || new Date().toISOString(),
          layouts: row ? JSON.parse(row.payload_json) : {}
        });
      }

      // Synced 5-Axis GPI + 8-Player EoG Forensics Reports
      if (method === 'POST' && pathname === '/api/v1/client/gpi-reports') {
        const body = safeParseJSON(await readBody(req, 524_288));
        if (!body || typeof body !== 'object') {
          return sendJSON(res, 400, { error: 'Payload GPI không hợp lệ.' });
        }
        const playerName = String(body.playerName || body.report?.playerName || 'Tactician').trim().slice(0, 64) || 'Tactician';
        const gpiId = `gpi_${crypto.randomBytes(5).toString('hex')}`;
        const nowIso = new Date().toISOString();
        const storedPayload = {
          id: gpiId,
          playerName,
          profile: body.profile || null,
          report: body.report || null,
          createdAt: nowIso
        };
        db.prepare('INSERT INTO gpi_reports (id, player_name, payload_json, created_at) VALUES (?, ?, ?, ?)').run(
          gpiId,
          playerName,
          JSON.stringify(storedPayload),
          nowIso
        );
        db.prepare(`
          DELETE FROM gpi_reports WHERE id NOT IN (
            SELECT id FROM gpi_reports ORDER BY created_at DESC LIMIT 500
          )
        `).run();
        return sendJSON(res, 201, { ok: true, id: gpiId });
      }

      const gpiGetMatch = method === 'GET' ? pathname.match(/^\/api\/v1\/client\/gpi-reports\/([A-Za-z0-9_-]{4,64})$/) : null;
      if (gpiGetMatch) {
        const row = db.prepare('SELECT payload_json FROM gpi_reports WHERE id = ?').get(gpiGetMatch[1]);
        if (!row) return sendJSON(res, 404, { error: 'Không tìm thấy báo cáo GPI này.' });
        return sendJSON(res, 200, JSON.parse(row.payload_json));
      }

      // 6. Admin Console Endpoints
      if (method === 'GET' && pathname === '/api/admin/overview') {
        const user = getAuthenticatedUser(db, req);
        if (!user || user.role !== 'admin') return sendJSON(res, 403, { error: 'Yêu cầu quyền Quản trị viên.' });

        const usersCount = db.prepare('SELECT COUNT(*) AS cnt FROM users').get()?.cnt || 0;
        const activeLicenses = db.prepare("SELECT COUNT(*) AS cnt FROM licenses WHERE status = 'active'").get()?.cnt || 0;
        const revenueRow = db.prepare("SELECT COALESCE(SUM(amount_vnd), 0) AS total FROM orders WHERE status = 'paid'").get();
        const devicesCount = db.prepare('SELECT COUNT(*) AS cnt FROM device_activations').get()?.cnt || 0;
        const downloadsCount = db.prepare('SELECT COUNT(*) AS cnt FROM download_events').get()?.cnt || 0;
        const recentUsers = db.prepare('SELECT id, email, display_name, role, created_at FROM users ORDER BY id DESC LIMIT 12').all();
        const recentLicenses = db.prepare(`
          SELECT l.id, l.license_key, l.plan_id, l.status, l.max_devices, l.expires_at, l.created_at, u.email
          FROM licenses l JOIN users u ON u.id = l.user_id
          ORDER BY l.id DESC LIMIT 15
        `).all();
        const otaRow = db.prepare('SELECT payload_json, updated_at FROM ota_configs WHERE key = ?').get('hud_layouts_v2');

        return sendJSON(res, 200, {
          stats: {
            usersCount,
            activeLicenses,
            revenueVND: revenueRow?.total || 0,
            devicesCount,
            downloadsCount
          },
          recentUsers,
          recentLicenses,
          otaHudLayouts: otaRow ? JSON.parse(otaRow.payload_json) : {},
          riotApiStatus: getRiotApiStatus(db)
        });
      }

      if (method === 'GET' && pathname === '/api/admin/riot-key') {
        const user = getAuthenticatedUser(db, req);
        if (!user || user.role !== 'admin') return sendJSON(res, 403, { error: 'Yêu cầu quyền Quản trị viên.' });
        return sendJSON(res, 200, getRiotApiStatus(db));
      }

      if (method === 'PUT' && pathname === '/api/admin/riot-key') {
        const user = getAuthenticatedUser(db, req);
        if (!user || user.role !== 'admin') return sendJSON(res, 403, { error: 'Yêu cầu quyền Quản trị viên.' });
        const body = safeParseJSON(await readBody(req));
        if (!body || typeof body !== 'object') return sendJSON(res, 400, { error: 'JSON không hợp lệ' });
        const result = await saveAndTestRiotApiKey(db, body.apiKey || '', {
          testConnection: body.testConnection !== false,
          fetchImpl
        });
        return sendJSON(res, 200, result);
      }

      if (method === 'PUT' && pathname === '/api/admin/riot-txt') {
        const user = getAuthenticatedUser(db, req);
        if (!user || user.role !== 'admin') return sendJSON(res, 403, { error: 'Yêu cầu quyền Quản trị viên.' });
        const body = safeParseJSON(await readBody(req));
        if (!body || typeof body !== 'object') return sendJSON(res, 400, { error: 'JSON không hợp lệ' });
        return sendJSON(res, 200, saveRiotTxtToken(db, body.token || ''));
      }

      if (method === 'POST' && pathname === '/api/admin/licenses/grant') {
        const user = getAuthenticatedUser(db, req);
        if (!user || user.role !== 'admin') return sendJSON(res, 403, { error: 'Yêu cầu quyền Quản trị viên.' });
        const body = safeParseJSON(await readBody(req));
        if (!body) return sendJSON(res, 400, { error: 'JSON không hợp lệ' });

        const targetEmail = String(body.email || '').trim().toLowerCase();
        const targetUser = db.prepare('SELECT * FROM users WHERE email = ?').get(targetEmail);
        if (!targetUser) return sendJSON(res, 404, { error: 'Không tìm thấy tài khoản với email này.' });

        try {
          const lic = grantLicenseDirect(db, {
            userId: targetUser.id,
            planId: String(body.planId || 'pro_season'),
            maxDevicesOverride: body.maxDevices ? Number(body.maxDevices) : null
          });
          return sendJSON(res, 201, { ok: true, licenseKey: lic.license_key, planId: lic.plan_id });
        } catch (err) {
          return sendJSON(res, 400, { error: err.message });
        }
      }

      if (method === 'PUT' && pathname === '/api/admin/ota-hud') {
        const user = getAuthenticatedUser(db, req);
        if (!user || user.role !== 'admin') return sendJSON(res, 403, { error: 'Yêu cầu quyền Quản trị viên.' });
        const body = safeParseJSON(await readBody(req));
        if (!body || typeof body.layouts !== 'object' || body.layouts === null) {
          return sendJSON(res, 400, { error: 'Dữ liệu layouts JSON không hợp lệ.' });
        }
        const nowIso = new Date().toISOString();
        db.prepare('INSERT OR REPLACE INTO ota_configs (key, payload_json, updated_at) VALUES (?, ?, ?)').run(
          'hud_layouts_v2',
          JSON.stringify(body.layouts, null, 2),
          nowIso
        );
        return sendJSON(res, 200, { ok: true, updatedAt: nowIso });
      }

      if (method === 'POST' && pathname === '/api/admin/meta-sync') {
        const user = getAuthenticatedUser(db, req);
        if (!user || user.role !== 'admin') return sendJSON(res, 403, { error: 'Yêu cầu quyền Quản trị viên.' });
        try {
          const result = await syncLiveMetaToDisk(db);
          return sendJSON(res, 200, result);
        } catch (err) {
          return sendJSON(res, 502, { error: err?.message || 'Lỗi đồng bộ MetaTFT' });
        }
      }

      // 7. Static Assets & Screenshots
      if (method === 'GET' && pathname.startsWith('/media/screenshots/')) {
        const fileName = path.basename(pathname);
        const target = path.join(SCREENSHOTS_DIR, fileName);
        if (!target.startsWith(SCREENSHOTS_DIR) || !fs.existsSync(target)) {
          return sendJSON(res, 404, { error: 'Screenshot not found' });
        }
        const ext = path.extname(target).toLowerCase();
        res.writeHead(200, { 'Content-Type': MIME_TYPES[ext] || 'application/octet-stream' });
        fs.createReadStream(target).pipe(res);
        return;
      }

      if (method === 'GET' && pathname === '/riot.txt') {
        const token = getRiotTxtToken(db);
        if (!token) {
          res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' });
          res.end('riot.txt verification token is not configured yet.');
          return;
        }
        res.writeHead(200, { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(token);
        return;
      }

      if (method === 'GET' && !pathname.startsWith('/api/')) {
        const cleanPath = pathname === '/' ? '/index.html' : pathname;
        let filePath = path.resolve(PUBLIC_DIR, '.' + cleanPath);
        if (!filePath.startsWith(PUBLIC_DIR) || !fs.existsSync(filePath) || fs.statSync(filePath).isDirectory()) {
          filePath = path.join(PUBLIC_DIR, 'index.html');
        }
        const ext = path.extname(filePath).toLowerCase();
        res.writeHead(200, { 'Content-Type': MIME_TYPES[ext] || 'application/octet-stream' });
        fs.createReadStream(filePath).pipe(res);
        return;
      }

      return sendJSON(res, 404, { error: 'Endpoint not found' });
    } catch (err) {
      if (err && err.message === 'PAYLOAD_TOO_LARGE') {
        return sendJSON(res, 413, { error: 'Payload too large' });
      }
      console.error('[TFTOverlay Web] Unhandled error:', err);
      return sendJSON(res, 500, { error: 'Internal Server Error' });
    }
  });

  server.db = db;
  server.metaSyncHandle = null;
  let dbClosed = false;
  server.on('close', () => {
    server.metaSyncHandle?.stop?.();
    if (!dbClosed) {
      dbClosed = true;
      try { db.close(); } catch { /* already closed */ }
    }
  });
  return server;
}

const isDirectRun = process.argv[1] && path.resolve(process.argv[1]) === path.resolve(fileURLToPath(import.meta.url));
if (isDirectRun) {
  const port = Number(process.env.VERIFY_PORT || process.env.PORT || 4310);
  const host = process.env.HOST || (process.env.NODE_ENV === 'production' ? '0.0.0.0' : '127.0.0.1');
  const server = createAppServer();
  server.metaSyncHandle = startBackgroundMetaSync(server.db);
  server.listen(port, host, () => {
    console.log(`TFTOverlay Commercial Web Server listening at http://${host}:${port}`);
  });
}
