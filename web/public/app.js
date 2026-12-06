const state = {
  user: null,
  plans: [],
  sandboxAllowed: true,
  metaComps: [],
  activeStyleFilter: 'all',
  authMode: 'register',
  pendingPlanIdAfterAuth: null,
  currentOrder: null
};

function esc(str) {
  return String(str ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function showToast(msg) {
  const el = document.getElementById('web-toast');
  el.textContent = msg;
  el.classList.remove('hidden');
  setTimeout(() => el.classList.add('hidden'), 2600);
}

async function api(url, opts = {}) {
  const res = await fetch(url, {
    credentials: 'same-origin',
    headers: { 'Content-Type': 'application/json', ...(opts.headers || {}) },
    ...opts
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new Error(data.error || `HTTP ${res.status}`);
  }
  return data;
}

function formatVND(amount) {
  if (!amount) return '0đ';
  return `${Number(amount).toLocaleString('vi-VN')}đ`;
}

// Showcase Tabs
document.getElementById('showcase-tabs').addEventListener('click', (e) => {
  const btn = e.target.closest('.sc-tab');
  if (!btn) return;
  document.querySelectorAll('.sc-tab').forEach((b) => b.classList.remove('active'));
  btn.classList.add('active');
  document.getElementById('showcase-img').src = btn.dataset.img;
  document.getElementById('showcase-caption').textContent = btn.dataset.cap;
});

// Close Modals
document.querySelectorAll('[data-close]').forEach((btn) => {
  btn.addEventListener('click', () => {
    document.getElementById(btn.dataset.close).classList.add('hidden');
  });
});

// Auth Modal
function openAuthModal(mode = 'register') {
  state.authMode = mode;
  document.getElementById('auth-error').classList.add('hidden');
  document.getElementById('tab-register').classList.toggle('active', mode === 'register');
  document.getElementById('tab-login').classList.toggle('active', mode === 'login');
  document.getElementById('field-display-name-wrap').classList.toggle('hidden', mode === 'login');
  document.getElementById('auth-submit-btn').textContent =
    mode === 'register' ? 'Tạo Tài Khoản & Tiếp Tục' : 'Đăng Nhập';
  document.getElementById('auth-modal').classList.remove('hidden');
}

document.getElementById('tab-register').addEventListener('click', () => openAuthModal('register'));
document.getElementById('tab-login').addEventListener('click', () => openAuthModal('login'));

document.getElementById('auth-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const errEl = document.getElementById('auth-error');
  errEl.classList.add('hidden');

  const email = document.getElementById('auth-email').value.trim();
  const password = document.getElementById('auth-password').value;
  const displayName = document.getElementById('auth-name').value.trim() || email.split('@')[0];

  try {
    const endpoint = state.authMode === 'register' ? '/api/auth/register' : '/api/auth/login';
    const payload = state.authMode === 'register' ? { email, displayName, password } : { email, password };
    const data = await api(endpoint, { method: 'POST', body: JSON.stringify(payload) });
    state.user = data.user;
    document.getElementById('auth-modal').classList.add('hidden');
    showToast(`Chào mừng ${data.user.displayName}!`);
    await refreshSessionUI();

    if (state.pendingPlanIdAfterAuth) {
      const planId = state.pendingPlanIdAfterAuth;
      state.pendingPlanIdAfterAuth = null;
      await startCheckout(planId);
    }
  } catch (err) {
    errEl.textContent = err.message;
    errEl.classList.remove('hidden');
  }
});

// Pricing & Checkout
async function loadPlans() {
  const data = await api('/api/plans');
  state.plans = data.plans || [];
  state.sandboxAllowed = Boolean(data.sandboxAllowed);

  const grid = document.getElementById('pricing-grid');
  grid.innerHTML = state.plans.map((p) => {
    const isFree = p.priceVND <= 0;
    const btnLabel = isFree ? '⬇ Tải Miễn Phí' : `🚀 Chọn ${p.name}`;
    return `
      <div class="plan-card ${p.highlighted ? 'popular' : ''}">
        <span class="plan-badge">${esc(p.badge)}</span>
        <h3>${esc(p.name)}</h3>
        <div>
          <div class="plan-price">${esc(formatVND(p.priceVND))}</div>
          <div class="plan-usd">${isFree ? 'Không cần thẻ tín dụng' : `(~$${p.priceUSD} USD) • ${p.maxDevices} máy Mac`}</div>
        </div>
        <ul class="plan-features">
          ${p.features.map((f) => `<li>${esc(f)}</li>`).join('')}
        </ul>
        <button class="btn ${p.highlighted ? 'btn-gold' : (isFree ? 'btn-ghost' : 'btn-cyan-outline')} btn-full plan-select-btn" data-plan="${esc(p.id)}">
          ${btnLabel}
        </button>
      </div>
    `;
  }).join('');

  grid.querySelectorAll('.plan-select-btn').forEach((btn) => {
    btn.addEventListener('click', () => handlePlanClick(btn.dataset.plan));
  });
}

async function handlePlanClick(planId) {
  if (planId === 'free') {
    window.location.href = '/api/releases/download';
    return;
  }
  if (!state.user) {
    state.pendingPlanIdAfterAuth = planId;
    openAuthModal('register');
    return;
  }
  await startCheckout(planId);
}

async function startCheckout(planId) {
  try {
    const data = await api('/api/billing/checkout', {
      method: 'POST',
      body: JSON.stringify({ planId, paymentMethod: 'vietqr' })
    });
    state.currentOrder = data.order;
    document.getElementById('ck-plan-name').textContent = data.order.planName;
    document.getElementById('ck-order-code').textContent = data.order.orderCode;
    document.getElementById('ck-amount').textContent = `${formatVND(data.order.amountVND)} ($${data.order.amountUSD})`;
    document.getElementById('ck-bank-id').textContent = data.vietqr.bankId;
    document.getElementById('ck-account-no').textContent = data.vietqr.accountNo;
    document.getElementById('ck-account-name').textContent = data.vietqr.accountName;
    document.getElementById('ck-memo').textContent = data.vietqr.memo;

    const qrImg = document.getElementById('ck-qr-img');
    const qrFallback = document.getElementById('ck-qr-fallback');
    qrImg.classList.remove('hidden');
    qrFallback.classList.add('hidden');
    qrImg.src = data.vietqr.qrUrl;
    qrImg.onerror = () => {
      qrImg.classList.add('hidden');
      qrFallback.textContent = `VietQR: ${data.vietqr.bankId} ${data.vietqr.accountNo} • ${data.vietqr.memo}`;
      qrFallback.classList.remove('hidden');
    };

    document.getElementById('ck-sandbox-box').classList.toggle('hidden', !data.sandboxAllowed);
    document.getElementById('ck-pending-view').classList.remove('hidden');
    document.getElementById('ck-success-view').classList.add('hidden');
    document.getElementById('checkout-modal').classList.remove('hidden');
  } catch (err) {
    showToast(err.message);
  }
}

document.getElementById('btn-copy-memo').addEventListener('click', () => {
  navigator.clipboard?.writeText(document.getElementById('ck-memo').textContent);
  showToast('Đã chép nội dung chuyển khoản!');
});

document.getElementById('btn-sandbox-confirm').addEventListener('click', async () => {
  if (!state.currentOrder) return;
  try {
    const res = await api('/api/billing/sandbox-confirm', {
      method: 'POST',
      body: JSON.stringify({ orderCode: state.currentOrder.orderCode })
    });
    document.getElementById('ck-issued-key').textContent = res.licenseKey;
    document.getElementById('ck-pending-view').classList.add('hidden');
    document.getElementById('ck-success-view').classList.remove('hidden');
    await refreshDashboard();
  } catch (err) {
    showToast(err.message);
  }
});

document.getElementById('btn-copy-issued-key').addEventListener('click', () => {
  navigator.clipboard?.writeText(document.getElementById('ck-issued-key').textContent);
  showToast('Đã sao chép mã TFTP!');
});

document.getElementById('btn-goto-dashboard').addEventListener('click', () => {
  document.getElementById('checkout-modal').classList.add('hidden');
  document.getElementById('dashboard-section').scrollIntoView({ behavior: 'smooth' });
});

// Release Metadata & Meta Comps
async function loadReleaseAndMeta() {
  try {
    const rel = await api('/api/releases/latest');
    if (rel.sizeMB > 0) {
      document.getElementById('release-size-label').textContent = `Apple Silicon • v${rel.version} (${rel.sizeMB} MB)`;
    }
    if (rel.sha256) {
      document.getElementById('release-sha-pill').textContent = `🔒 SHA-256: ${rel.sha256.slice(0, 12)}...`;
    }
    document.getElementById('release-dl-count').textContent = `⬇ ${rel.downloadCount} lượt tải`;
  } catch { /* ignore */ }

  try {
    const meta = await api('/api/meta/summary');
    state.metaComps = meta.comps || [];
    const setNum = String(meta.tftSet || 'TFTSet19').replace('TFTSet', 'Mùa ');
    document.getElementById('meta-set-badge').textContent = `${setNum} • Đồng bộ từ MetaTFT`;
    document.getElementById('meta-stats-summary').textContent =
      `${meta.compsCount} đội hình • ${meta.unitsCount} tướng • ${meta.itemsCount} trang bị • ${meta.augmentsCount} lõi nâng cấp`;
    renderMetaComps();
  } catch { /* ignore */ }
}

function renderMetaComps() {
  const list = document.getElementById('meta-comps-list');
  const filtered = state.metaComps.filter((c) => {
    if (state.activeStyleFilter === 'all') return true;
    return String(c.style || '').toLowerCase().includes(state.activeStyleFilter.toLowerCase());
  });

  list.innerHTML = filtered.slice(0, 8).map((c) => `
    <div class="comp-row">
      <div class="comp-meta">
        <div class="tier-box ${esc(c.tier)}">${esc(c.tier)}</div>
        <div>
          <div style="font-weight:800;font-size:14.5px;">${esc(c.title)}</div>
          <div class="muted" style="font-size:12px;">${esc(c.style)} • TB ${Number(c.avgPlacement).toFixed(2)} • Top 4: ${Math.round(c.top4Rate)}%</div>
        </div>
      </div>
      <div class="comp-units">
        ${c.units.slice(0, 9).map((u) => `
          <div class="unit-chip cost-${esc(u.cost)}" title="${esc(u.nameVI)}">
            <img src="${esc(u.iconUrl)}" alt="${esc(u.nameVI)}" loading="lazy" />
            ${u.items && u.items.length ? `<div class="unit-items">${u.items.filter(i => i.iconUrl).map(i => `<img src="${esc(i.iconUrl)}" alt="${esc(i.nameVI)}" />`).join('')}</div>` : ''}
          </div>
        `).join('')}
      </div>
      <button class="btn btn-cyan-outline btn-sm copy-comp-code-btn" data-code="${esc(c.teamCode)}" data-title="${esc(c.title)}">
        📋 Chép Mã
      </button>
    </div>
  `).join('');

  list.querySelectorAll('.copy-comp-code-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      navigator.clipboard?.writeText(btn.dataset.code);
      showToast(`Đã chép mã đội hình ${btn.dataset.title}!`);
    });
  });
}

document.getElementById('meta-style-filters').addEventListener('click', (e) => {
  const pill = e.target.closest('.pill');
  if (!pill) return;
  document.querySelectorAll('#meta-style-filters .pill').forEach((p) => p.classList.remove('active'));
  pill.classList.add('active');
  state.activeStyleFilter = pill.dataset.style;
  renderMetaComps();
});

// Dashboard & Session
async function refreshSessionUI() {
  const nav = document.getElementById('nav-actions');
  const dashSec = document.getElementById('dashboard-section');

  if (!state.user) {
    nav.innerHTML = `
      <button class="btn btn-ghost" id="btn-open-login">Đăng nhập</button>
      <button class="btn btn-primary" id="btn-open-register">Đăng ký Pro</button>
    `;
    document.getElementById('btn-open-login').addEventListener('click', () => openAuthModal('login'));
    document.getElementById('btn-open-register').addEventListener('click', () => openAuthModal('register'));
    dashSec.classList.add('hidden');
    return;
  }

  nav.innerHTML = `
    <a href="#dashboard-section" class="btn btn-cyan-outline btn-sm">🔑 ${esc(state.user.displayName)}${state.user.role === 'admin' ? ' (Admin)' : ''}</a>
  `;
  dashSec.classList.remove('hidden');
  await refreshDashboard();
}

async function refreshDashboard() {
  if (!state.user) return;
  try {
    const data = await api('/api/dashboard');
    document.getElementById('dash-user-name').textContent = data.user.displayName;
    document.getElementById('dash-user-email').textContent = data.user.email;

    const licBox = document.getElementById('dash-licenses-list');
    if (!data.licenses.length) {
      licBox.innerHTML = `<div class="muted">Bạn chưa có gói Pro nào. <a href="#pricing" class="cyan-text">Chọn gói Pro ngay ➔</a></div>`;
    } else {
      licBox.innerHTML = data.licenses.map((l) => `
        <div class="item-row-box">
          <div>
            <div style="font-weight:800;">${esc(l.planName)} <span class="version-pill">${esc(l.status)}</span></div>
            <div style="margin-top:4px;"><code>${esc(l.licenseKey)}</code></div>
            <div class="muted" style="font-size:11.5px;margin-top:4px;">Tối đa ${l.maxDevices} máy Mac • ${l.expiresAt ? `Hết hạn: ${new Date(l.expiresAt).toLocaleDateString('vi-VN')}` : 'Vĩnh viễn'}</div>
          </div>
          <button class="btn btn-gold btn-sm copy-key-btn" data-key="${esc(l.licenseKey)}">📋 Chép</button>
        </div>
      `).join('');
      licBox.querySelectorAll('.copy-key-btn').forEach((btn) => {
        btn.addEventListener('click', () => {
          navigator.clipboard?.writeText(btn.dataset.key);
          showToast('Đã chép mã bản quyền!');
        });
      });
    }

    const devBox = document.getElementById('dash-devices-list');
    if (!data.devices.length) {
      devBox.innerHTML = `<div class="muted">Chưa có máy Mac nào kích hoạt mã TFTP.</div>`;
    } else {
      devBox.innerHTML = data.devices.map((d) => `
        <div class="item-row-box">
          <div>
            <div style="font-weight:800;">💻 ${esc(d.deviceName)}</div>
            <div class="muted" style="font-size:11.5px;">Key: <code>${esc(d.licenseKey)}</code> • macOS ${esc(d.macosVersion || '14+')}</div>
          </div>
          <button class="btn btn-danger-outline btn-xs unbind-dev-btn" data-id="${d.id}">Gỡ máy</button>
        </div>
      `).join('');
      devBox.querySelectorAll('.unbind-dev-btn').forEach((btn) => {
        btn.addEventListener('click', async () => {
          await api(`/api/licenses/devices/${btn.dataset.id}`, { method: 'DELETE' });
          showToast('Đã gỡ thiết bị thành công!');
          await refreshDashboard();
        });
      });
    }

    const ordersBody = document.getElementById('dash-orders-body');
    ordersBody.innerHTML = data.orders.length
      ? data.orders.map((o) => `
        <tr>
          <td><code>${esc(o.orderCode)}</code></td>
          <td>${esc(o.planName)}</td>
          <td>${formatVND(o.amountVND)}</td>
          <td>${esc(o.paymentMethod.toUpperCase())}</td>
          <td>${o.status === 'paid' ? '<span style="color:#22c55e;font-weight:800;">Đã thanh toán</span>' : '<span style="color:#fbbf24;">Chờ thanh toán</span>'}</td>
          <td>${o.status === 'pending' && state.sandboxAllowed ? `<button class="btn btn-gold btn-xs retry-pay-btn" data-code="${esc(o.orderCode)}">Xác nhận Sandbox</button>` : '—'}</td>
        </tr>
      `).join('')
      : `<tr><td colspan="6" class="muted">Chưa có giao dịch nào.</td></tr>`;

    ordersBody.querySelectorAll('.retry-pay-btn').forEach((btn) => {
      btn.addEventListener('click', async () => {
        await api('/api/billing/sandbox-confirm', { method: 'POST', body: JSON.stringify({ orderCode: btn.dataset.code }) });
        showToast('Đã kích hoạt đơn hàng!');
        await refreshDashboard();
      });
    });

    if (data.user.role === 'admin') {
      document.getElementById('admin-section').classList.remove('hidden');
      await refreshAdminConsole();
    } else {
      document.getElementById('admin-section').classList.add('hidden');
    }
  } catch { /* ignore */ }
}

async function refreshAdminConsole() {
  try {
    const adm = await api('/api/admin/overview');
    document.getElementById('admin-kpi-row').innerHTML = `
      <div class="kpi-box"><div class="kpi-val">${adm.stats.usersCount}</div><div class="kpi-lbl">Thành viên</div></div>
      <div class="kpi-box"><div class="kpi-val">${adm.stats.activeLicenses}</div><div class="kpi-lbl">Bản quyền Active</div></div>
      <div class="kpi-box"><div class="kpi-val">${formatVND(adm.stats.revenueVND)}</div><div class="kpi-lbl">Tổng doanh thu</div></div>
      <div class="kpi-box"><div class="kpi-val">${adm.stats.devicesCount}</div><div class="kpi-lbl">Máy Mac kích hoạt</div></div>
      <div class="kpi-box"><div class="kpi-val">${adm.stats.downloadsCount}</div><div class="kpi-lbl">Lượt tải .zip</div></div>
    `;
    document.getElementById('admin-ota-json').value = JSON.stringify(adm.otaHudLayouts, null, 2);
  } catch { /* ignore */ }
}

document.getElementById('btn-refresh-admin').addEventListener('click', refreshDashboard);

document.getElementById('admin-grant-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const email = document.getElementById('grant-email').value.trim();
  const planId = document.getElementById('grant-plan').value;
  try {
    const res = await api('/api/admin/licenses/grant', {
      method: 'POST',
      body: JSON.stringify({ email, planId })
    });
    document.getElementById('admin-grant-result').innerHTML = `✅ Đã cấp mã: <code>${esc(res.licenseKey)}</code>`;
    await refreshAdminConsole();
    await refreshDashboard();
  } catch (err) {
    document.getElementById('admin-grant-result').textContent = `❌ ${err.message}`;
  }
});

document.getElementById('btn-save-ota').addEventListener('click', async () => {
  try {
    const layouts = JSON.parse(document.getElementById('admin-ota-json').value);
    await api('/api/admin/ota-hud', { method: 'PUT', body: JSON.stringify({ layouts }) });
    showToast('Đã cập nhật cấu hình OTA HUD!');
  } catch (err) {
    showToast(`Lỗi JSON: ${err.message}`);
  }
});

document.getElementById('btn-logout').addEventListener('click', async () => {
  await api('/api/auth/logout', { method: 'POST' });
  state.user = null;
  await refreshSessionUI();
  showToast('Đã đăng xuất');
});

async function bootstrap() {
  await Promise.all([loadPlans(), loadReleaseAndMeta()]);
  try {
    const me = await api('/api/auth/me');
    state.user = me.user;
  } catch {
    state.user = null;
  }
  await refreshSessionUI();
}

bootstrap();
