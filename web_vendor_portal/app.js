// ==============================================================================
// Tez Rider Web-based Vendor Portal
// Kitchen & Menu Operations Dashboard
// ==============================================================================

const SUPABASE_URL = 'https://arrqsvejrfdbacfwtpcc.supabase.co';
const SUPABASE_ANON_KEY = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImFycnFzdmVqcmZkYmFjZnd0cGNjIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzcxMTczODksImV4cCI6MjA5MjY5MzM4OX0.3_0AHeKg5pM8dA9HK6f3merIrfi7SknKRaQ8kByQe7U';

const supabase = window.supabase.createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
  auth: { persistSession: true, autoRefreshToken: true }
});

let currentVendor = null;
let currentTab = 'orders';
let vendorOrders = [];
let vendorProducts = [];
let vendorAddons = [];
let audioChime = null;

// Initialize on Load
window.addEventListener('DOMContentLoaded', async () => {
  initAudio();
  const { data: { session } } = await supabase.auth.getSession();
  if (session && session.user) {
    await verifyAndLoadVendor(session.user);
  } else {
    showAuth();
  }

  setupEventListeners();
});

function initAudio() {
  try {
    const ctx = new (window.AudioContext || window.webkitAudioContext)();
    audioChime = () => {
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = 'sine';
      osc.frequency.setValueAtTime(587.33, ctx.currentTime); // D5
      osc.frequency.setValueAtTime(880, ctx.currentTime + 0.1); // A5
      gain.gain.setValueAtTime(0.2, ctx.currentTime);
      gain.gain.exponentialRampToValueAtTime(0.01, ctx.currentTime + 0.4);
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start();
      osc.stop(ctx.currentTime + 0.4);
    };
  } catch (_) {}
}

function playNewOrderSound() {
  if (audioChime) {
    try { audioChime(); } catch (_) {}
  }
}

function setupEventListeners() {
  const loginForm = document.getElementById('loginForm');
  loginForm.addEventListener('submit', async (e) => {
    e.preventDefault();
    const email = document.getElementById('loginEmail').value.trim();
    const password = document.getElementById('loginPassword').value;
    const submitBtn = document.getElementById('loginSubmitBtn');

    submitBtn.disabled = true;
    submitBtn.innerHTML = '<i class="fa-solid fa-spinner fa-spin"></i> Authenticating...';

    try {
      const { data, error } = await supabase.auth.signInWithPassword({ email, password });
      if (error) throw error;
      await verifyAndLoadVendor(data.user);
    } catch (err) {
      alert(err.message || 'Login failed.');
    } finally {
      submitBtn.disabled = false;
      submitBtn.innerHTML = '<span>Sign In to Vendor Portal</span><i class="fa-solid fa-arrow-right text-sm"></i>';
    }
  });

  const productForm = document.getElementById('productForm');
  productForm.addEventListener('submit', handleProductFormSubmit);
}

async function verifyAndLoadVendor(authUser) {
  try {
    const { data: profile, error } = await supabase
      .from('users')
      .select('*')
      .eq('email', authUser.email)
      .maybeSingle();

    if (error || !profile || profile.role !== 'vendor') {
      await supabase.auth.signOut();
      alert('Access Denied: This portal requires a Vendor / Merchant account.');
      showAuth();
      return;
    }

    currentVendor = profile;

    // Check Verification Status
    if (profile.verification_status === 'pending') {
      showStatusNotice('pending', 'Your vendor application is currently under review by the platform administrator. You will be notified once approved.');
      return;
    }

    if (profile.verification_status === 'rejected') {
      showStatusNotice('rejected', 'Your vendor application was not approved.', profile.rejection_reason);
      return;
    }

    // Approved: Open full vendor portal
    showApp();
    document.getElementById('storeBrandName').innerText = profile.business_name || profile.name;
    document.getElementById('vendorUserEmail').innerText = profile.email;
    updateStoreOpenUI(profile.is_store_open !== false);

    await refreshVendorData();
    setupVendorRealtime();
  } catch (err) {
    console.error('Vendor verification error:', err);
    showAuth();
  }
}

function showAuth() {
  document.getElementById('authSection').classList.remove('hidden');
  document.getElementById('statusNoticeSection').classList.add('hidden');
  document.getElementById('appSection').classList.add('hidden');
}

function showStatusNotice(status, description, reason = null) {
  document.getElementById('authSection').classList.add('hidden');
  document.getElementById('appSection').classList.add('hidden');
  const noticeSection = document.getElementById('statusNoticeSection');
  noticeSection.classList.remove('hidden');

  const iconWrapper = document.getElementById('statusIconWrapper');
  const titleEl = document.getElementById('statusTitle');
  const descEl = document.getElementById('statusDescription');
  const reasonBox = document.getElementById('rejectionReasonBox');
  const reapplyBtn = document.getElementById('reapplyBtn');

  descEl.innerText = description;

  if (status === 'pending') {
    iconWrapper.className = 'w-16 h-16 mx-auto rounded-full flex items-center justify-center text-3xl bg-amber-100 text-amber-600';
    iconWrapper.innerHTML = '<i class="fa-solid fa-hourglass-half"></i>';
    titleEl.innerText = 'Application Pending Review';
    reasonBox.classList.add('hidden');
    reapplyBtn.classList.add('hidden');
  } else {
    iconWrapper.className = 'w-16 h-16 mx-auto rounded-full flex items-center justify-center text-3xl bg-rose-100 text-rose-600';
    iconWrapper.innerHTML = '<i class="fa-solid fa-circle-xmark"></i>';
    titleEl.innerText = 'Application Rejected';
    if (reason) {
      document.getElementById('rejectionReasonText').innerText = reason;
      reasonBox.classList.remove('hidden');
    }
    reapplyBtn.classList.remove('hidden');
  }
}

function showApp() {
  document.getElementById('authSection').classList.add('hidden');
  document.getElementById('statusNoticeSection').classList.add('hidden');
  document.getElementById('appSection').classList.remove('hidden');
  playTabEntrance(document.querySelector('.tab-content:not(.hidden)'));
}

async function logoutVendor() {
  await supabase.auth.signOut();
  currentVendor = null;
  showAuth();
}

// --- Data Refresh & Realtime ---
async function refreshVendorData() {
  if (!currentVendor) return;

  try {
    // Orders are read through vendor_orders so multi-store orders and orders
    // without orders.vendor_id still appear. Falls back to the old query.
    const ordersPromise = supabase
      .from('vendor_orders')
      .select('id, status, sub_total, rejection_reason, created_at, orders!vendor_orders_order_id_fkey(*)')
      .eq('vendor_id', currentVendor.id)
      .order('created_at', { ascending: false });

    const [ordersRes, prodsRes] = await Promise.all([
      ordersPromise,
      supabase.from('products').select('*').eq('vendor_id', currentVendor.id).or('is_deleted.is.null,is_deleted.eq.false').order('created_at', { ascending: false })
    ]);

    if (ordersRes.data && !ordersRes.error) {
      const seen = new Set();
      vendorOrders = ordersRes.data
        .filter(r => r.orders && !seen.has(r.orders.id) && seen.add(r.orders.id))
        .map(r => ({
          ...r.orders,
          vendor_part_status: (r.status || 'pending').toLowerCase(),
          vendor_sub_total: r.sub_total,
          vendor_rejection_reason: r.rejection_reason,
        }));
    } else {
      const legacy = await supabase.from('orders').select('*').eq('vendor_id', currentVendor.id).order('created_at', { ascending: false });
      if (legacy.data) vendorOrders = legacy.data;
    }
    if (prodsRes.data) vendorProducts = prodsRes.data;

    renderOrdersKanban();
    renderMenuTable();
    renderVendorAnalytics();
  } catch (err) {
    console.error('Vendor data refresh error:', err);
  }
}

function setupVendorRealtime() {
  supabase
    .channel('vendor_orders_channel')
    .on('postgres_changes', {
      event: 'INSERT',
      schema: 'public',
      table: 'vendor_orders',
      filter: `vendor_id=eq.${currentVendor.id}`
    }, () => {
      playNewOrderSound();
      refreshVendorData();
    })
    .on('postgres_changes', {
      event: 'UPDATE',
      schema: 'public',
      table: 'vendor_orders',
      filter: `vendor_id=eq.${currentVendor.id}`
    }, () => refreshVendorData())
    // Rider stages change only the master order row (RLS limits rows to this vendor).
    .on('postgres_changes', {
      event: 'UPDATE',
      schema: 'public',
      table: 'orders'
    }, () => refreshVendorData())
    .subscribe();
}

// --- Store Open / Closed Toggle ---
function updateStoreOpenUI(isOpen) {
  const label = document.getElementById('storeStatusLabel');
  const btn = document.getElementById('storeToggleBtn');
  const circle = document.getElementById('storeToggleCircle');

  if (isOpen) {
    label.innerText = 'Store Open';
    label.className = 'text-xs font-bold text-emerald-700';
    btn.className = 'w-10 h-5 bg-emerald-500 rounded-full relative transition p-0.5';
    circle.className = 'w-4 h-4 bg-white rounded-full block shadow-sm transform translate-x-5 transition';
  } else {
    label.innerText = 'Store Closed';
    label.className = 'text-xs font-bold text-slate-500';
    btn.className = 'w-10 h-5 bg-slate-300 rounded-full relative transition p-0.5';
    circle.className = 'w-4 h-4 bg-white rounded-full block shadow-sm transform translate-x-0 transition';
  }
}

async function toggleStoreOpenStatus() {
  if (!currentVendor) return;
  const newStatus = !(currentVendor.is_store_open !== false);
  try {
    await supabase.from('users').update({ is_store_open: newStatus }).eq('id', currentVendor.id);
    currentVendor.is_store_open = newStatus;
    updateStoreOpenUI(newStatus);
  } catch (err) {
    alert(`Could not update store status: ${err.message}`);
  }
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
  document.querySelectorAll('.tab-content').forEach(c => {
    c.classList.toggle('hidden', c.id !== `tab-${tabId}`);
  });
  playTabEntrance(document.getElementById(`tab-${tabId}`));

  const titles = {
    orders: 'Live Incoming Orders',
    menu: 'Menu & Product Inventory',
    addons: 'Meal Add-ons & Extras',
    analytics: 'Sales & Performance Reports',
    settings: 'Store Profile & Operating Hours'
  };
  document.getElementById('pageTitle').innerText = titles[tabId] || 'Vendor Portal';
}

// --- Kanban Orders Rendering ---
const STATUS_LABELS = {
  pending: 'Awaiting acceptance',
  placed: 'Awaiting acceptance',
  accepted: 'Accepted',
  confirmed: 'Accepted',
  preparing: 'Preparing',
  ready: 'Ready · other stores',
  ready_for_pickup: 'Ready for pickup',
  waiting_for_rider: 'Finding a rider…',
  rider_assigned: 'Rider on the way to store',
  rider_at_vendor: 'Rider has arrived',
  picked_up: 'Collected by rider',
  on_the_way: 'Collected · on the way',
  delivered: 'Delivered',
  rejected: 'Rejected',
  cancelled: 'Cancelled',
  delivery_exception: 'Delivery issue',
};

/** This store's stage: master status for rider stages, otherwise our own part. */
function vendorStage(o) {
  const master = (o.order_status || 'pending').toLowerCase();
  const part = (o.vendor_part_status || '').toLowerCase();
  if (['delivered', 'cancelled', 'rejected', 'delivery_exception', 'ready_for_pickup', 'waiting_for_rider',
       'rider_assigned', 'rider_at_vendor', 'picked_up', 'on_the_way'].includes(master)) return master;
  if (part === 'cancelled' || part === 'rejected' || part === 'prescription_rejected') return 'rejected';
  if (part === 'ready') return 'ready';
  if (part === 'accepted' || part === 'preparing') return part;
  if (part === 'pending' || part === 'pending_prescription' || part === 'placed') return 'pending';
  if (master === 'placed') return 'pending';
  if (master === 'confirmed') return 'accepted';
  return master;
}

function renderOrdersKanban() {
  const prepList = document.getElementById('prepOrdersList');
  const readyList = document.getElementById('readyOrdersList');
  const completedList = document.getElementById('completedOrdersList');

  const preparing = vendorOrders.filter(o => ['pending', 'accepted', 'preparing'].includes(vendorStage(o)));
  const ready = vendorOrders.filter(o => ['ready', 'ready_for_pickup', 'waiting_for_rider', 'rider_assigned', 'rider_at_vendor'].includes(vendorStage(o)));
  const completed = vendorOrders.filter(o => ['picked_up', 'on_the_way', 'delivered'].includes(vendorStage(o)));

  document.getElementById('prepOrdersCount').innerText = preparing.length;
  document.getElementById('readyOrdersCount').innerText = ready.length;
  document.getElementById('completedOrdersCount').innerText = completed.length;

  document.getElementById('activeOrdersBadge').innerText = preparing.length + ready.length;
  document.getElementById('activeOrdersBadge').classList.toggle('hidden', preparing.length + ready.length === 0);

  prepList.innerHTML = preparing.length === 0
    ? '<p class="text-xs text-slate-400 py-6 text-center">No orders currently preparing.</p>'
    : preparing.map(o => renderOrderCard(o, 'prep')).join('');

  readyList.innerHTML = ready.length === 0
    ? '<p class="text-xs text-slate-400 py-6 text-center">No orders waiting for pickup.</p>'
    : ready.map(o => renderOrderCard(o, 'ready')).join('');

  completedList.innerHTML = completed.length === 0
    ? '<p class="text-xs text-slate-400 py-6 text-center">No completed orders today yet.</p>'
    : completed.slice(0, 10).map(o => renderOrderCard(o, 'completed')).join('');
}

function renderOrderCard(order, stage) {
  const st = vendorStage(order);
  const id = Number(order.id);
  let actions = '';
  if (st === 'pending') {
    actions = `
      <div class="mt-3 pt-2 border-t border-slate-100 flex items-center justify-between gap-2">
        <button onclick="updateOrderStatus(${id}, 'reject')" class="px-2.5 py-1 text-xs font-semibold text-rose-600 hover:bg-rose-50 rounded-lg">Reject</button>
        <button onclick="updateOrderStatus(${id}, 'accept')" class="px-3 py-1.5 text-xs font-bold bg-emerald-600 hover:bg-emerald-700 text-white rounded-xl shadow-sm">Accept Order</button>
      </div>
    `;
  } else if (st === 'accepted') {
    actions = `
      <div class="mt-3 pt-2 border-t border-slate-100 flex items-center justify-between gap-2">
        <button onclick="updateOrderStatus(${id}, 'preparing')" class="px-2.5 py-1 text-xs font-semibold text-indigo-700 hover:bg-indigo-50 rounded-lg">Start Preparing</button>
        <button onclick="updateOrderStatus(${id}, 'ready')" class="px-3 py-1.5 text-xs font-bold bg-indigo-600 hover:bg-indigo-700 text-white rounded-xl shadow-sm">Mark as Ready</button>
      </div>
    `;
  } else if (st === 'preparing') {
    actions = `
      <div class="mt-3 pt-2 border-t border-slate-100 flex items-center justify-end gap-2">
        <button onclick="updateOrderStatus(${id}, 'ready')" class="px-3 py-1.5 text-xs font-bold bg-indigo-600 hover:bg-indigo-700 text-white rounded-xl shadow-sm">Mark as Ready</button>
      </div>
    `;
  } else if (stage === 'ready') {
    const spin = (st === 'waiting_for_rider' || st === 'ready_for_pickup' || st === 'ready');
    actions = `
      <div class="mt-3 pt-2 border-t border-slate-100 text-xs text-indigo-700 font-semibold flex items-center gap-1.5">
        <i class="fa-solid ${spin ? 'fa-spinner fa-spin' : 'fa-motorcycle'} text-xs"></i> ${escapeHtml(STATUS_LABELS[st] || st)}
      </div>
    `;
  } else if (stage === 'completed') {
    actions = `<p class="mt-2 text-[11px] font-semibold text-emerald-700">${escapeHtml(STATUS_LABELS[st] || st)}</p>`;
  }

  return `
    <div class="p-3.5 bg-slate-50 hover:bg-slate-100/80 rounded-xl border border-slate-200 transition">
      <div class="flex items-center justify-between">
        <span class="font-mono font-bold text-slate-900 text-xs">#${id}</span>
        <span class="text-xs font-bold text-slate-700">Rs. ${parseFloat(order.vendor_sub_total ?? order.amount ?? 0).toLocaleString()}</span>
      </div>
      <p class="text-[11px] text-slate-500 mt-0.5 truncate">${escapeHtml(order.delivery_address || 'Customer Delivery')}</p>
      ${actions}
    </div>
  `;
}

function currentDevicePosition() {
  return new Promise((resolve) => {
    if (!navigator.geolocation) return resolve(null);
    navigator.geolocation.getCurrentPosition(
      (pos) => resolve({ lat: pos.coords.latitude, lng: pos.coords.longitude }),
      () => resolve(null),
      { enableHighAccuracy: true, timeout: 10000, maximumAge: 60000 }
    );
  });
}

/** All status changes go through the server-validated workflow RPC. */
async function updateOrderStatus(orderId, action) {
  try {
    let reason = null;
    let pos = null;
    if (action === 'reject') {
      reason = prompt('Reason for rejecting this order (shown to the customer):', 'Item(s) out of stock');
      if (reason === null) return;
    }
    if (action === 'ready') {
      // Lets the store be located by riders even if no store location is saved yet.
      pos = await currentDevicePosition();
    }
    const { data, error } = await supabase.rpc('vendor_update_order_status', {
      p_order_id: orderId,
      p_action: action,
      p_reason: reason,
      p_lat: pos ? pos.lat : null,
      p_lng: pos ? pos.lng : null,
    });
    if (error) throw error;
    if (!data || data.success !== true) {
      alert((data && data.message) || 'The order could not be updated.');
    }
    await refreshVendorData();
  } catch (err) {
    alert(`Could not update order: ${err.message}`);
  }
}

// --- Menu & Products Table ---
function renderMenuTable() {
  const tbody = document.getElementById('menuTableBody');
  if (!tbody) return;

  if (vendorProducts.length === 0) {
    tbody.innerHTML = '<tr><td colspan="4" class="py-8 text-center text-slate-400">No menu products added yet. Click "+ Add New Item".</td></tr>';
    return;
  }

  tbody.innerHTML = vendorProducts.map(p => {
    const isAvail = p.is_available !== false;
    return `
      <tr class="hover:bg-slate-50 transition">
        <td class="py-3 px-4">
          <p class="font-bold text-slate-800">${escapeHtml(p.name)}</p>
          <span class="text-xs text-slate-500 line-clamp-1">${escapeHtml(p.description || '')}</span>
        </td>
        <td class="py-3 px-4 font-semibold text-slate-800 text-xs">Rs. ${parseFloat(p.price || 0).toLocaleString()}</td>
        <td class="py-3 px-4">
          <button onclick="toggleProductAvailability(${p.id}, ${!isAvail})"
                  class="px-2.5 py-0.5 text-xs font-bold rounded-full ${isAvail ? 'bg-emerald-100 text-emerald-800' : 'bg-slate-200 text-slate-600'}">
            ${isAvail ? 'In Stock' : 'Out of Stock'}
          </button>
        </td>
        <td class="py-3 px-4 text-right space-x-2">
          <button onclick="editProduct(${p.id})" class="text-indigo-600 hover:text-indigo-800 text-xs font-semibold">Edit</button>
          <button onclick="softDeleteProduct(${p.id})" class="text-rose-500 hover:text-rose-700 text-xs font-semibold">Delete</button>
        </td>
      </tr>
    `;
  }).join('');
}

async function toggleProductAvailability(productId, newStatus) {
  try {
    await supabase.from('products').update({ is_available: newStatus }).eq('id', productId);
    await refreshVendorData();
  } catch (err) {
    alert(`Failed: ${err.message}`);
  }
}

async function softDeleteProduct(productId) {
  if (!confirm('Are you sure you want to remove this product from your active menu?')) return;
  try {
    await supabase.from('products').update({ is_deleted: true }).eq('id', productId);
    await refreshVendorData();
  } catch (err) {
    alert(`Failed: ${err.message}`);
  }
}

function openAddProductModal() {
  document.getElementById('productModalTitle').innerText = 'Add Menu Item';
  document.getElementById('modalProductId').value = '';
  document.getElementById('modalProductName').value = '';
  document.getElementById('modalProductPrice').value = '';
  document.getElementById('modalProductDesc').value = '';
  document.getElementById('modalProductImage').value = '';
  document.getElementById('productModal').classList.remove('hidden');
}

function editProduct(productId) {
  const p = vendorProducts.find(x => x.id === productId);
  if (!p) return;

  document.getElementById('productModalTitle').innerText = 'Edit Menu Item';
  document.getElementById('modalProductId').value = p.id;
  document.getElementById('modalProductName').value = p.name;
  document.getElementById('modalProductPrice').value = p.price;
  document.getElementById('modalProductDesc').value = p.description || '';
  document.getElementById('modalProductImage').value = p.image_url || '';
  document.getElementById('productModal').classList.remove('hidden');
}

function closeProductModal() {
  document.getElementById('productModal').classList.add('hidden');
}

async function handleProductFormSubmit(e) {
  e.preventDefault();
  const prodId = document.getElementById('modalProductId').value;
  const name = document.getElementById('modalProductName').value.trim();
  const price = parseFloat(document.getElementById('modalProductPrice').value);
  const desc = document.getElementById('modalProductDesc').value.trim();
  const image = document.getElementById('modalProductImage').value.trim();

  try {
    if (prodId) {
      await supabase.from('products').update({
        name, price, description: desc, image_url: image
      }).eq('id', prodId);
    } else {
      await supabase.from('products').insert({
        vendor_id: currentVendor.id,
        name, price, description: desc, image_url: image,
        is_available: true, is_deleted: false
      });
    }

    closeProductModal();
    await refreshVendorData();
  } catch (err) {
    alert(`Failed saving item: ${err.message}`);
  }
}

// --- Analytics ---
function renderVendorAnalytics() {
  const totalSales = vendorOrders
    .filter(o => o.order_status === 'delivered')
    .reduce((sum, o) => sum + (parseFloat(o.vendor_sub_total ?? o.amount) || 0), 0);
  const delivered = vendorOrders.filter(o => o.order_status === 'delivered').length;
  const cancelled = vendorOrders.filter(o => ['cancelled', 'rejected'].includes(o.order_status)).length;

  document.getElementById('statVendorSales').innerText = `Rs. ${totalSales.toLocaleString()}`;
  document.getElementById('statVendorOrders').innerText = delivered;

  const cancelRate = vendorOrders.length > 0 ? ((cancelled / vendorOrders.length) * 100).toFixed(1) : 0;
  document.getElementById('statVendorCancellation').innerText = `${cancelRate}%`;
}

function escapeHtml(text) {
  if (!text) return '';
  return String(text).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
}
