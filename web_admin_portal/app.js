// ==============================================================================
// Tez Rider Web-based Admin Portal
// Full desktop-first management dashboard for Admins
// ==============================================================================

const SUPABASE_URL = 'https://arrqsvejrfdbacfwtpcc.supabase.co';
const SUPABASE_ANON_KEY = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImFycnFzdmVqcmZkYmFjZnd0cGNjIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzcxMTczODksImV4cCI6MjA5MjY5MzM4OX0.3_0AHeKg5pM8dA9HK6f3merIrfi7SknKRaQ8kByQe7U';

// Initialize Supabase Client
const supabase = window.supabase.createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
  auth: { persistSession: true, autoRefreshToken: true }
});

// App State
let currentAdmin = null;
let currentTab = 'dashboard';
let users = [];
let orders = [];
let payoutAccounts = {};   // rider_user_id -> payout account
let codSettledByRider = {}; // rider_user_id -> PKR handed over
let auditLogs = [];
let orderItemsMap = {}; // order_id -> list of items

// Charts
let ordersChartInstance = null;
let statusChartInstance = null;

// Modal States
let selectedVendorForReview = null;
let selectedUserForBlock = null;

// DOM Elements
const authSection = document.getElementById('authSection');
const appSection = document.getElementById('appSection');
const loginForm = document.getElementById('loginForm');
const loginAlert = document.getElementById('loginAlert');
const adminUserEmail = document.getElementById('adminUserEmail');

// --- Initialization ---
window.addEventListener('DOMContentLoaded', async () => {
  updateClock();
  setInterval(updateClock, 1000);

  // Check existing session
  const { data: { session } } = await supabase.auth.getSession();
  if (session && session.user) {
    await verifyAndLoadAdmin(session.user);
  } else {
    showAuth();
  }

  setupEventListeners();
});

function updateClock() {
  const clockEl = document.getElementById('currentTime');
  if (clockEl) {
    const now = new Date();
    clockEl.innerText = now.toLocaleString('en-US', {
      weekday: 'short', month: 'short', day: 'numeric',
      hour: '2-digit', minute: '2-digit', second: '2-digit'
    });
  }
}

function setupEventListeners() {
  loginForm.addEventListener('submit', async (e) => {
    e.preventDefault();
    const email = document.getElementById('loginEmail').value.trim();
    const password = document.getElementById('loginPassword').value;
    const submitBtn = document.getElementById('loginSubmitBtn');

    submitBtn.disabled = true;
    submitBtn.innerHTML = '<i class="fa-solid fa-spinner fa-spin"></i> Authenticating...';
    hideAlert();

    try {
      const { data, error } = await supabase.auth.signInWithPassword({ email, password });
      if (error) throw error;
      await verifyAndLoadAdmin(data.user);
    } catch (err) {
      showAlert(err.message || 'Login failed. Please verify credentials.', 'error');
    } finally {
      submitBtn.disabled = false;
      submitBtn.innerHTML = '<span>Sign In to Admin Portal</span><i class="fa-solid fa-arrow-right text-sm"></i>';
    }
  });
}

function showAlert(message, type = 'error') {
  loginAlert.className = `mb-4 p-3 rounded-xl text-sm font-medium ${
    type === 'error' ? 'bg-rose-50 text-rose-700 border border-rose-200' : 'bg-emerald-50 text-emerald-700 border border-emerald-200'
  }`;
  loginAlert.innerText = message;
  loginAlert.classList.remove('hidden');
}

function hideAlert() {
  loginAlert.classList.add('hidden');
}

async function verifyAndLoadAdmin(authUser) {
  try {
    // Check if user is in users table and role is admin
    const { data: userProfile, error } = await supabase
      .from('users')
      .select('*')
      .eq('email', authUser.email)
      .maybeSingle();

    if (error || !userProfile || userProfile.role !== 'admin') {
      await supabase.auth.signOut();
      showAlert('Access Denied: Only accounts with Admin role can access this portal.', 'error');
      showAuth();
      return;
    }

    currentAdmin = userProfile;
    adminUserEmail.innerText = currentAdmin.email;
    showApp();
    await refreshData();
    setupRealtime();
  } catch (err) {
    console.error('Error verifying admin:', err);
    showAlert('Error verifying privileges.', 'error');
    showAuth();
  }
}

function showAuth() {
  authSection.classList.remove('hidden');
  appSection.classList.add('hidden');
}

function showApp() {
  authSection.classList.add('hidden');
  appSection.classList.remove('hidden');
  playTabEntrance(document.querySelector('.tab-content:not(.hidden)'));
}

async function logoutAdmin() {
  await supabase.auth.signOut();
  currentAdmin = null;
  showAuth();
}

// --- Data Fetching ---
async function refreshData() {
  try {
    const [usersRes, ordersRes, auditRes] = await Promise.all([
      supabase.from('users').select('*').order('created_at', { ascending: false }),
      supabase.from('orders').select('*').order('created_at', { ascending: false }),
      supabase.from('admin_audit_logs').select('*').order('created_at', { ascending: false }).limit(100)
    ]);

    if (usersRes.data) users = usersRes.data;
    if (ordersRes.data) orders = ordersRes.data;
    if (auditRes.data) auditLogs = auditRes.data;

    // Update pending badge
    const pendingVendors = users.filter(u => (u.role === 'vendor' || u.role === 'rider') && u.verification_status === 'pending' && !u.is_blocked);
    const pendingBadge = document.getElementById('pendingBadge');
    const pendingApprovalsCount = document.getElementById('pendingApprovalsCount');
    if (pendingVendors.length > 0) {
      pendingBadge.innerText = pendingVendors.length;
      pendingBadge.classList.remove('hidden');
    } else {
      pendingBadge.classList.add('hidden');
    }
    if (pendingApprovalsCount) pendingApprovalsCount.innerText = `${pendingVendors.length} Pending`;

    renderDashboard();
    renderApprovalsTable();
    renderVendorsTable();
    renderRidersTable();
    renderCustomersTable();
    renderOrdersTable();
    renderAuditTable();
  } catch (err) {
    console.error('Data refresh error:', err);
  }
}

function setupRealtime() {
  supabase
    .channel('admin_realtime_channel')
    .on('postgres_changes', { event: '*', schema: 'public', table: 'orders' }, () => refreshData())
    .on('postgres_changes', { event: '*', schema: 'public', table: 'users' }, () => refreshData())
    .on('postgres_changes', { event: '*', schema: 'public', table: 'admin_audit_logs' }, () => refreshData())
    .subscribe();
}

// --- Navigation ---
// Replays the dashboard entrance animation on a tab panel (see styles.css).
function playTabEntrance(panel) {
  if (!panel) return;
  panel.classList.remove('tab-enter');
  void panel.offsetWidth; // restart the CSS animation
  panel.classList.add('tab-enter');
}

function switchTab(tabId) {
  currentTab = tabId;
  document.querySelectorAll('.tab-btn').forEach(btn => {
    btn.classList.toggle('active', btn.getAttribute('data-tab') === tabId);
  });

  document.querySelectorAll('.tab-content').forEach(content => {
    content.classList.toggle('hidden', content.id !== `tab-${tabId}`);
  });
  playTabEntrance(document.getElementById(`tab-${tabId}`));
  if (tabId === 'finance') renderFinance();

  const titles = {
    dashboard: 'Dashboard Overview',
    approvals: 'Vendor Verification Queue',
    vendors: 'Vendors Directory',
    riders: 'Riders Fleet & CNIC Verification',
    customers: 'Customer Base',
    orders: 'Orders & Proof of Delivery Audit',
    audit: 'Administrative Audit Trail',
    finance: 'Company Finance & Profitability'
  };
  document.getElementById('pageTitle').innerText = titles[tabId] || 'Dashboard';
}

// --- Tab 1: Dashboard Rendering ---
function renderDashboard() {
  const totalRevenue = orders.reduce((sum, o) => sum + (parseFloat(o.amount) || 0), 0);
  const deliveredOrders = orders.filter(o => o.order_status === 'delivered').length;
  const cancelledOrders = orders.filter(o => o.order_status === 'cancelled').length;
  const activeRiders = users.filter(u => u.role === 'rider' && !u.is_blocked).length;
  const pendingVendors = users.filter(u => u.role === 'vendor' && u.verification_status === 'pending').length;
  const activeCustomers = users.filter(u => u.role === 'customer' && !u.is_blocked).length;
  const activeVendors = users.filter(u => u.role === 'vendor' && u.verification_status === 'approved' && !u.is_blocked).length;

  document.getElementById('statRevenue').innerText = `Rs. ${totalRevenue.toLocaleString()}`;
  document.getElementById('statOrders').innerText = orders.length;
  document.getElementById('statDeliveredSub').innerText = `${deliveredOrders} Completed`;
  document.getElementById('statRiders').innerText = activeRiders;
  document.getElementById('statPendingVendors').innerText = pendingVendors;

  const cancelRate = orders.length > 0 ? ((cancelledOrders / orders.length) * 100).toFixed(1) : 0;
  document.getElementById('statCancellationRate').innerText = `${cancelRate}%`;
  document.getElementById('statActiveCustomers').innerText = activeCustomers;
  document.getElementById('statActiveVendors').innerText = activeVendors;

  renderCharts();
  renderTopVendors();
  renderCodSettlements();
  loadSettlementData().then(renderCodSettlements);
}

// Same rule as FinancialService.summarizeCod in the app: commission on the
// delivery fee only (stored on the order when the server calculated it).
function codSettlementFor(o) {
  const status = String(o.order_status || '').toLowerCase();
  const pay = String(o.payment_status || 'pending').toLowerCase();
  const method = String(o.payment_method || 'cod').toLowerCase();
  if (status !== 'delivered') return null;
  if (!['', 'cod', 'cash', 'cash_on_delivery'].includes(method)) return null;
  if (pay === 'failed' || pay === 'refunded') return null;
  const amount = parseFloat(o.amount) || 0;
  if (amount <= 0) return null;
  const fare = parseFloat(o.fare) || 0;
  const delivery = fare > 0 ? fare : (parseFloat(o.delivery_fee) || 0);
  const round2 = v => Math.round(v * 100) / 100;
  let rider, company;
  const storedRider = parseFloat(o.rider_earning) || 0;
  if (String(o.commission_status || '').toLowerCase() === 'calculated' && storedRider > 0) {
    rider = storedRider;
    company = o.company_commission != null ? (parseFloat(o.company_commission) || 0) : round2(Math.max(delivery - rider, 0));
  } else {
    const rate = parseFloat(o.commission_rate_company);
    const pct = Number.isFinite(rate) && rate > 0 ? rate : 10;
    company = round2(delivery * pct / 100);
    rider = round2(Math.max(delivery - company, 0));
  }
  return { amount, rider, company };
}

async function loadSettlementData() {
  payoutAccounts = {};
  codSettledByRider = {};
  try {
    const [{ data: acc }, { data: paid }] = await Promise.all([
      supabase.from('rider_payout_accounts').select('*'),
      supabase.from('rider_cod_settlements').select('rider_user_id, amount'),
    ]);
    (acc || []).forEach(a => { payoutAccounts[a.rider_user_id] = a; });
    (paid || []).forEach(p => {
      codSettledByRider[p.rider_user_id] = (codSettledByRider[p.rider_user_id] || 0) + (parseFloat(p.amount) || 0);
    });
  } catch (_) { /* tables not created yet: show collections only */ }
}

function payoutText(a) {
  if (!a) return '<span class="text-slate-400">Not added</span>';
  const method = { jazzcash: 'JazzCash', easypaisa: 'EasyPaisa', bank: a.bank_name || 'Bank' }[a.method] || a.method;
  return `${escapeHtml(method)} · ${escapeHtml(a.account_title)}<br><span class="text-[11px] text-slate-500">${escapeHtml(a.account_number)}</span>`;
}

async function recordCodSettlement(riderId, outstanding) {
  const amountRaw = prompt(`Cash received from this rider (PKR). Outstanding: ${Math.round(outstanding)}`, Math.round(outstanding));
  if (amountRaw === null) return;
  const amount = parseFloat(amountRaw);
  if (!Number.isFinite(amount) || amount <= 0) { alert('Enter an amount greater than zero.'); return; }
  const method = (prompt('Method (cash / jazzcash / easypaisa / bank)', 'cash') || 'cash').trim().toLowerCase();
  const reference = prompt('Reference / receipt number (optional)', '') || null;
  try {
    const { data, error } = await supabase.rpc('admin_record_cod_settlement', {
      p_rider_id: parseInt(riderId), p_amount: amount, p_method: method, p_reference: reference, p_note: null,
    });
    if (error) throw error;
    if (!data || data.success !== true) throw new Error((data && data.message) || 'Not recorded.');
    await loadSettlementData();
    renderCodSettlements();
  } catch (err) {
    alert(`Could not record settlement: ${err.message}`);
  }
}

function renderCodSettlements() {
  const body = document.getElementById('codSettlementBody');
  if (!body) return;
  const byRider = {};
  const total = { cash: 0, rider: 0, company: 0 };
  orders.forEach(o => {
    const s = codSettlementFor(o);
    if (!s || o.rider_id == null) return;
    const r = byRider[o.rider_id] || (byRider[o.rider_id] = { count: 0, cash: 0, rider: 0, company: 0 });
    r.count++; r.cash += s.amount; r.rider += s.rider; r.company += s.company;
    total.cash += s.amount; total.rider += s.rider; total.company += s.company;
  });
  const fmt = v => `Rs. ${Math.round(v).toLocaleString()}`;
  document.getElementById('codTotalCash').innerText = fmt(total.cash);
  document.getElementById('codTotalRider').innerText = fmt(total.rider);
  document.getElementById('codTotalCommission').innerText = fmt(total.company);
  const totalSettled = Object.values(codSettledByRider).reduce((a, b) => a + b, 0);
  document.getElementById('codTotalPayable').innerText =
    `${fmt(Math.max(total.cash - total.rider - totalSettled, 0))} outstanding`;

  const ids = Object.keys(byRider).sort((a, b) => (byRider[b].cash - byRider[b].rider) - (byRider[a].cash - byRider[a].rider));
  if (ids.length === 0) {
    body.innerHTML = '<tr><td colspan="9" class="py-4 px-3 text-xs text-slate-400">No delivered Cash-on-Delivery orders yet.</td></tr>';
    return;
  }
  body.innerHTML = ids.map(id => {
    const r = byRider[id];
    const u = users.find(x => String(x.id) === String(id));
    const name = u ? (u.name || u.email || `Rider #${id}`) : `Rider #${id}`;
    const payable = Math.max(r.cash - r.rider, 0);
    const settled = codSettledByRider[id] || 0;
    const outstanding = Math.max(payable - settled, 0);
    return `<tr class="border-b border-slate-50 align-top">
      <td class="py-2 px-3 font-semibold text-slate-800">${escapeHtml(name)}<div class="text-[11px] font-normal text-slate-500 mt-1">${payoutText(payoutAccounts[id])}</div></td>
      <td class="py-2 px-3 text-right">${r.count}</td>
      <td class="py-2 px-3 text-right">${fmt(r.cash)}</td>
      <td class="py-2 px-3 text-right text-emerald-700">${fmt(r.rider)}</td>
      <td class="py-2 px-3 text-right text-indigo-700">${fmt(r.company)}</td>
      <td class="py-2 px-3 text-right">${fmt(payable)}</td>
      <td class="py-2 px-3 text-right text-emerald-700">${fmt(settled)}</td>
      <td class="py-2 px-3 text-right font-bold text-rose-700">${fmt(outstanding)}</td>
      <td class="py-2 px-3 text-right"><button onclick="recordCodSettlement('${id}', ${outstanding})" class="px-2.5 py-1 text-xs font-semibold rounded-lg bg-emerald-600 text-white">Record cash</button></td>
    </tr>`;
  }).join('');
}

function renderCharts() {
  // 1. Orders Lifecycle Chart
  const statusCounts = {
    delivered: orders.filter(o => o.order_status === 'delivered').length,
    on_the_way: orders.filter(o => o.order_status === 'on_the_way').length,
    preparing: orders.filter(o => o.order_status === 'preparing').length,
    placed: orders.filter(o => o.order_status === 'placed' || o.order_status === 'pending').length,
    cancelled: orders.filter(o => o.order_status === 'cancelled').length,
  };

  const statusCtx = document.getElementById('statusChart');
  if (statusCtx) {
    if (statusChartInstance) statusChartInstance.destroy();
    statusChartInstance = new Chart(statusCtx, {
      type: 'doughnut',
      data: {
        labels: ['Delivered', 'On the way', 'Preparing', 'Placed', 'Cancelled'],
        datasets: [{
          data: [
            statusCounts.delivered,
            statusCounts.on_the_way,
            statusCounts.preparing,
            statusCounts.placed,
            statusCounts.cancelled
          ],
          backgroundColor: ['#10b981', '#6366f1', '#f59e0b', '#38bdf8', '#ef4444']
        }]
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        plugins: { legend: { position: 'bottom' } }
      }
    });
  }

  // 2. Orders Volume Chart
  const ordersCtx = document.getElementById('ordersChart');
  if (ordersCtx) {
    if (ordersChartInstance) ordersChartInstance.destroy();

    // Group last 7 days
    const days = [];
    const counts = [];
    for (let i = 6; i >= 0; i--) {
      const d = new Date();
      d.setDate(d.getDate() - i);
      const dayStr = d.toISOString().split('T')[0];
      const count = orders.filter(o => (o.created_at || '').startsWith(dayStr)).length;
      days.push(d.toLocaleDateString('en-US', { weekday: 'short' }));
      counts.push(count);
    }

    ordersChartInstance = new Chart(ordersCtx, {
      type: 'bar',
      data: {
        labels: days,
        datasets: [{
          label: 'Orders Count',
          data: counts,
          backgroundColor: '#4f46e5',
          borderRadius: 8
        }]
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        scales: {
          y: { beginAtZero: true, ticks: { precision: 0 } }
        }
      }
    });
  }
}

function renderTopVendors() {
  const topListEl = document.getElementById('topVendorsList');
  if (!topListEl) return;

  const vendorRevenue = {};
  orders.forEach(o => {
    if (o.vendor_id) {
      vendorRevenue[o.vendor_id] = (vendorRevenue[o.vendor_id] || 0) + (parseFloat(o.amount) || 0);
    }
  });

  const sortedVendorIds = Object.keys(vendorRevenue).sort((a, b) => vendorRevenue[b] - vendorRevenue[a]).slice(0, 5);

  if (sortedVendorIds.length === 0) {
    topListEl.innerHTML = '<p class="text-xs text-slate-400">No order data available yet.</p>';
    return;
  }

  topListEl.innerHTML = sortedVendorIds.map((vId, idx) => {
    const vendor = users.find(u => String(u.id) === String(vId));
    const name = vendor ? (vendor.business_name || vendor.name) : `Vendor #${vId}`;
    const rev = vendorRevenue[vId];
    return `
      <div class="flex items-center justify-between p-2.5 rounded-xl bg-slate-50 border border-slate-100">
        <div class="flex items-center gap-3">
          <span class="w-6 h-6 rounded-full bg-indigo-100 text-indigo-700 font-bold text-xs flex items-center justify-center">#${idx + 1}</span>
          <div>
            <p class="text-xs font-bold text-slate-800">${escapeHtml(name)}</p>
            <p class="text-[11px] text-slate-500">${vendor ? (vendor.email || '') : ''}</p>
          </div>
        </div>
        <span class="text-xs font-bold text-emerald-600">Rs. ${rev.toLocaleString()}</span>
      </div>
    `;
  }).join('');
}

// --- Tab 2: Vendor Approvals ---
function renderApprovalsTable() {
  const tbody = document.getElementById('approvalsTableBody');
  if (!tbody) return;

  const pending = users.filter(u => (u.role === 'vendor' || u.role === 'rider') && u.verification_status === 'pending' && !u.is_blocked);

  if (pending.length === 0) {
    tbody.innerHTML = `
      <tr>
        <td colspan="5" class="py-12 text-center text-slate-400">
          <i class="fa-solid fa-circle-check text-emerald-500 text-2xl mb-2"></i>
          <p class="text-sm font-semibold">Verification queue is completely clear!</p>
          <p class="text-xs">All rider and vendor applications have been reviewed.</p>
        </td>
      </tr>
    `;
    return;
  }

  tbody.innerHTML = pending.map(v => `
    <tr class="hover:bg-slate-50 transition">
      <td class="py-3 px-4">
        <p class="font-bold text-slate-800">${escapeHtml(v.business_name || v.name)}</p>
        <span class="text-xs text-slate-500">${escapeHtml(v.email)}</span>
        <span class="ml-1 px-1.5 py-0.5 rounded text-[10px] font-bold uppercase ${v.role === 'rider' ? 'bg-sky-100 text-sky-700' : 'bg-violet-100 text-violet-700'}">${v.role}</span>
      </td>
      <td class="py-3 px-4 text-xs text-slate-600">
        <p><i class="fa-solid fa-phone text-slate-400 mr-1"></i>${escapeHtml(v.phone || 'N/A')}</p>
        <p class="truncate max-w-xs"><i class="fa-solid fa-location-dot text-slate-400 mr-1"></i>${escapeHtml(v.business_address || v.address || 'N/A')}</p>
      </td>
      <td class="py-3 px-4 text-xs">
        <span class="px-2 py-0.5 rounded bg-slate-100 text-slate-700 font-mono">CNIC: ${escapeHtml(v.cnic || v.cnic_number || 'Not provided')}</span>
        ${v.license_number ? `<span class="block text-[11px] text-slate-500 mt-1">Lic: ${escapeHtml(v.license_number)}</span>` : ''}
      </td>
      <td class="py-3 px-4 text-xs text-slate-500">
        ${v.created_at ? new Date(v.created_at).toLocaleDateString() : 'N/A'}
      </td>
      <td class="py-3 px-4 text-right space-x-2">
        <button onclick="openAccountReview('${v.id}')"
                class="px-3 py-1.5 text-xs font-bold rounded-xl bg-indigo-600 hover:bg-indigo-700 text-white transition shadow-sm">
          Review Application
        </button>
      </td>
    </tr>
  `).join('');
}

function openVendorReviewModal(vendorId) {
  return openAccountReview(vendorId);
  // eslint-disable-next-line no-unreachable
  const vendor = users.find(u => String(u.id) === String(vendorId));
  if (!vendor) return;

  selectedVendorForReview = vendor;
  document.getElementById('reviewVendorName').innerText = vendor.business_name || vendor.name;
  document.getElementById('reviewVendorEmail').innerText = vendor.email;
  document.getElementById('reviewVendorPhone').innerText = vendor.phone || 'N/A';
  document.getElementById('reviewVendorAddress').innerText = vendor.business_address || vendor.address || 'N/A';
  document.getElementById('reviewVendorReason').value = '';

  document.getElementById('vendorReviewModal').classList.remove('hidden');
}

function closeVendorReviewModal() {
  document.getElementById('vendorReviewModal').classList.add('hidden');
  selectedVendorForReview = null;
}

async function submitVendorReview(isApproved) {
  if (!selectedVendorForReview) return;
  const reason = document.getElementById('reviewVendorReason').value.trim();

  if (!isApproved && !reason) {
    alert('Please enter a rejection reason.');
    return;
  }

  try {
    const { data, error } = await supabase.rpc('admin_review_vendor', {
      p_vendor_id: parseInt(selectedVendorForReview.id),
      p_approved: isApproved,
      p_reason: reason,
      p_admin_email: currentAdmin.email
    });
    if (error) throw error;
    if (!data || data.success !== true) throw new Error((data && data.message) || 'Review was not applied.');

    closeVendorReviewModal();
    await refreshData();
  } catch (err) {
    alert(`Action failed: ${err.message}`);
  }
}

// --- Tab 3: Vendors Directory ---
function renderVendorsTable() {
  const tbody = document.getElementById('vendorsTableBody');
  if (!tbody) return;

  const search = (document.getElementById('vendorSearchInput')?.value || '').toLowerCase();
  const filter = document.getElementById('vendorStatusFilter')?.value || 'all';

  let list = users.filter(u => u.role === 'vendor');
  if (filter === 'blocked') list = list.filter(u => u.is_blocked);
  else if (filter !== 'all') list = list.filter(u => u.verification_status === filter);

  if (search) {
    list = list.filter(u =>
      (u.name || '').toLowerCase().includes(search) ||
      (u.business_name || '').toLowerCase().includes(search) ||
      (u.email || '').toLowerCase().includes(search)
    );
  }

  tbody.innerHTML = list.map(v => {
    const isApproved = v.verification_status === 'approved';
    const isBlocked = !!v.is_blocked;

    return `
      <tr class="hover:bg-slate-50 transition">
        <td class="py-3 px-4">
          <p class="font-bold text-slate-800">${escapeHtml(v.business_name || v.name)}</p>
          <span class="text-xs text-slate-400 font-mono">ID: ${v.id}</span>
        </td>
        <td class="py-3 px-4 text-xs text-slate-600">
          <p>${escapeHtml(v.email)}</p>
          <p class="text-slate-400">${escapeHtml(v.phone || 'No phone')}</p>
        </td>
        <td class="py-3 px-4">
          <span class="px-2.5 py-0.5 rounded-full text-xs font-bold ${
            isApproved ? 'bg-emerald-100 text-emerald-700' :
            v.verification_status === 'pending' ? 'bg-amber-100 text-amber-700' : 'bg-rose-100 text-rose-700'
          }">
            ${v.verification_status || 'unverified'}
          </span>
        </td>
        <td class="py-3 px-4">
          <span class="px-2.5 py-0.5 rounded-full text-xs font-bold ${
            isBlocked ? 'bg-rose-100 text-rose-700' : 'bg-emerald-100 text-emerald-700'
          }">
            ${isBlocked ? 'Suspended' : 'Active'}
          </span>
        </td>
        <td class="py-3 px-4 text-right space-x-2">
          <button onclick="openAccountReview('${v.id}')"
                  class="px-2.5 py-1 text-xs font-semibold rounded-lg bg-indigo-600 text-white">Review</button>
          <button onclick="openBlockModal('${v.id}')"
                  class="px-2.5 py-1 text-xs font-semibold rounded-lg ${
                    isBlocked ? 'bg-emerald-50 text-emerald-700 border border-emerald-200' : 'bg-rose-50 text-rose-700 border border-rose-200'
                  }">
            ${isBlocked ? 'Reactivate' : 'Suspend'}
          </button>
        </td>
      </tr>
    `;
  }).join('');
}

// --- Tab 4: Riders Fleet & CNIC Verification ---
function renderRidersTable() {
  const tbody = document.getElementById('ridersTableBody');
  if (!tbody) return;

  const search = (document.getElementById('riderSearchInput')?.value || '').toLowerCase();
  const filter = document.getElementById('riderStatusFilter')?.value || 'all';

  let list = users.filter(u => u.role === 'rider');
  if (filter === 'blocked') list = list.filter(u => u.is_blocked);
  else if (filter !== 'all') list = list.filter(u => u.verification_status === filter);

  if (search) {
    list = list.filter(u =>
      (u.name || '').toLowerCase().includes(search) ||
      (u.email || '').toLowerCase().includes(search)
    );
  }

  tbody.innerHTML = list.map(r => {
    const hasCnic = !!(r.cnic_front_path && r.cnic_back_path);
    const [vLabel, vCls] = verificationLabel(r);
    const isBlocked = !!r.is_blocked;

    return `
      <tr class="hover:bg-slate-50 transition">
        <td class="py-3 px-4">
          <p class="font-bold text-slate-800">${escapeHtml(r.name)}</p>
          <span class="text-xs text-slate-400 font-mono">ID: ${r.id}</span>
        </td>
        <td class="py-3 px-4 text-xs text-slate-600">
          <p>${escapeHtml(r.email)}</p>
          <p class="text-slate-400">${escapeHtml(r.phone || 'No phone')}</p>
        </td>
        <td class="py-3 px-4 text-xs space-y-1">
          <span class="px-2 py-0.5 rounded font-medium ${hasCnic ? 'bg-emerald-100 text-emerald-800' : 'bg-amber-100 text-amber-800'}">
            ${hasCnic ? 'CNIC Uploaded' : 'Missing Documents'}
          </span>
          <span class="block w-fit px-2 py-0.5 rounded-full font-bold ${vCls}">${vLabel}</span>
        </td>
        <td class="py-3 px-4">
          <span class="px-2.5 py-0.5 rounded-full text-xs font-bold ${
            isBlocked ? 'bg-rose-100 text-rose-700' : 'bg-emerald-100 text-emerald-700'
          }">
            ${isBlocked ? 'Suspended' : 'Active'}
          </span>
        </td>
        <td class="py-3 px-4 text-right space-x-2">
          <button onclick="openAccountReview('${r.id}')"
                  class="px-2.5 py-1 text-xs font-semibold rounded-lg bg-indigo-600 text-white">Review</button>
          <button onclick="openBlockModal('${r.id}')"
                  class="px-2.5 py-1 text-xs font-semibold rounded-lg ${
                    isBlocked ? 'bg-emerald-50 text-emerald-700 border border-emerald-200' : 'bg-rose-50 text-rose-700 border border-rose-200'
                  }">
            ${isBlocked ? 'Reactivate' : 'Suspend'}
          </button>
        </td>
      </tr>
    `;
  }).join('');
}

// --- Tab 5: Customers ---
function renderCustomersTable() {
  const tbody = document.getElementById('customersTableBody');
  if (!tbody) return;

  const search = (document.getElementById('customerSearchInput')?.value || '').toLowerCase();
  let list = users.filter(u => u.role === 'customer');

  if (search) {
    list = list.filter(u =>
      (u.name || '').toLowerCase().includes(search) ||
      (u.email || '').toLowerCase().includes(search)
    );
  }

  tbody.innerHTML = list.map(c => {
    const isBlocked = !!c.is_blocked;
    return `
      <tr class="hover:bg-slate-50 transition">
        <td class="py-3 px-4">
          <p class="font-bold text-slate-800">${escapeHtml(c.name)}</p>
          <span class="text-xs text-slate-400 font-mono">ID: ${c.id}</span>
        </td>
        <td class="py-3 px-4 text-xs text-slate-600">${escapeHtml(c.email)}</td>
        <td class="py-3 px-4 text-xs text-slate-600">${escapeHtml(c.phone || 'N/A')}</td>
        <td class="py-3 px-4">
          <span class="px-2.5 py-0.5 rounded-full text-xs font-bold ${
            isBlocked ? 'bg-rose-100 text-rose-700' : 'bg-emerald-100 text-emerald-700'
          }">
            ${isBlocked ? 'Suspended' : 'Active'}
          </span>
        </td>
        <td class="py-3 px-4 text-right">
          <button onclick="openBlockModal('${c.id}')"
                  class="px-2.5 py-1 text-xs font-semibold rounded-lg ${
                    isBlocked ? 'bg-emerald-50 text-emerald-700 border border-emerald-200' : 'bg-rose-50 text-rose-700 border border-rose-200'
                  }">
            ${isBlocked ? 'Reactivate' : 'Suspend'}
          </button>
        </td>
      </tr>
    `;
  }).join('');
}

// --- Tab 6: Orders & Proof of Delivery Audit ---
function renderOrdersTable() {
  const tbody = document.getElementById('ordersTableBody');
  if (!tbody) return;

  const search = (document.getElementById('orderSearchInput')?.value || '').toLowerCase();
  const filter = document.getElementById('orderStatusFilter')?.value || 'all';

  let list = orders;
  if (filter !== 'all') list = list.filter(o => o.order_status === filter);
  if (search) {
    list = list.filter(o =>
      String(o.id).includes(search) ||
      (o.delivery_address || '').toLowerCase().includes(search)
    );
  }

  tbody.innerHTML = list.map(o => {
    const hasProof = o.delivery_proof_url != null && o.delivery_proof_url !== '';
    const hasOtp = o.otp_verified_at != null;

    let proofBadge = '<span class="text-xs text-slate-400">None</span>';
    if (hasProof && hasOtp) {
      proofBadge = '<span class="px-2 py-0.5 text-xs font-bold rounded-full bg-emerald-100 text-emerald-800 flex items-center gap-1 w-fit"><i class="fa-solid fa-camera"></i> Photo & OTP Verified</span>';
    } else if (hasProof) {
      proofBadge = '<span class="px-2 py-0.5 text-xs font-bold rounded-full bg-indigo-100 text-indigo-800 flex items-center gap-1 w-fit"><i class="fa-solid fa-camera"></i> Photo Uploaded</span>';
    } else if (o.delivery_exception_reason) {
      proofBadge = '<span class="px-2 py-0.5 text-xs font-bold rounded-full bg-amber-100 text-amber-800 flex items-center gap-1 w-fit"><i class="fa-solid fa-triangle-exclamation"></i> Exception</span>';
    }

    return `
      <tr class="hover:bg-slate-50 transition">
        <td class="py-3 px-4">
          <span class="font-mono font-bold text-slate-900">#${o.id}</span>
          <span class="block text-xs text-slate-500 truncate max-w-xs">${escapeHtml(o.delivery_address || '')}</span>
        </td>
        <td class="py-3 px-4 text-xs font-semibold text-slate-800">
          Rs. ${parseFloat(o.amount || 0).toLocaleString()}
          <span class="block text-[11px] text-slate-400 font-normal uppercase">${escapeHtml(o.payment_method || 'COD')}</span>
        </td>
        <td class="py-3 px-4">
          <span class="px-2.5 py-0.5 rounded-full text-xs font-bold ${
            o.order_status === 'delivered' ? 'bg-emerald-100 text-emerald-800' :
            o.order_status === 'on_the_way' ? 'bg-indigo-100 text-indigo-800' :
            o.order_status === 'cancelled' ? 'bg-rose-100 text-rose-800' : 'bg-slate-100 text-slate-800'
          }">
            ${o.order_status || 'placed'}
          </span>
        </td>
        <td class="py-3 px-4">${proofBadge}</td>
        <td class="py-3 px-4 text-xs text-slate-500">
          ${o.created_at ? new Date(o.created_at).toLocaleString() : 'N/A'}
        </td>
        <td class="py-3 px-4 text-right">
          <button onclick="openOrderDetailModal('${o.id}')"
                  class="px-3 py-1.5 text-xs font-bold rounded-xl bg-slate-900 hover:bg-slate-800 text-white transition">
            Inspect Details
          </button>
        </td>
      </tr>
    `;
  }).join('');
}

async function openOrderDetailModal(orderId) {
  const order = orders.find(o => String(o.id) === String(orderId));
  if (!order) return;

  document.getElementById('orderModalId').innerText = `Order #${order.id}`;
  const statusEl = document.getElementById('orderModalStatus');
  statusEl.innerText = (order.order_status || 'placed').toUpperCase();
  statusEl.className = `inline-block mt-1 px-2.5 py-0.5 rounded-full text-xs font-bold ${
    order.order_status === 'delivered' ? 'bg-emerald-100 text-emerald-800' : 'bg-indigo-100 text-indigo-800'
  }`;

  document.getElementById('orderModalTotal').innerText = `Rs. ${parseFloat(order.amount || 0).toLocaleString()}`;

  // Delivery Proof Section
  const photoWrapper = document.getElementById('proofPhotoWrapper');
  const otpStatus = document.getElementById('proofOtpStatus');
  const timestampEl = document.getElementById('proofTimestamp');
  const coordsEl = document.getElementById('proofCoordinates');
  const accuracyEl = document.getElementById('proofAccuracy');
  const mockStatus = document.getElementById('proofMockStatus');
  const locationAction = document.getElementById('proofLocationAction');
  const exceptionBox = document.getElementById('proofExceptionBox');

  if (order.delivery_proof_url) {
    renderProofPhoto(photoWrapper, order.delivery_proof_url);
  } else {
    photoWrapper.textContent = '';
    const none = document.createElement('span');
    none.className = 'text-xs text-slate-400';
    none.textContent = 'No proof photo recorded yet';
    photoWrapper.appendChild(none);
  }

  otpStatus.innerText = order.otp_verified_at ? `Verified at ${new Date(order.otp_verified_at).toLocaleTimeString()}` : 'Not verified';
  otpStatus.className = `font-bold ${order.otp_verified_at ? 'text-emerald-600' : 'text-slate-500'}`;

  timestampEl.innerText = order.delivery_proof_timestamp ? new Date(order.delivery_proof_timestamp).toLocaleString() : 'N/A';

  if (order.delivery_proof_lat && order.delivery_proof_lng) {
    coordsEl.innerText = `${Number(order.delivery_proof_lat).toFixed(5)}, ${Number(order.delivery_proof_lng).toFixed(5)}`;
    locationAction.innerHTML = `
      <a href="https://maps.google.com/?q=${Number(order.delivery_proof_lat)},${Number(order.delivery_proof_lng)}" rel="noopener noreferrer" target="_blank"
         class="inline-flex items-center gap-1.5 text-xs font-semibold text-indigo-600 hover:underline">
        <i class="fa-solid fa-map-location-dot"></i> View on Google Maps
      </a>
    `;
  } else {
    coordsEl.innerText = 'N/A';
    locationAction.innerHTML = '';
  }

  accuracyEl.innerText = order.delivery_proof_accuracy ? `±${Number(order.delivery_proof_accuracy).toFixed(1)} meters` : 'N/A';

  if (order.delivery_far_from_address) {
    const d = order.delivery_distance_m != null ? Math.round(Number(order.delivery_distance_m)) : '?';
    mockStatus.innerText = `FAR FROM CUSTOMER ADDRESS (${d} m) ⚠️`;
    mockStatus.className = 'font-bold text-rose-600';
  } else if (order.delivery_is_mocked) {
    mockStatus.innerText = 'FLAGGED MOCK GPS ⚠️';
    mockStatus.className = 'font-bold text-rose-600';
  } else {
    mockStatus.innerText = 'Legitimate Device GPS ✅';
    mockStatus.className = 'font-bold text-emerald-600';
  }

  if (order.delivery_exception_reason) {
    exceptionBox.classList.remove('hidden');
    document.getElementById('proofExceptionReason').innerText = order.delivery_exception_reason;
    addExceptionResolveButtons(exceptionBox, order);
  } else {
    exceptionBox.classList.add('hidden');
  }

  // Load Order Items & Add-ons
  const itemsContainer = document.getElementById('orderItemsList');
  itemsContainer.innerHTML = '<p class="text-xs text-slate-400">Loading order items snapshot...</p>';

  try {
    const { data: items } = await supabase
      .from('order_items')
      .select('*, product:products(name, price)')
      .eq('order_id', order.id);

    if (!items || items.length === 0) {
      itemsContainer.innerHTML = '<p class="text-xs text-slate-400">No items registered for this order.</p>';
    } else {
      itemsContainer.innerHTML = items.map(item => {
        const prodName = item.product?.name || `Product #${item.product_id}`;
        const unitPrice = parseFloat(item.price || 0);
        const addons = item.selected_addons || [];

        return `
          <div class="p-2.5 rounded-xl bg-slate-50 border border-slate-100">
            <div class="flex justify-between items-center text-xs">
              <span class="font-bold text-slate-800">${item.quantity}x ${escapeHtml(prodName)}</span>
              <span class="font-semibold text-slate-700">Rs. ${(unitPrice * item.quantity).toLocaleString()}</span>
            </div>
            ${addons.length > 0 ? `
              <div class="mt-1.5 pt-1.5 border-t border-slate-200 space-y-1">
                <span class="text-[10px] uppercase font-bold text-indigo-600">Add-ons & Meal Customizations:</span>
                ${addons.map(a => `
                  <div class="flex justify-between text-[11px] text-slate-600 pl-2">
                    <span>+ ${escapeHtml(a.name || a.addon_option_name)} (x${a.quantity || 1})</span>
                    <span>Rs. ${(parseFloat(a.price || 0) * (a.quantity || 1)).toLocaleString()}</span>
                  </div>
                `).join('')}
              </div>
            ` : ''}
          </div>
        `;
      }).join('');
    }
  } catch (err) {
    itemsContainer.innerHTML = '<p class="text-xs text-rose-500">Failed to load order items.</p>';
  }

  document.getElementById('orderDetailModal').classList.remove('hidden');
}

function closeOrderDetailModal() {
  document.getElementById('orderDetailModal').classList.add('hidden');
}

// --- Tab 7: Audit Logs ---
function renderAuditTable() {
  const tbody = document.getElementById('auditTableBody');
  if (!tbody) return;

  if (auditLogs.length === 0) {
    tbody.innerHTML = '<tr><td colspan="5" class="py-8 text-center text-slate-400">No administrative audit records logged yet.</td></tr>';
    return;
  }

  tbody.innerHTML = auditLogs.map(log => `
    <tr class="hover:bg-slate-50 transition text-xs">
      <td class="py-3 px-4 text-slate-500 whitespace-nowrap">${new Date(log.created_at).toLocaleString()}</td>
      <td class="py-3 px-4 font-semibold text-slate-800">${escapeHtml(log.admin_email || 'admin')}</td>
      <td class="py-3 px-4">
        <span class="px-2 py-0.5 rounded font-bold ${
          log.action.includes('APPROVE') ? 'bg-emerald-100 text-emerald-800' :
          log.action.includes('REJECT') || log.action.includes('SUSPEND') ? 'bg-rose-100 text-rose-800' : 'bg-slate-100 text-slate-800'
        }">${escapeHtml(log.action)}</span>
      </td>
      <td class="py-3 px-4">
        <span class="font-bold text-slate-700">${escapeHtml(log.target_type)}</span>
        <span class="text-slate-400 ml-1">#${escapeHtml(log.target_id)}</span>
        ${log.target_name ? `<p class="text-[11px] text-slate-500 font-medium">${escapeHtml(log.target_name)}</p>` : ''}
      </td>
      <td class="py-3 px-4 text-slate-600">${escapeHtml(log.reason || 'None provided')}</td>
    </tr>
  `).join('');
}

// --- Block / Suspend User Modal ---
function openBlockModal(userId) {
  const user = users.find(u => String(u.id) === String(userId));
  if (!user) return;

  selectedUserForBlock = user;
  const isBlocked = !!user.is_blocked;

  document.getElementById('blockModalTitle').innerText = isBlocked ? 'Reactivate Account' : 'Suspend Account';
  document.getElementById('blockModalDescription').innerText = isBlocked
    ? `Reactivating ${user.name}'s account will restore their access immediately.`
    : `Suspending ${user.name}'s account will immediately revoke access and prevent sign-in.`;

  const reasonContainer = document.getElementById('blockReasonContainer');
  if (isBlocked) {
    reasonContainer.classList.add('hidden');
  } else {
    reasonContainer.classList.remove('hidden');
    document.getElementById('blockReasonInput').value = '';
  }

  const confirmBtn = document.getElementById('blockConfirmBtn');
  confirmBtn.innerText = isBlocked ? 'Confirm Reactivation' : 'Confirm Suspension';
  confirmBtn.className = `px-4 py-2 text-xs font-bold rounded-xl text-white transition ${
    isBlocked ? 'bg-emerald-600 hover:bg-emerald-700' : 'bg-rose-600 hover:bg-rose-700'
  }`;

  document.getElementById('blockUserModal').classList.remove('hidden');
}

function closeBlockUserModal() {
  document.getElementById('blockUserModal').classList.add('hidden');
  selectedUserForBlock = null;
}

async function confirmToggleBlock() {
  if (!selectedUserForBlock) return;
  const isBlockedNow = !!selectedUserForBlock.is_blocked;
  const targetBlocked = !isBlockedNow;
  const reason = document.getElementById('blockReasonInput').value.trim();

  if (targetBlocked && !reason) {
    alert('Please enter a suspension reason.');
    return;
  }

  try {
    const { data, error } = await supabase.rpc('admin_toggle_user_block', {
      p_user_id: parseInt(selectedUserForBlock.id),
      p_blocked: targetBlocked,
      p_reason: reason,
      p_admin_email: currentAdmin.email
    });
    if (error) throw error;
    if (!data || data.success !== true) throw new Error((data && data.message) || 'Update was not applied.');

    closeBlockUserModal();
    await refreshData();
  } catch (err) {
    alert(`Failed to update account status: ${err.message}`);
  }
}

// Utility: escape HTML
function escapeHtml(text) {
  if (!text) return '';
  return String(text)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#039;');
}


// --- Proof photo: safe rendering (https only, DOM APIs, signed-URL fallback for private bucket) ---
function renderProofPhoto(wrapper, rawUrl) {
  wrapper.textContent = '';
  let url;
  try { url = new URL(String(rawUrl)); } catch (_) { url = null; }
  if (!url || url.protocol !== 'https:') {
    const bad = document.createElement('span');
    bad.className = 'text-xs text-rose-500';
    bad.textContent = 'Proof link is not a valid https URL';
    wrapper.appendChild(bad);
    return;
  }
  const img = document.createElement('img');
  img.alt = 'Doorstep Proof';
  img.className = 'w-full h-full object-cover rounded-xl cursor-pointer';
  img.referrerPolicy = 'no-referrer';
  let triedSigned = false;
  img.addEventListener('error', async () => {
    if (triedSigned) return;
    triedSigned = true;
    // bucket may be private: derive the object path and ask Storage for a signed URL
    const m = url.pathname.match(/\/storage\/v1\/object\/(?:public|sign|authenticated)\/([^/]+)\/(.+)$/);
    if (!m) return;
    const { data } = await supabase.storage.from(decodeURIComponent(m[1])).createSignedUrl(decodeURIComponent(m[2]), 600);
    if (data && data.signedUrl) img.src = data.signedUrl;
  });
  img.addEventListener('click', () => window.open(img.src, '_blank', 'noopener,noreferrer'));
  img.src = url.href;
  wrapper.appendChild(img);
}

// --- Delivery exception review (admin_resolve_delivery_exception RPC) ---
function addExceptionResolveButtons(box, order) {
  const old = box.querySelector('[data-resolve-box]');
  if (old) old.remove();
  if (order.order_status !== 'delivery_exception') return;
  const row = document.createElement('div');
  row.setAttribute('data-resolve-box', '1');
  row.className = 'flex gap-2 mt-3';
  [['complete', 'Mark delivered', 'bg-emerald-600'], ['redeliver', 'Send rider back (new OTP)', 'bg-amber-600']].forEach(([decision, label, color]) => {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = `px-3 py-1.5 rounded-lg text-xs font-bold text-white ${color}`;
    b.textContent = label;
    b.addEventListener('click', async () => {
      const notes = (prompt('Resolution notes (required):') || '').trim();
      if (!notes) return;
      const { data, error } = await supabase.rpc('admin_resolve_delivery_exception', {
        p_order_id: parseInt(order.id), p_decision: decision, p_notes: notes
      });
      if (error || !data || data.success !== true) {
        alert((error && error.message) || (data && data.message) || 'Could not resolve exception.');
        return;
      }
      await refreshData();
      alert('Exception resolved.');
    });
    row.appendChild(b);
  });
  box.appendChild(row);
}

// ==============================================================================
// Account verification review (riders & vendors)
// Documents are loaded with short-lived signed URLs from the PRIVATE
// cnic-documents bucket; storage policies only allow admins to read them.
// ==============================================================================
const MISSING_LABELS = {
  full_name: 'Full legal name', phone: 'Phone number', profile_picture: 'Profile picture',
  cnic_number: 'Valid CNIC number', cnic_expired: 'CNIC expired', cnic_front: 'CNIC front image',
  cnic_back: 'CNIC back image', residential_address: 'Residential address',
  emergency_contact: 'Emergency contact', vehicle_registration: 'Valid vehicle number plate',
  vehicle_model: 'Vehicle model', vehicle_type: 'Vehicle type', vehicle_color: 'Vehicle colour', store_name: 'Store name', store_address: 'Store address',
  store_location: 'Store map location', verification_documents: 'CNIC images or business document',
  cnic_expiry: 'CNIC expiry date', vehicle_registration_document: 'Vehicle registration document',
  driving_licence_number: 'Driving licence number', driving_licence_image: 'Driving licence image',
  driving_licence_expired: 'Driving licence expired', business_category: 'Business category',
  business_contact: 'Business contact', payout_account: 'Payout account',
};

const DOC_LABELS = {
  profile_photo: 'Profile photograph', cnic: 'CNIC (front & back)',
  driving_licence: 'Driving licence', vehicle_registration: 'Vehicle registration document',
};
const DOC_STATUS_CLS = {
  approved: 'bg-emerald-100 text-emerald-700', pending: 'bg-amber-100 text-amber-700',
  rejected: 'bg-rose-100 text-rose-700', expired: 'bg-orange-100 text-orange-700', missing: 'bg-slate-100 text-slate-500',
};

let reviewTargetId = null;

function verificationLabel(u) {
  if (u.is_blocked) return ['Suspended', 'bg-rose-100 text-rose-700'];
  switch ((u.verification_status || '').toLowerCase()) {
    case 'approved': return ['Verified', 'bg-emerald-100 text-emerald-700'];
    case 'rejected': return ['Rejected', 'bg-rose-100 text-rose-700'];
    case 'pending': return ['Pending', 'bg-amber-100 text-amber-700'];
    default: return ['Incomplete', 'bg-slate-100 text-slate-600'];
  }
}

async function signedDoc(path) {
  if (!path) return null;
  if (/^https?:\/\//.test(path)) return path;
  // Driving licence / vehicle papers live in rider-documents (older ones in
  // cnic-documents); CNIC images in cnic-documents.
  const file = path.split('/').pop();
  const buckets = /^(licence_doc|vehicle_doc)_/.test(file)
    ? ['rider-documents', 'cnic-documents'] : ['cnic-documents'];
  for (const bucket of buckets) {
    const { data, error } = await supabase.storage.from(bucket).createSignedUrl(path, 300);
    if (!error && data) return data.signedUrl;
  }
  return null;
}

function ensureReviewModal() {
  if (document.getElementById('accountReviewModal')) return;
  const el = document.createElement('div');
  el.id = 'accountReviewModal';
  el.className = 'hidden fixed inset-0 z-50 bg-slate-900/60 flex items-start justify-center overflow-y-auto p-4';
  el.innerHTML = `
    <div class="bg-white rounded-2xl shadow-xl w-full max-w-3xl my-8">
      <div class="flex items-center justify-between px-6 py-4 border-b border-slate-100">
        <h3 id="arTitle" class="font-bold text-slate-900">Review account</h3>
        <button onclick="closeAccountReview()" class="text-slate-400 hover:text-slate-700 text-xl" aria-label="Close">&times;</button>
      </div>
      <div id="arBody" class="p-6 space-y-5 text-sm"><p class="text-slate-400">Loading…</p></div>
      <div class="px-6 py-4 border-t border-slate-100 space-y-3">
        <label for="arReason" class="text-xs font-semibold text-slate-600">Reason (required to reject; shown to the user)</label>
        <textarea id="arReason" rows="2" class="w-full rounded-xl border border-slate-200 p-2 text-sm" placeholder="e.g. CNIC back image is blurry — please upload a clearer photo"></textarea>
        <div class="flex flex-wrap gap-2 justify-end">
          <button id="arSuspendBtn" class="px-3 py-2 text-xs font-bold rounded-xl border border-rose-200 text-rose-700 bg-rose-50"></button>
          <button onclick="submitAccountReview(false)" class="px-4 py-2 text-xs font-bold rounded-xl bg-rose-600 hover:bg-rose-700 text-white">Reject</button>
          <button onclick="submitAccountReview(true)" class="px-4 py-2 text-xs font-bold rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white">Approve</button>
        </div>
      </div>
    </div>`;
  document.body.appendChild(el);
}

function docCard(label, url) {
  return `
    <div>
      <p class="text-xs font-semibold text-slate-500 mb-1">${escapeHtml(label)}</p>
      ${url
        ? `<a href="${escapeHtml(url)}" target="_blank" rel="noopener"><img src="${escapeHtml(url)}" alt="${escapeHtml(label)}" class="w-full h-40 object-cover rounded-xl border border-slate-200"></a>`
        : '<div class="w-full h-40 rounded-xl border border-dashed border-slate-300 flex items-center justify-center text-xs text-slate-400">Not provided</div>'}
    </div>`;
}

function infoRow(label, value) {
  return `<div class="flex justify-between gap-4 py-1 border-b border-slate-50"><span class="text-slate-500">${escapeHtml(label)}</span><span class="font-medium text-slate-800 text-right">${escapeHtml(value == null || value === '' ? '—' : String(value))}</span></div>`;
}

async function openAccountReview(userId) {
  ensureReviewModal();
  reviewTargetId = parseInt(userId);
  document.getElementById('arReason').value = '';
  document.getElementById('arBody').innerHTML = '<p class="text-slate-400">Loading…</p>';
  document.getElementById('accountReviewModal').classList.remove('hidden');

  const { data, error } = await supabase.rpc('admin_get_verification_details', { p_user_id: reviewTargetId });
  if (error || !data || data.success !== true) {
    document.getElementById('arBody').innerHTML =
      `<p class="text-rose-600">${escapeHtml((data && data.message) || (error && error.message) || 'Could not load details. Make sure profile_verification_migration.sql has been run.')}</p>`;
    return;
  }
  const u = data.user, r = data.rider || {}, v = data.vendor || {};
  const [label, cls] = verificationLabel(u);
  document.getElementById('arTitle').innerText = `${u.role === 'vendor' ? 'Vendor' : 'Rider'} · ${u.name || u.email}`;

  const suspendBtn = document.getElementById('arSuspendBtn');
  suspendBtn.innerText = u.is_blocked ? 'Reactivate account' : 'Suspend account';
  suspendBtn.onclick = () => { closeAccountReview(); openBlockModal(String(u.id)); };

  const [front, back, vehicleDoc, businessDoc, licenceDoc] = await Promise.all([
    signedDoc(u.cnic_front_path), signedDoc(u.cnic_back_path),
    signedDoc(r.vehicle_doc_path), signedDoc(v.business_doc_path), signedDoc(r.licence_doc_path),
  ]);
  const docs = data.documents || [];
  const payout = data.payout;
  const docRows = docs.map(d => {
    const st = d.status || 'missing';
    const canReview = st !== 'missing';
    return `<tr class="border-b border-slate-50">
      <td class="py-2 pr-2 font-semibold">${escapeHtml(DOC_LABELS[d.doc_type] || d.doc_type)}</td>
      <td class="py-2 pr-2"><span class="px-2 py-0.5 rounded-full text-xs font-bold ${DOC_STATUS_CLS[st] || ''}">${escapeHtml(st)}</span>
        ${d.expires_on ? `<span class="text-xs text-slate-400 ml-1">exp ${escapeHtml(d.expires_on)}</span>` : ''}
        ${d.rejection_reason ? `<div class="text-xs text-rose-600">${escapeHtml(d.rejection_reason)}</div>` : ''}
        ${d.replacement_requested_at ? '<div class="text-xs text-amber-700">Replacement requested</div>' : ''}</td>
      <td class="py-2 text-right whitespace-nowrap">
        ${canReview ? `<button onclick="reviewDocument('${d.doc_type}', true)" class="px-2 py-1 text-xs font-bold rounded-lg bg-emerald-600 text-white">Approve</button>
        <button onclick="reviewDocument('${d.doc_type}', false)" class="px-2 py-1 text-xs font-bold rounded-lg bg-rose-600 text-white">Reject</button>` : ''}
        ${(d.doc_type === 'cnic' || d.doc_type === 'driving_licence') && st === 'approved'
          ? `<button onclick="allowReplacement('${d.doc_type}')" class="px-2 py-1 text-xs font-bold rounded-lg border border-slate-300">Allow replacement</button>` : ''}
      </td></tr>`;
  }).join('');
  const payoutHtml = payout
    ? `${infoRow('Method', payout.method)}${infoRow('Account title', payout.account_title)}${infoRow('Account / IBAN', payout.account_number)}${infoRow('Bank', payout.bank_name)}
       ${infoRow('Status', payout.verification_status)}${payout.rejection_reason ? infoRow('Rejection', payout.rejection_reason) : ''}
       <div class="flex gap-2 justify-end mt-2">
         <button onclick="reviewPayout(false)" class="px-3 py-1.5 text-xs font-bold rounded-lg bg-rose-600 text-white">Reject payout</button>
         <button onclick="reviewPayout(true)" class="px-3 py-1.5 text-xs font-bold rounded-lg bg-emerald-600 text-white">Verify payout</button>
       </div>`
    : '<p class="text-xs text-slate-400">No payout account submitted.</p>';

  const missing = (data.missing || []).map(m => MISSING_LABELS[m] || m);
  const history = data.history || [];

  document.getElementById('arBody').innerHTML = `
    <div class="flex items-center gap-4">
      ${u.profile_image
        ? `<img src="${escapeHtml(u.profile_image)}" alt="Profile picture" class="w-20 h-20 rounded-full object-cover border">`
        : '<div class="w-20 h-20 rounded-full bg-slate-100 flex items-center justify-center text-xs text-rose-600 font-bold">No photo</div>'}
      <div>
        <p class="text-lg font-bold text-slate-900">${escapeHtml(u.name || '')}</p>
        <p class="text-slate-500">${escapeHtml(u.email || '')} · ${escapeHtml(u.phone || 'No phone')}</p>
        <span class="inline-block mt-1 px-2.5 py-0.5 rounded-full text-xs font-bold ${cls}">${label}</span>
        ${u.rejection_reason ? `<p class="text-xs text-rose-600 mt-1">Last rejection: ${escapeHtml(u.rejection_reason)}</p>` : ''}
      </div>
    </div>
    ${missing.length
      ? `<div class="rounded-xl bg-amber-50 border border-amber-200 p-3 text-xs text-amber-800"><b>Missing:</b> ${missing.map(escapeHtml).join(', ')}. Approval is blocked until these are provided.</div>`
      : '<div class="rounded-xl bg-emerald-50 border border-emerald-200 p-3 text-xs text-emerald-800">All required items are present.</div>'}
    <div>
      <h4 class="font-bold text-slate-800 mb-1">Documents</h4>
      <p class="text-xs text-slate-500 mb-2">Approve or reject each document (the reason box below is sent with a rejection). The account can be approved only when every document is approved.</p>
      <table class="w-full text-sm">${docRows || '<tr><td class="text-xs text-slate-400">No documents.</td></tr>'}</table>
    </div>
    <div>
      <h4 class="font-bold text-slate-800 mb-1">Payout account <span class="text-xs font-normal text-slate-400">(admins only — never shown to customers)</span></h4>
      ${payoutHtml}
    </div>
    <div class="grid md:grid-cols-2 gap-6">
      <div>
        <h4 class="font-bold text-slate-800 mb-2">Personal</h4>
        ${infoRow('CNIC', u.cnic)}${infoRow('CNIC expiry', u.cnic_expiry)}
        ${u.role === 'rider' ? infoRow('Residential address', u.residential_address) + infoRow('Emergency contact', u.emergency_contact) : ''}
        ${infoRow('Submitted', u.submitted_at ? new Date(u.submitted_at).toLocaleString() : null)}
        ${infoRow('Last reviewed', u.reviewed_at ? new Date(u.reviewed_at).toLocaleString() : null)}
      </div>
      <div>
        <h4 class="font-bold text-slate-800 mb-2">${u.role === 'rider' ? 'Vehicle' : 'Store'}</h4>
        ${u.role === 'rider'
          ? infoRow('Type', r.vehicle_type) + infoRow('Registration', r.vehicle_registration) + infoRow('Model', r.vehicle_model)
            + infoRow('Licence no.', r.licence_number) + infoRow('Licence expiry', r.licence_expiry)
          : infoRow('Store', v.store_name) + infoRow('Category', v.category) + infoRow('Address', v.address)
            + infoRow('Map location', v.latitude != null ? `${v.latitude}, ${v.longitude}` : null) + infoRow('Business contact', v.business_contact)}
      </div>
    </div>
    <div class="grid sm:grid-cols-2 gap-4">
      ${docCard('CNIC front', front)}${docCard('CNIC back', back)}
      ${u.role === 'rider' ? docCard('Vehicle registration document', vehicleDoc) + docCard('Driving licence', licenceDoc) : docCard('Business registration document', businessDoc)}
      ${u.role === 'vendor' ? docCard('Store logo', v.logo_url) : ''}
    </div>
    <div>
      <h4 class="font-bold text-slate-800 mb-2">Verification history</h4>
      ${history.length
        ? `<ul class="space-y-1 text-xs">${history.map(h => `<li class="flex justify-between gap-3 border-b border-slate-50 py-1"><span><b>${escapeHtml(h.action)}</b>${h.reason ? ' — ' + escapeHtml(h.reason) : ''}${h.actor ? ' <span class="text-slate-400">by ' + escapeHtml(h.actor) + '</span>' : ''}</span><span class="text-slate-400 whitespace-nowrap">${new Date(h.created_at).toLocaleString()}</span></li>`).join('')}</ul>`
        : '<p class="text-xs text-slate-400">No history yet.</p>'}
    </div>`;
}

async function reviewDocument(docType, approve) {
  const reason = document.getElementById('arReason').value.trim();
  if (!approve && !reason) { alert('Write the rejection reason in the box below first.'); return; }
  const { data, error } = await supabase.rpc('admin_review_document', {
    p_user_id: reviewTargetId, p_doc_type: docType, p_approve: approve, p_reason: reason || null,
  });
  if (error || !data || data.success !== true) { alert((data && data.message) || (error && error.message) || 'Not saved.'); return; }
  openAccountReview(reviewTargetId);
}

async function allowReplacement(docType) {
  if (!confirm('Allow this user to upload a new document for 48 hours (lost / damaged / legally replaced)?')) return;
  const { data, error } = await supabase.rpc('admin_allow_document_replacement', { p_user_id: reviewTargetId, p_doc_type: docType, p_hours: 48 });
  if (error || !data || data.success !== true) { alert((data && data.message) || (error && error.message) || 'Not saved.'); return; }
  openAccountReview(reviewTargetId);
}

async function reviewPayout(approve) {
  const reason = document.getElementById('arReason').value.trim();
  if (!approve && !reason) { alert('Write the rejection reason in the box below first.'); return; }
  const { data, error } = await supabase.rpc('admin_review_payout_account', { p_user_id: reviewTargetId, p_approve: approve, p_reason: reason || null });
  if (error || !data || data.success !== true) { alert((data && data.message) || (error && error.message) || 'Not saved.'); return; }
  openAccountReview(reviewTargetId);
}

// Order-wise COD reconciliation (admin_cod_ledger).
async function showCodLedger() {
  const { data, error } = await supabase.rpc('admin_cod_ledger', { p_from: null, p_to: null });
  if (error || !data || data.success !== true) {
    alert((data && data.message) || (error && error.message) || 'Run migrations/verification_documents_and_settlement_migration.sql first.');
    return;
  }
  const rows = data.orders || [];
  const fmt = n => 'PKR ' + Math.round(parseFloat(n) || 0).toLocaleString();
  const sum = k => rows.reduce((s, r) => s + (parseFloat(r[k]) || 0), 0);
  let el = document.getElementById('codLedgerModal');
  if (!el) {
    el = document.createElement('div');
    el.id = 'codLedgerModal';
    el.className = 'fixed inset-0 z-50 bg-slate-900/60 flex items-start justify-center overflow-y-auto p-4';
    document.body.appendChild(el);
  }
  el.classList.remove('hidden');
  el.innerHTML = `<div class="bg-white rounded-2xl shadow-xl w-full max-w-5xl my-8">
    <div class="flex items-center justify-between px-6 py-4 border-b border-slate-100">
      <h3 class="font-bold text-slate-900">COD ledger — delivered cash orders</h3>
      <button onclick="document.getElementById('codLedgerModal').classList.add('hidden')" class="text-slate-400 text-xl" aria-label="Close">&times;</button>
    </div>
    <div class="p-6 text-sm space-y-4">
      <div class="grid grid-cols-2 md:grid-cols-5 gap-3">
        ${[['COD collected', sum('cod_collected')], ['Vendor payable', sum('vendor_payable')], ['Rider earnings (90%)', sum('rider_earning')],
           ['Company commission (10%)', sum('company_commission')], ['Riders owe company', sum('rider_owes_company')]]
          .map(([l, v]) => `<div class="p-3 rounded-xl bg-slate-50"><p class="text-[11px] font-bold uppercase text-slate-500">${l}</p><p class="font-bold">${fmt(v)}</p></div>`).join('')}
      </div>
      <p class="text-xs text-slate-500">Rider owes company = COD collected − rider earning. Settle it with "Record cash" in Riders → COD; vendor amounts are paid from Finance → Vendor payables.</p>
      <div class="overflow-x-auto"><table class="w-full text-xs">
        <thead><tr class="text-left text-slate-500 border-b">${['Order', 'Delivered', 'Rider', 'Collected', 'Vendor payable', 'Delivery', 'Rider earning', 'Commission', 'Service fee', 'Discount', 'Rider owes']
          .map(h => `<th class="py-2 px-2">${h}</th>`).join('')}</tr></thead>
        <tbody>${rows.slice(0, 500).map(r => `<tr class="border-b border-slate-50">
          <td class="py-1.5 px-2 font-semibold">#${escapeHtml(r.order_id)}</td>
          <td class="py-1.5 px-2">${escapeHtml((r.delivered_at || '').slice(0, 10))}</td>
          <td class="py-1.5 px-2">#${escapeHtml(r.rider_id)}</td>
          <td class="py-1.5 px-2">${fmt(r.cod_collected)}</td><td class="py-1.5 px-2">${fmt(r.vendor_payable)}</td>
          <td class="py-1.5 px-2">${fmt(r.delivery_charge)}</td><td class="py-1.5 px-2">${fmt(r.rider_earning)}</td>
          <td class="py-1.5 px-2">${fmt(r.company_commission)}</td><td class="py-1.5 px-2">${fmt(r.service_fee)}</td>
          <td class="py-1.5 px-2">${fmt(r.coupon_discount)}</td><td class="py-1.5 px-2 font-bold">${fmt(r.rider_owes_company)}</td></tr>`).join('')
          || '<tr><td colspan="11" class="py-3 px-2 text-slate-400">No delivered cash orders yet.</td></tr>'}</tbody>
      </table></div>
    </div></div>`;
}

function closeAccountReview() {
  const m = document.getElementById('accountReviewModal');
  if (m) m.classList.add('hidden');
  reviewTargetId = null;
}

async function submitAccountReview(approve) {
  if (!reviewTargetId) return;
  const reason = document.getElementById('arReason').value.trim();
  if (!approve && !reason) {
    alert('Please enter a rejection reason so the user knows what to fix.');
    return;
  }
  if (!confirm(approve ? 'Approve this account?' : 'Reject this application?')) return;
  try {
    const { data, error } = await supabase.rpc('admin_review_account', {
      p_user_id: reviewTargetId, p_approve: approve, p_reason: reason || null,
    });
    if (error) throw error;
    if (!data || data.success !== true) throw new Error((data && data.message) || 'Review was not applied.');
    closeAccountReview();
    await refreshData();
  } catch (err) {
    alert(`Action failed: ${err.message}`);
  }
}

// ==============================================================================
// Company finance (revenue, expenses, payables, profit) — real records only.
// Rules mirror the app: commission on the delivery fee only (stored on the
// order when the server calculated it), vendor payable = vendor_orders.sub_total,
// company revenue = commission + service fee, coupon discounts are absorbed
// by Tez Rider (vendors still receive the full sub_total).
// ==============================================================================
let finExpenses = [];
let finVendorPayouts = [];
let finVendorOrders = [];
let finErrands = [];
let finTablesMissing = false;

const finFmt = v => `Rs. ${Math.round(v || 0).toLocaleString()}`;
const finNum = v => parseFloat(v) || 0;

async function loadFinanceData() {
  finTablesMissing = false;
  const [exp, vp, vo, er] = await Promise.all([
    supabase.from('company_expenses').select('*').order('expense_date', { ascending: false }),
    supabase.from('vendor_payouts').select('*').order('created_at', { ascending: false }),
    supabase.from('vendor_orders').select('*'),
    supabase.from('personal_errands').select('*'),
  ]);
  if (exp.error || vp.error) finTablesMissing = true;
  finExpenses = exp.data || [];
  finVendorPayouts = vp.data || [];
  finVendorOrders = vo.data || [];
  finErrands = er.data || [];
  await loadSettlementData(); // rider cash handed over (COD settlements)
}

function finInRange(dateStr) {
  const from = document.getElementById('finFrom')?.value;
  const to = document.getElementById('finTo')?.value;
  if (!from && !to) return true;
  const d = (dateStr || '').slice(0, 10);
  if (!d) return false;
  if (from && d < from) return false;
  if (to && d > to) return false;
  return true;
}

// One delivered order -> its money split (null when not eligible).
function orderFinance(o, voByOrder) {
  const status = String(o.order_status || '').toLowerCase();
  const pay = String(o.payment_status || '').toLowerCase();
  if (status !== 'delivered' || pay === 'refunded' || pay === 'failed') return null;
  const amount = finNum(o.amount);
  const fare = finNum(o.fare);
  const delivery = fare > 0 ? fare : finNum(o.delivery_fee);
  const round2 = v => Math.round(v * 100) / 100;
  let rider, company;
  if (String(o.commission_status || '').toLowerCase() === 'calculated' && finNum(o.rider_earning) > 0) {
    rider = finNum(o.rider_earning);
    company = o.company_commission != null ? finNum(o.company_commission) : round2(Math.max(delivery - rider, 0));
  } else {
    const rate = finNum(o.commission_rate_company);
    company = round2(delivery * (rate > 0 ? rate : 10) / 100);
    rider = round2(Math.max(delivery - company, 0));
  }
  const parts = (voByOrder[String(o.id)] || []).filter(v =>
    !['cancelled', 'rejected', 'prescription_rejected'].includes(String(v.status || '').toLowerCase()));
  const vendor = parts.length ? parts.reduce((t, v) => t + finNum(v.sub_total), 0) : finNum(o.subtotal_amount);
  const serviceFee = finNum(o.submission_fee);
  const discount = finNum(o.coupon_discount);
  const companyNet = company + serviceFee - discount;
  const diff = round2(amount - (vendor + rider + company + serviceFee - discount));
  const cod = ['', 'cod', 'cash', 'cash_on_delivery'].includes(String(o.payment_method || 'cod').toLowerCase());
  return { amount, vendor, rider, company, serviceFee, discount, companyNet, diff, cod, parts,
           date: o.delivered_at || o.status_updated_at || o.created_at };
}

async function renderFinance() {
  loadDeliveryPricing();
  await loadFinanceData();

  const voByOrder = {};
  finVendorOrders.forEach(v => { (voByOrder[String(v.order_id)] = voByOrder[String(v.order_id)] || []).push(v); });

  const t = { orders: 0, cod: 0, commission: 0, serviceFees: 0, discounts: 0, rider: 0, vendor: 0, errandCommission: 0, errandRider: 0, mismatched: 0 };
  const allTime = { vendorByVendor: {}, riderCash: 0, riderEarn: 0 };
  const rows = [];

  orders.forEach(o => {
    const f = orderFinance(o, voByOrder);
    if (!f) return;
    // all-time vendor payables & rider settlement base (outstanding is never date-filtered)
    const parts = f.parts.length ? f.parts : (o.vendor_id ? [{ vendor_id: o.vendor_id, sub_total: f.vendor }] : []);
    parts.forEach(p => {
      const k = String(p.vendor_id);
      const e = allTime.vendorByVendor[k] || (allTime.vendorByVendor[k] = { payable: 0, orders: 0 });
      e.payable += finNum(p.sub_total); e.orders += 1;
    });
    if (f.cod) { allTime.riderCash += f.amount; allTime.riderEarn += f.rider; }

    if (!finInRange(f.date)) return;
    t.orders++;
    if (f.cod) t.cod += f.amount;
    t.commission += f.company; t.serviceFees += f.serviceFee; t.discounts += f.discount;
    t.rider += f.rider; t.vendor += f.vendor;
    if (Math.abs(f.diff) >= 1) t.mismatched++;
    rows.push({ o, f });
  });

  finErrands.forEach(e => {
    if (String(e.status || '').toUpperCase() !== 'COMPLETED') return;
    if (!finInRange(e.completed_at || e.created_at)) return;
    t.errandCommission += finNum(e.company_commission);
    t.errandRider += finNum(e.rider_earning);
  });

  const expenses = finExpenses.filter(x => finInRange(x.expense_date));
  const recordedExpenses = expenses.reduce((s, x) => s + finNum(x.amount), 0);
  const revenue = t.commission + t.serviceFees + t.errandCommission;
  const totalCosts = recordedExpenses + t.discounts;
  const net = revenue - totalCosts;

  const vendorPaid = {};
  finVendorPayouts.forEach(p => { vendorPaid[String(p.vendor_user_id)] = (vendorPaid[String(p.vendor_user_id)] || 0) + finNum(p.amount); });
  const vendorPayableAll = Object.values(allTime.vendorByVendor).reduce((s, v) => s + v.payable, 0);
  const vendorPaidAll = Object.values(vendorPaid).reduce((s, v) => s + v, 0);
  const riderSettledAll = Object.values(codSettledByRider).reduce((s, v) => s + v, 0);
  const riderOutstanding = Math.max(allTime.riderCash - allTime.riderEarn - riderSettledAll, 0);

  // notices
  const notice = document.getElementById('finNotice');
  const msgs = [];
  if (finTablesMissing) msgs.push('Expense / vendor-payout tables are not set up yet — run migrations/company_finance_migration.sql.');
  if (!finTablesMissing && expenses.length === 0) msgs.push('No operating expenses recorded for this period, so net profit only subtracts coupon discounts. Record expenses for a true profit figure.');
  if (t.mismatched > 0) msgs.push(`${t.mismatched} order(s) do not reconcile exactly (see "Check" column) — review those orders.`);
  notice.className = msgs.length ? 'p-3 rounded-xl text-xs bg-amber-50 border border-amber-200 text-amber-800' : 'hidden';
  notice.innerHTML = msgs.map(escapeHtml).join('<br>');

  const card = (label, value, cls = 'text-slate-900', sub = '') => `
    <div class="bg-white p-5 rounded-2xl border border-slate-200 shadow-sm">
      <p class="text-[11px] font-bold uppercase tracking-wider text-slate-500">${label}</p>
      <p class="text-xl font-bold mt-1 ${cls}">${value}</p>${sub ? `<p class="text-[11px] text-slate-400 mt-1">${sub}</p>` : ''}
    </div>`;
  document.getElementById('finCards').innerHTML = [
    card('Eligible orders', t.orders, 'text-slate-900', 'Delivered, not refunded'),
    card('COD collected', finFmt(t.cod), 'text-slate-900', 'Customer cash — not income'),
    card('Company revenue', finFmt(revenue), 'text-emerald-700', 'Commission + service fees'),
    card('Net profit / loss', finFmt(net), net >= 0 ? 'text-emerald-700' : 'text-rose-700', 'Revenue − expenses'),
    card('Company commission', finFmt(t.commission + t.errandCommission), 'text-indigo-700'),
    card('Rider earnings', finFmt(t.rider + t.errandRider), 'text-slate-900'),
    card('Vendor payable', finFmt(t.vendor), 'text-slate-900', 'This period'),
    card('Recorded expenses', finFmt(totalCosts), 'text-rose-700', 'Incl. coupon discounts'),
    card('Outstanding from riders', finFmt(riderOutstanding), 'text-rose-700', 'All time'),
    card('Outstanding to vendors', finFmt(Math.max(vendorPayableAll - vendorPaidAll, 0)), 'text-rose-700', 'All time'),
  ].join('');

  const line = (label, value, strong = false, cls = '') =>
    `<tr class="border-b border-slate-50"><td class="py-2 ${strong ? 'font-bold' : ''}">${label}</td><td class="py-2 text-right ${strong ? 'font-bold' : ''} ${cls}">${value}</td></tr>`;
  const byCat = {};
  expenses.forEach(x => { byCat[x.category] = (byCat[x.category] || 0) + finNum(x.amount); });
  const catName = { rider_incentive: 'Rider incentives / bonuses', promotion: 'Promotion campaigns', marketing: 'Marketing', operations: 'Operations', salaries: 'Salaries', other: 'Other' };
  document.getElementById('finPnl').innerHTML =
    line('Delivery commission (orders)', finFmt(t.commission)) +
    line('Service / submission fees', finFmt(t.serviceFees)) +
    line('Personal errand commission', finFmt(t.errandCommission)) +
    line('Total revenue', finFmt(revenue), true, 'text-emerald-700') +
    line('Coupon discounts (absorbed by Tez Rider)', `− ${finFmt(t.discounts)}`) +
    Object.entries(byCat).map(([k, v]) => line(catName[k] || k, `− ${finFmt(v)}`)).join('') +
    line('Total expenses', `− ${finFmt(totalCosts)}`, true, 'text-rose-700') +
    line('Net profit / loss', finFmt(net), true, net >= 0 ? 'text-emerald-700' : 'text-rose-700');

  document.getElementById('finExpenses').innerHTML = expenses.length
    ? expenses.map(x => `<tr class="border-b border-slate-50"><td class="py-1.5">${escapeHtml(x.expense_date)}</td>
        <td class="py-1.5">${escapeHtml(catName[x.category] || x.category)}</td>
        <td class="py-1.5">${escapeHtml(x.description)}${x.reference ? ` <span class="text-slate-400">(${escapeHtml(x.reference)})</span>` : ''}</td>
        <td class="py-1.5 text-right font-semibold">${finFmt(x.amount)}</td></tr>`).join('')
    : '<tr><td class="py-2 text-slate-400">No expenses recorded for this period.</td></tr>';

  const vendorIds = Object.keys(allTime.vendorByVendor).sort((a, b) =>
    (allTime.vendorByVendor[b].payable - (vendorPaid[b] || 0)) - (allTime.vendorByVendor[a].payable - (vendorPaid[a] || 0)));
  document.getElementById('finVendors').innerHTML = vendorIds.length ? vendorIds.map(id => {
    const v = allTime.vendorByVendor[id];
    const paid = vendorPaid[id] || 0;
    const out = Math.max(v.payable - paid, 0);
    const u = users.find(x => String(x.id) === id);
    const name = u ? (u.business_name || u.name || u.email) : `Vendor #${id}`;
    return `<tr class="border-b border-slate-50"><td class="py-2 px-3 font-semibold">${escapeHtml(name)}</td>
      <td class="py-2 px-3 text-right">${v.orders}</td><td class="py-2 px-3 text-right">${finFmt(v.payable)}</td>
      <td class="py-2 px-3 text-right text-emerald-700">${finFmt(paid)}</td>
      <td class="py-2 px-3 text-right font-bold text-rose-700">${finFmt(out)}</td>
      <td class="py-2 px-3 text-right"><button onclick="recordVendorPayout('${id}', ${out})" class="px-2.5 py-1 text-xs font-semibold rounded-lg bg-emerald-600 text-white">Record payment</button></td></tr>`;
  }).join('') : '<tr><td colspan="6" class="py-3 px-3 text-xs text-slate-400">No delivered vendor orders yet.</td></tr>';

  document.getElementById('finTransactions').innerHTML = rows.length ? rows.slice(0, 200).map(({ o, f }) => `
    <tr class="border-b border-slate-50">
      <td class="py-1.5 px-2 font-semibold">#${escapeHtml(o.id)}</td>
      <td class="py-1.5 px-2">${escapeHtml((f.date || '').slice(0, 10))}</td>
      <td class="py-1.5 px-2 text-right">${finFmt(f.amount)}</td>
      <td class="py-1.5 px-2 text-right">${finFmt(f.vendor)}</td>
      <td class="py-1.5 px-2 text-right">${finFmt(f.rider)}</td>
      <td class="py-1.5 px-2 text-right">${finFmt(f.company)}</td>
      <td class="py-1.5 px-2 text-right">${finFmt(f.serviceFee)}</td>
      <td class="py-1.5 px-2 text-right">${f.discount ? '− ' + finFmt(f.discount) : '—'}</td>
      <td class="py-1.5 px-2 text-right font-semibold ${f.companyNet >= 0 ? 'text-emerald-700' : 'text-rose-700'}">${finFmt(f.companyNet)}</td>
      <td class="py-1.5 px-2">${Math.abs(f.diff) < 1 ? '<span class="text-emerald-600">✓</span>' : `<span class="text-amber-600" title="Customer paid minus all parts">${finFmt(f.diff)} off</span>`}</td>
    </tr>`).join('') : '<tr><td colspan="10" class="py-3 px-2 text-slate-400">No delivered orders in this period.</td></tr>';
}

// Delivery pricing (app_settings via get_delivery_pricing / admin_update_delivery_pricing)
async function loadDeliveryPricing() {
  const status = document.getElementById('dpStatus');
  if (!status) return;
  const { data, error } = await supabase.rpc('get_delivery_pricing');
  if (error || !data || data.rate_per_km == null) {
    status.textContent = 'Not configured — run migrations/delivery_pricing_and_split_migration.sql';
    status.className = 'text-xs text-amber-700';
    return;
  }
  document.getElementById('dpRate').value = data.rate_per_km;
  document.getElementById('dpBase').value = data.base_fare ?? 0;
  document.getElementById('dpMin').value = data.minimum_fare ?? 0;
  document.getElementById('dpExpress').value = data.express_surcharge ?? 0;
  status.textContent = 'Live rates';
  status.className = 'text-xs text-emerald-700';
}

async function saveDeliveryPricing() {
  const num = id => parseFloat(document.getElementById(id).value);
  const rate = num('dpRate');
  if (!Number.isFinite(rate) || rate <= 0) { alert('Enter a rate per km greater than zero.'); return; }
  const vals = { base: num('dpBase') || 0, min: num('dpMin') || 0, express: num('dpExpress') || 0 };
  if (vals.base < 0 || vals.min < 0 || vals.express < 0) { alert('Fees cannot be negative.'); return; }
  if (!confirm(`Apply PKR ${rate}/km (base ${vals.base}, minimum ${vals.min}, express ${vals.express}) to all NEW orders?`)) return;
  const { data, error } = await supabase.rpc('admin_update_delivery_pricing', {
    p_base_fare: vals.base, p_rate_per_km: rate, p_minimum_fare: vals.min, p_express_surcharge: vals.express,
  });
  if (error || (data && data.success === false)) { alert(`Could not save: ${error ? error.message : data.message}`); return; }
  loadDeliveryPricing();
}

async function addCompanyExpense() {
  const amount = parseFloat(document.getElementById('expAmount').value);
  const description = document.getElementById('expDescription').value.trim();
  if (!Number.isFinite(amount) || amount <= 0) { alert('Enter an amount greater than zero.'); return; }
  if (description.length < 3) { alert('Enter a short description of the expense.'); return; }
  const row = {
    category: document.getElementById('expCategory').value,
    amount,
    expense_date: document.getElementById('expDate').value || new Date().toISOString().slice(0, 10),
    description,
    reference: document.getElementById('expReference').value.trim() || null,
  };
  const { error } = await supabase.from('company_expenses').insert(row);
  if (error) { alert(`Could not record expense: ${error.message}`); return; }
  ['expAmount', 'expDescription', 'expReference', 'expDate'].forEach(id => { document.getElementById(id).value = ''; });
  renderFinance();
}

async function recordVendorPayout(vendorId, outstanding) {
  const raw = prompt(`Amount paid to this vendor (PKR). Outstanding: ${Math.round(outstanding)}`, Math.round(outstanding));
  if (raw === null) return;
  const amount = parseFloat(raw);
  if (!Number.isFinite(amount) || amount <= 0) { alert('Enter an amount greater than zero.'); return; }
  const method = (prompt('Method (bank / jazzcash / easypaisa / cash)', 'bank') || 'bank').trim().toLowerCase();
  const reference = prompt('Reference / transaction id (optional)', '') || null;
  const { error } = await supabase.from('vendor_payouts').insert({
    vendor_user_id: parseInt(vendorId), amount, method, reference,
  });
  if (error) { alert(`Could not record payment: ${error.message}`); return; }
  renderFinance();
}
