import crypto from 'node:crypto';

export const PLANS = [
  {
    id: 'free',
    name: 'Starter Miễn Phí',
    badge: 'Miễn Phí Mãi Mãi',
    priceVND: 0,
    priceUSD: 0,
    billingLabel: '0đ / trọn đời',
    durationDays: null,
    maxDevices: 1,
    highlighted: false,
    features: [
      'Thanh ghim 2 dòng chuẩn CoachingTFT/Mobalytics + Sơ đồ Lục giác',
      'Spatial AR 5 ô Shop & Badge chọn Lõi 2-1/3-2/4-2 (0% Lag SCStream)',
      'Kho Web Mobalytics: 63 Đội hình, 94 Tướng, 33 Đồ Ornn, Smeech 9 Tộc',
      'Tặng 3 lượt dùng thử Full Thuật toán Plus mỗi ngày'
    ]
  },
  {
    id: 'pro_monthly',
    name: 'Cao Thủ Plus',
    badge: 'Linh Hoạt',
    priceVND: 79000,
    priceUSD: 3.99,
    billingLabel: '79.000đ / tháng',
    durationDays: 30,
    maxDevices: 2,
    highlighted: false,
    features: [
      'Không giới hạn Gợi Ý Xoay Bài Pro #1 & Khay đồ 0/3 trong trận',
      'Toán Siêu Bội Bể Tướng (E[Gold], Tỉ lệ 2★/3★ theo nhà tranh)',
      'Dự Phóng Lãi Kép Stage 4-2 & Cảnh Báo Bẫy Lõi theo HP',
      'Phân Tích 5 Trục GPI Sau Trận & Gợi ý Đi Chợ ưu tiên',
      'Kích hoạt đồng thời tối đa 2 thiết bị (Windows / macOS, Offline 7 ngày)'
    ]
  },
  {
    id: 'pro_season',
    name: 'Đại Cao Thủ (Mùa 19)',
    badge: 'Phổ Biến • Tiết Kiệm 37%',
    priceVND: 199000,
    priceUSD: 8.99,
    billingLabel: '199.000đ / 4 tháng',
    durationDays: 120,
    maxDevices: 2,
    highlighted: true,
    features: [
      'Trọn bộ quyền lợi Cao Thủ Plus suốt mùa giải Set 19',
      'Chấm hạng Lõi theo đúng bài đang ghim & Mở khóa Smeech/Tộc ẩn',
      'Tự động đồng bộ OTA cấu hình HUD khi Riot vá phiên bản mới',
      'Lưu không giới hạn Bài Tủ & đội hình từ Team Builder',
      'Kích hoạt đồng thời tối đa 2 thiết bị (Windows / macOS)'
    ]
  },
  {
    id: 'pro_lifetime',
    name: 'Thách Đấu Trọn Đời',
    badge: 'Giới Hạn • Sở Hữu Vĩnh Viễn',
    priceVND: 499000,
    priceUSD: 22.99,
    billingLabel: '499.000đ / vĩnh viễn',
    durationDays: null,
    maxDevices: 3,
    highlighted: false,
    features: [
      'Mở khóa Pro vĩnh viễn cho mọi mùa ĐTCL tương lai',
      'Không cần gia hạn định kỳ hàng tháng/mùa',
      'Kích hoạt tối đa 3 thiết bị (Windows PC + MacBook + Studio)',
      'Huy hiệu Founder & quyền truy cập sớm tính năng Beta'
    ]
  }
];

export const PLANS_BY_ID = Object.fromEntries(PLANS.map((p) => [p.id, p]));

const KEY_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

export function generateLicenseKey() {
  const groups = [];
  for (let g = 0; g < 4; g += 1) {
    let chunk = '';
    for (let i = 0; i < 4; i += 1) {
      const idx = crypto.randomInt(0, KEY_ALPHABET.length);
      chunk += KEY_ALPHABET[idx];
    }
    groups.push(chunk);
  }
  return `TFTP-${groups.join('-')}`;
}

export function generateOrderCode() {
  return `TFT${crypto.randomInt(100000, 999999)}`;
}

export function issueLicenseForOrder(db, orderRow) {
  const plan = PLANS_BY_ID[orderRow.plan_id];
  if (!plan || plan.priceVND <= 0) {
    throw new Error('Invalid paid plan');
  }

  const now = new Date();
  const expiresAt = plan.durationDays
    ? new Date(now.getTime() + plan.durationDays * 86_400_000).toISOString()
    : null;

  db.prepare('UPDATE orders SET status = ?, paid_at = ? WHERE id = ?').run(
    'paid',
    now.toISOString(),
    orderRow.id
  );

  // If this order already produced a license, return it idempotently
  const existingForOrder = db.prepare('SELECT * FROM licenses WHERE order_id = ?').get(orderRow.id);
  if (existingForOrder) {
    return existingForOrder;
  }

  const key = generateLicenseKey();
  const info = db.prepare(`
    INSERT INTO licenses (license_key, user_id, order_id, plan_id, status, max_devices, expires_at, created_at)
    VALUES (?, ?, ?, ?, 'active', ?, ?, ?)
  `).run(key, orderRow.user_id, orderRow.id, plan.id, plan.maxDevices, expiresAt, now.toISOString());

  return db.prepare('SELECT * FROM licenses WHERE id = ?').get(info.lastInsertRowid);
}

export function grantLicenseDirect(db, { userId, planId, maxDevicesOverride = null }) {
  const plan = PLANS_BY_ID[planId];
  if (!plan || plan.id === 'free') {
    throw new Error('Plan must be a Pro tier');
  }
  const now = new Date();
  const expiresAt = plan.durationDays
    ? new Date(now.getTime() + plan.durationDays * 86_400_000).toISOString()
    : null;
  const maxDevices = maxDevicesOverride || plan.maxDevices;
  const key = generateLicenseKey();

  const info = db.prepare(`
    INSERT INTO licenses (license_key, user_id, order_id, plan_id, status, max_devices, expires_at, created_at)
    VALUES (?, ?, NULL, ?, 'active', ?, ?, ?)
  `).run(key, userId, plan.id, maxDevices, expiresAt, now.toISOString());

  return db.prepare('SELECT * FROM licenses WHERE id = ?').get(info.lastInsertRowid);
}

function normalizeOsPlatform(osPlatform, macosVersion) {
  const raw = String(osPlatform || '').trim().toLowerCase();
  if (raw.startsWith('win')) return 'windows';
  if (raw.startsWith('mac') || raw.startsWith('darwin')) return 'macos';
  if (String(macosVersion || '').trim()) return 'macos';
  return 'macos';
}

export function activateClientDevice(db, { licenseKey, hardwareId, deviceName, osPlatform, osVersion, macosVersion, appVersion }) {
  const cleanKey = String(licenseKey || '').trim().toUpperCase();
  const cleanHw = String(hardwareId || '').trim();
  const platform = normalizeOsPlatform(osPlatform, macosVersion);
  const cleanDevice = String(deviceName || (platform === 'windows' ? 'Windows PC' : 'Mac')).trim().slice(0, 80);
  const cleanOsVer = String(osVersion ?? macosVersion ?? '').trim().slice(0, 40);
  const legacyMacVer = platform === 'macos' ? cleanOsVer : String(macosVersion || '').trim().slice(0, 40);

  if (!cleanKey || !cleanHw) {
    return { ok: false, statusCode: 400, error: 'Thiếu mã bản quyền hoặc mã định danh thiết bị.' };
  }

  const lic = db.prepare('SELECT * FROM licenses WHERE license_key = ?').get(cleanKey);
  if (!lic) {
    return { ok: false, statusCode: 404, error: 'Mã bản quyền không tồn tại. Vui lòng kiểm tra lại.' };
  }
  if (lic.status !== 'active') {
    return { ok: false, statusCode: 403, error: 'Mã bản quyền đã bị thu hồi hoặc tạm khóa.' };
  }
  if (lic.expires_at && new Date(lic.expires_at).getTime() <= Date.now()) {
    return { ok: false, statusCode: 403, error: 'Mã bản quyền đã hết hạn. Vui lòng gia hạn trên Web.' };
  }

  const nowIso = new Date().toISOString();
  const existingDevice = db.prepare(
    'SELECT * FROM device_activations WHERE license_id = ? AND hardware_id = ?'
  ).get(lic.id, cleanHw);

  const countRow = db.prepare('SELECT COUNT(*) AS cnt FROM device_activations WHERE license_id = ?').get(lic.id);
  let activeCount = countRow?.cnt || 0;

  if (existingDevice) {
    db.prepare(
      'UPDATE device_activations SET device_name = ?, os_platform = ?, os_version = ?, macos_version = ?, app_version = ?, last_seen_at = ? WHERE id = ?'
    ).run(cleanDevice, platform, cleanOsVer, legacyMacVer, String(appVersion || '2.0.0'), nowIso, existingDevice.id);
  } else {
    if (activeCount >= lic.max_devices) {
      return {
        ok: false,
        statusCode: 409,
        error: `Mã đã đạt giới hạn ${lic.max_devices}/${lic.max_devices} thiết bị. Hãy gỡ bớt máy cũ trong Web Dashboard.`
      };
    }
    db.prepare(`
      INSERT INTO device_activations (license_id, hardware_id, device_name, os_platform, os_version, macos_version, app_version, last_seen_at, created_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    `).run(lic.id, cleanHw, cleanDevice, platform, cleanOsVer, legacyMacVer, String(appVersion || '2.0.0'), nowIso, nowIso);
    activeCount += 1;
  }

  const otaRow = db.prepare('SELECT payload_json FROM ota_configs WHERE key = ?').get('hud_layouts_v2');
  const otaHudLayouts = otaRow ? JSON.parse(otaRow.payload_json) : {};
  const plan = PLANS_BY_ID[lic.plan_id];

  return {
    ok: true,
    statusCode: 200,
    data: {
      valid: true,
      licenseKey: lic.license_key,
      planId: lic.plan_id,
      planName: plan?.name || 'TFTOverlay Pro',
      osPlatform: platform,
      expiresAt: lic.expires_at,
      maxDevices: lic.max_devices,
      activeDevices: activeCount,
      activatedAt: nowIso,
      otaHudLayouts
    }
  };
}

export function verifyClientDevice(db, { licenseKey, hardwareId, deviceName, osPlatform, osVersion, macosVersion, appVersion }) {
  const cleanKey = String(licenseKey || '').trim().toUpperCase();
  const cleanHw = String(hardwareId || '').trim();
  if (!cleanKey || !cleanHw) {
    return { ok: false, statusCode: 400, error: 'Thiếu mã bản quyền hoặc mã định danh thiết bị.' };
  }

  const lic = db.prepare('SELECT * FROM licenses WHERE license_key = ?').get(cleanKey);
  if (!lic) {
    return { ok: false, statusCode: 404, error: 'Mã bản quyền không tồn tại.' };
  }
  if (lic.status !== 'active') {
    return { ok: false, statusCode: 403, error: 'Mã bản quyền đã bị thu hồi.' };
  }
  if (lic.expires_at && new Date(lic.expires_at).getTime() <= Date.now()) {
    return { ok: false, statusCode: 403, error: 'Mã bản quyền đã hết hạn.' };
  }

  const existingDevice = db.prepare(
    'SELECT * FROM device_activations WHERE license_id = ? AND hardware_id = ?'
  ).get(lic.id, cleanHw);
  if (!existingDevice) {
    return { ok: false, statusCode: 403, error: 'Thiết bị đã bị gỡ khỏi Web Dashboard. Vui lòng kích hoạt lại.' };
  }

  const nowIso = new Date().toISOString();
  const platform = osPlatform
    ? normalizeOsPlatform(osPlatform, macosVersion)
    : (existingDevice.os_platform || 'macos');
  const cleanDevice = String(deviceName || existingDevice.device_name || (platform === 'windows' ? 'Windows PC' : 'Mac')).trim().slice(0, 80);
  const cleanOsVer = String(osVersion ?? macosVersion ?? existingDevice.os_version ?? existingDevice.macos_version ?? '').trim().slice(0, 40);
  const legacyMacVer = platform === 'macos' ? cleanOsVer : String(macosVersion || existingDevice.macos_version || '').trim().slice(0, 40);

  db.prepare(
    'UPDATE device_activations SET device_name = ?, os_platform = ?, os_version = ?, macos_version = ?, app_version = ?, last_seen_at = ? WHERE id = ?'
  ).run(cleanDevice, platform, cleanOsVer, legacyMacVer, String(appVersion || '3.0.0'), nowIso, existingDevice.id);

  const activeCount = db.prepare('SELECT COUNT(*) AS cnt FROM device_activations WHERE license_id = ?').get(lic.id)?.cnt || 1;
  const otaRow = db.prepare('SELECT payload_json FROM ota_configs WHERE key = ?').get('hud_layouts_v2');
  const otaHudLayouts = otaRow ? JSON.parse(otaRow.payload_json) : {};
  const plan = PLANS_BY_ID[lic.plan_id];

  return {
    ok: true,
    statusCode: 200,
    data: {
      valid: true,
      licenseKey: lic.license_key,
      planId: lic.plan_id,
      planName: plan?.name || 'TFTOverlay Pro',
      osPlatform: platform,
      expiresAt: lic.expires_at,
      maxDevices: lic.max_devices,
      activeDevices: activeCount,
      verifiedAt: nowIso,
      otaHudLayouts
    }
  };
}

export function verifyWebhookSignature(rawBody, signatureHeader) {
  const secret = process.env.PAYMENT_WEBHOOK_SECRET || 'dev_webhook_secret';
  if (!signatureHeader) return false;
  const expected = crypto.createHmac('sha256', secret).update(rawBody).digest('hex');
  const sigClean = String(signatureHeader).replace(/^sha256=/i, '').trim();
  const a = Buffer.from(expected, 'utf8');
  const b = Buffer.from(sigClean, 'utf8');
  if (a.length !== b.length) return false;
  return crypto.timingSafeEqual(a, b);
}
