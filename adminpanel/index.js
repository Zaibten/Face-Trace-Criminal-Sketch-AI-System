require('dotenv').config();
const express = require('express');
const path = require('path');
const crypto = require('crypto');
const mongoose = require('mongoose');

const app = express();
const PORT = process.env.PORT || 3000;
const IS_PROD = process.env.NODE_ENV === 'production' || !!process.env.VERCEL;

const ADMIN_USERNAME = process.env.ADMIN_USERNAME || 'admin';
const ADMIN_PASSWORD = process.env.ADMIN_PASSWORD || 'admin123';
const SESSION_SECRET = process.env.SESSION_SECRET || 'change-this-secret-in-env';
const MONGO_URI = process.env.MONGO_URI || 'mongodb://localhost:27017/facetrace';

// ─── Middleware ───────────────────────────────────────────────────────────────
app.use('/assets', express.static(path.join(__dirname, 'assets')));
app.use(express.json());
app.use(express.urlencoded({ extended: true }));

// ─── MongoDB (cached connection → works on serverless + localhost) ────────────
let connPromise = null;
async function connectDB() {
  if (mongoose.connection.readyState === 1) return;
  if (!connPromise) {
    connPromise = mongoose
      .connect(MONGO_URI, { serverSelectionTimeoutMS: 8000, maxPoolSize: 5 })
      .then(() => console.log('✅ MongoDB connected'))
      .catch(err => { connPromise = null; throw err; });
  }
  await connPromise;
}
app.use(async (req, res, next) => {
  try { await connectDB(); next(); }
  catch (err) {
    console.error('❌ MongoDB error:', err.message);
    res.status(500).send('Database connection failed. Check MONGO_URI.');
  }
});

// ─── Schemas ──────────────────────────────────────────────────────────────────
// strict:false keeps any extra fields your mobile app already stores.
// 👉 If your real field / collection names differ, change them here only.
const userSchema = new mongoose.Schema({
  name: String,
  email: String,
  password: String,
  otp: Number,
  otpExpiry: Date,
  isLoginAllowed: { type: Boolean, default: true },   // ← LOGIN CONTROL (true = can log in)
  createdAt: { type: Date, default: Date.now },
}, { strict: false });
const User = mongoose.models.User || mongoose.model('User', userSchema);

const criminalSchema = new mongoose.Schema({
  name: String,
  fatherName: String,
  cnic: String,
  age: Number,
  gender: String,
  crimeType: String,
  crimeScene: String,
  crimeDate: String,
  attributes: String,                                   // e.g. "round face, black hair, beard"
  description: String,
  imageUrl: String,
  isOnline: { type: Boolean, default: true },           // ← CRIMINAL STATUS ON/OFF (used for sketch matching)
  createdAt: { type: Date, default: Date.now },
}, { strict: false });
const Criminal = mongoose.models.Criminal || mongoose.model('Criminal', criminalSchema);

const sketchSchema = new mongoose.Schema({
  userEmail: String,
  imageUrl: String,
  attributes: String,
  matchedCriminal: { type: mongoose.Schema.Types.ObjectId, ref: 'Criminal', default: null },
  createdAt: { type: Date, default: Date.now },
}, { strict: false });
const Sketch = mongoose.models.Sketch || mongoose.model('Sketch', sketchSchema);

const requestSchema = new mongoose.Schema({
  userEmail: String,
  description: String,
  imageUrl: String,
  status: { type: String, enum: ['pending', 'approved', 'rejected'], default: 'pending' },
  adminNote: String,
  createdAt: { type: Date, default: Date.now },
}, { strict: false });
const SketchRequest = mongoose.models.SketchRequest || mongoose.model('SketchRequest', requestSchema);

const quizSchema = new mongoose.Schema({
  BasicQuiz: { type: Boolean, default: false },
  AdvanceQuiz: { type: Boolean, default: null },
  BasicQuizMarks: { type: Number, default: null },
  AdvanceQuizMarks: { type: Number, default: null },
  email: { type: String, required: true },
}, { strict: false });
const Quiz = mongoose.models.Quiz || mongoose.model('Quiz', quizSchema);

// Which boolean fields the admin may flip from the UI
const TOGGLES = {
  user:     { model: User,     fields: ['isLoginAllowed'] },
  criminal: { model: Criminal, fields: ['isOnline'] },
};

// ─── Helpers ──────────────────────────────────────────────────────────────────
const esc = (v) => String(v ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const fmtDate = (d) => d ? new Date(d).toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' }) : '—';
const isId = (id) => mongoose.Types.ObjectId.isValid(id);

// ─── Stateless auth (HMAC-signed cookie → works on Vercel, no in-memory sessions) ──
const sign = (v) => crypto.createHmac('sha256', SESSION_SECRET).update(v).digest('hex');
const safeEq = (a, b) => {
  const A = Buffer.from(String(a)), B = Buffer.from(String(b));
  return A.length === B.length && crypto.timingSafeEqual(A, B);
};
function makeToken() {
  const exp = Date.now() + 1000 * 60 * 60 * 8; // 8 hours
  return `${exp}.${sign(String(exp))}`;
}
function validToken(tok) {
  if (!tok) return false;
  const [exp, sig] = tok.split('.');
  return !!exp && !!sig && Number(exp) > Date.now() && safeEq(sig, sign(exp));
}
function getCookie(req, name) {
  const found = (req.headers.cookie || '').split(';').map(c => c.trim()).find(c => c.startsWith(name + '='));
  return found ? decodeURIComponent(found.slice(name.length + 1)) : null;
}
function requireAuth(req, res, next) {
  if (validToken(getCookie(req, 'sid'))) return next();
  if (req.path.startsWith('/api/')) return res.status(401).json({ ok: false, error: 'Unauthorized' });
  res.redirect('/');
}
const cookieFlags = `Path=/; HttpOnly; SameSite=Lax${IS_PROD ? '; Secure' : ''}`;

// ─── Layout ───────────────────────────────────────────────────────────────────
const CSS = `
*,*::before,*::after{box-sizing:border-box;margin:0;padding:0}
:root{--bg:#0a0b10;--surface:#111219;--surface2:#181a24;--border:rgba(255,255,255,.07);--accent:#7c5cfc;--accent2:#e85d8a;--accent3:#3ecfb0;--text:#e8eaf0;--muted:#6b7280;--danger:#f43f5e;--success:#10b981;--warning:#f59e0b;--sidebar-w:260px;--header-h:64px;--radius:14px;--font-head:'Syne',sans-serif;--font-body:'DM Sans',sans-serif}
html,body{height:100%;font-family:var(--font-body);background:var(--bg);color:var(--text);overflow-x:hidden}
a{text-decoration:none;color:inherit}button{cursor:pointer;font-family:var(--font-body)}
::-webkit-scrollbar{width:5px;height:5px}::-webkit-scrollbar-thumb{background:var(--accent);border-radius:99px}
.layout{display:flex;height:100vh;overflow:hidden}
.sidebar{width:var(--sidebar-w);background:var(--surface);border-right:1px solid var(--border);display:flex;flex-direction:column;flex-shrink:0;overflow-y:auto;transition:transform .3s,width .3s;z-index:100}
.sidebar.collapsed{width:72px}
.sidebar.collapsed .nav-label,.sidebar.collapsed .brand-text,.sidebar.collapsed .nav-section-title{display:none}
.sidebar.collapsed .nav-item{justify-content:center}
.sidebar-brand{display:flex;align-items:center;gap:12px;padding:20px 22px 16px;border-bottom:1px solid var(--border)}
.brand-logo{width:36px;height:36px;border-radius:10px;background:linear-gradient(135deg,var(--accent),var(--accent2));display:flex;align-items:center;justify-content:center;overflow:hidden;flex-shrink:0}
.brand-logo img{width:36px;height:36px;object-fit:contain}
.brand-text{font-family:var(--font-head);font-size:18px;font-weight:800}
.sidebar-nav{flex:1;padding:14px 12px}
.nav-section-title{font-size:10px;font-weight:600;letter-spacing:.12em;color:var(--muted);text-transform:uppercase;padding:12px 10px 6px}
.nav-item{display:flex;align-items:center;gap:12px;padding:10px 12px;border-radius:10px;margin-bottom:2px;font-size:14px;font-weight:500;color:var(--muted);transition:.2s}
.nav-item:hover{background:var(--surface2);color:var(--text)}
.nav-item.active{background:linear-gradient(90deg,rgba(124,92,252,.18),rgba(232,93,138,.08));color:var(--text);border-left:3px solid var(--accent)}
.nav-item i{width:18px;text-align:center;font-size:15px}
.nav-count{margin-left:auto;background:var(--accent2);color:#fff;border-radius:99px;font-size:10px;padding:1px 7px;font-weight:700}
.sidebar-footer{padding:14px 12px;border-top:1px solid var(--border)}
.sidebar-user{display:flex;align-items:center;gap:10px;padding:10px 12px;border-radius:10px;background:var(--surface2)}
.sidebar-user-avatar{width:34px;height:34px;border-radius:50%;background:linear-gradient(135deg,var(--accent),var(--accent2));display:flex;align-items:center;justify-content:center;font-size:13px;font-weight:700}
.sidebar-user .name{font-size:13px;font-weight:600}.sidebar-user .role{font-size:11px;color:var(--muted)}
.main{flex:1;display:flex;flex-direction:column;overflow:hidden;min-width:0}
.header{height:var(--header-h);display:flex;align-items:center;justify-content:space-between;padding:0 28px;background:var(--surface);border-bottom:1px solid var(--border);flex-shrink:0}
.header-left,.header-right{display:flex;align-items:center;gap:12px}
.toggle-btn{background:var(--surface2);border:1px solid var(--border);color:var(--muted);width:36px;height:36px;border-radius:9px;display:flex;align-items:center;justify-content:center}
.toggle-btn:hover{color:var(--text);border-color:var(--accent)}
.breadcrumb{font-size:13px;color:var(--muted)}.breadcrumb span{color:var(--text);font-weight:600}
.logout-btn{display:flex;align-items:center;gap:7px;background:linear-gradient(135deg,var(--danger),#c0392b);color:#fff;border:none;padding:8px 16px;border-radius:9px;font-size:13px;font-weight:600}
.content{flex:1;overflow-y:auto;padding:28px}
.page-title{font-family:var(--font-head);font-size:26px;font-weight:800;margin-bottom:4px}
.page-subtitle{font-size:13px;color:var(--muted);margin-bottom:24px}
.stats-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(190px,1fr));gap:16px;margin-bottom:24px}
.stat-card{background:var(--surface);border:1px solid var(--border);border-radius:var(--radius);padding:20px 22px;position:relative;overflow:hidden;transition:transform .2s}
.stat-card:hover{transform:translateY(-3px)}
.stat-icon{width:40px;height:40px;border-radius:10px;display:flex;align-items:center;justify-content:center;font-size:17px;margin-bottom:12px}
.purple .stat-icon{background:rgba(124,92,252,.15);color:var(--accent)}.pink .stat-icon{background:rgba(232,93,138,.15);color:var(--accent2)}
.teal .stat-icon{background:rgba(62,207,176,.15);color:var(--accent3)}.amber .stat-icon{background:rgba(245,158,11,.15);color:var(--warning)}
.red .stat-icon{background:rgba(244,63,94,.15);color:var(--danger)}
.stat-value{font-family:var(--font-head);font-size:30px;font-weight:800;margin-bottom:2px}
.stat-label{font-size:12px;color:var(--muted);font-weight:500;text-transform:uppercase;letter-spacing:.06em}
.charts-grid{display:grid;grid-template-columns:1fr 1fr;gap:18px;margin-bottom:24px}
@media(max-width:900px){.charts-grid{grid-template-columns:1fr}}
.card{background:var(--surface);border:1px solid var(--border);border-radius:var(--radius);overflow:hidden;margin-bottom:20px}
.card-header{display:flex;align-items:center;justify-content:space-between;padding:16px 22px;border-bottom:1px solid var(--border);gap:10px;flex-wrap:wrap}
.card-title{font-family:var(--font-head);font-size:15px;font-weight:700;display:flex;align-items:center;gap:8px}
.card-title i{color:var(--accent)}
.card-body{padding:22px}.card-body.no-pad{padding:0}
.table-wrap{overflow-x:auto}
table{width:100%;border-collapse:collapse;font-size:13.5px}
thead tr{border-bottom:1px solid var(--border)}
thead th{padding:12px 16px;text-align:left;font-size:11px;font-weight:600;letter-spacing:.08em;text-transform:uppercase;color:var(--muted);white-space:nowrap}
tbody tr{border-bottom:1px solid var(--border);transition:background .15s}tbody tr:last-child{border-bottom:none}tbody tr:hover{background:var(--surface2)}
tbody td{padding:12px 16px;vertical-align:middle}
.empty{padding:40px;text-align:center;color:var(--muted);font-size:14px}
.avatar-cell{display:flex;align-items:center;gap:10px}
.avatar{width:34px;height:34px;border-radius:50%;flex-shrink:0;background:linear-gradient(135deg,var(--accent),var(--accent2));display:flex;align-items:center;justify-content:center;font-size:12px;font-weight:700;overflow:hidden}
.avatar img{width:100%;height:100%;object-fit:cover}
.user-name{font-weight:500}.user-email{font-size:12px;color:var(--muted);margin-top:1px}
.pill{display:inline-flex;align-items:center;gap:5px;padding:3px 10px;border-radius:99px;font-size:11px;font-weight:600}
.pill.green{background:rgba(16,185,129,.15);color:var(--success)}.pill.red{background:rgba(244,63,94,.15);color:var(--danger)}
.pill.purple{background:rgba(124,92,252,.15);color:var(--accent)}.pill.gray{background:rgba(255,255,255,.06);color:var(--muted)}
.pill.amber{background:rgba(245,158,11,.15);color:var(--warning)}
.score-chip{font-family:var(--font-head);font-size:13px;font-weight:700;padding:2px 9px;border-radius:6px;background:rgba(62,207,176,.12);color:var(--accent3)}
.switch{position:relative;display:inline-block;width:44px;height:24px}
.switch input{opacity:0;width:0;height:0}
.slider{position:absolute;inset:0;background:rgba(244,63,94,.35);border-radius:99px;transition:.25s;cursor:pointer}
.slider::before{content:'';position:absolute;height:18px;width:18px;left:3px;top:3px;background:#fff;border-radius:50%;transition:.25s}
.switch input:checked+.slider{background:var(--success)}.switch input:checked+.slider::before{transform:translateX(20px)}
.toggle-wrap{display:flex;align-items:center;gap:10px}.toggle-text{font-size:12px;font-weight:600}
.btn{display:inline-flex;align-items:center;gap:6px;padding:7px 14px;border-radius:8px;font-size:12.5px;font-weight:600;border:1px solid transparent;transition:.2s}
.btn:hover{transform:translateY(-1px)}
.btn-primary{background:linear-gradient(135deg,var(--accent),var(--accent2));color:#fff}
.btn-edit{background:rgba(124,92,252,.12);color:var(--accent);border-color:rgba(124,92,252,.25)}
.btn-ok{background:rgba(16,185,129,.12);color:var(--success);border-color:rgba(16,185,129,.25)}
.btn-del{background:rgba(244,63,94,.1);color:var(--danger);border-color:rgba(244,63,94,.25)}
.btn-ghost{background:var(--surface2);color:var(--muted);border-color:var(--border)}
.actions{display:flex;gap:6px;flex-wrap:wrap;align-items:center}.actions form{display:inline}
.table-toolbar{display:flex;align-items:center;justify-content:space-between;padding:14px 22px;border-bottom:1px solid var(--border);gap:12px;flex-wrap:wrap}
.search-box{display:flex;align-items:center;gap:8px;background:var(--surface2);border:1px solid var(--border);border-radius:9px;padding:7px 14px;min-width:220px}
.search-box i{color:var(--muted);font-size:13px}
.search-box input{background:none;border:none;outline:none;color:var(--text);font-family:var(--font-body);font-size:13px;flex:1}
.filter-select{background:var(--surface2);border:1px solid var(--border);color:var(--text);padding:8px 12px;border-radius:9px;font-size:13px;outline:none}
.table-count{font-size:13px;color:var(--muted)}
.form-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:16px}
.form-group{margin-bottom:0}.form-group.full{grid-column:1/-1}
.form-label{font-size:12px;font-weight:600;color:var(--muted);text-transform:uppercase;letter-spacing:.06em;display:block;margin-bottom:7px}
.form-input,textarea.form-input,select.form-input{width:100%;padding:11px 14px;background:var(--surface2);border:1px solid var(--border);border-radius:10px;color:var(--text);font-family:var(--font-body);font-size:14px;outline:none}
.form-input:focus{border-color:var(--accent);box-shadow:0 0 0 3px rgba(124,92,252,.15)}
textarea.form-input{min-height:80px;resize:vertical}
.thumb{width:44px;height:44px;border-radius:8px;object-fit:cover;background:var(--surface2)}
.muted{color:var(--muted)}.clip{max-width:220px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.prog-list{display:flex;flex-direction:column;gap:16px}
.prog-meta{display:flex;justify-content:space-between;margin-bottom:6px;font-size:13px}.prog-val{color:var(--muted);font-size:12px}
.prog-bar{height:6px;background:var(--surface2);border-radius:99px;overflow:hidden}.prog-fill{height:100%;border-radius:99px}
#toast{position:fixed;bottom:28px;right:28px;z-index:9999;background:var(--surface);border:1px solid var(--border);padding:14px 20px;border-radius:12px;font-size:14px;display:flex;align-items:center;gap:10px;box-shadow:0 8px 32px rgba(0,0,0,.5);transform:translateY(80px);opacity:0;transition:transform .35s cubic-bezier(.34,1.56,.64,1),opacity .3s;pointer-events:none}
#toast.show{transform:translateY(0);opacity:1}#toast i{color:var(--success)}#toast.err i{color:var(--danger)}
.overlay{display:none;position:fixed;inset:0;background:rgba(0,0,0,.5);z-index:99}.overlay.active{display:block}
@media(max-width:768px){.sidebar{position:fixed;left:0;top:0;height:100%;transform:translateX(-100%)}.sidebar.mobile-open{transform:translateX(0)}.content{padding:18px}.header{padding:0 16px}}
@media(max-width:480px){.breadcrumb{display:none}}
@keyframes fadeUp{from{opacity:0;transform:translateY(16px)}to{opacity:1;transform:none}}
.fade-up{animation:fadeUp .4s ease both}
.login-wrap{min-height:100vh;display:flex;align-items:center;justify-content:center;background-image:radial-gradient(ellipse at 20% 50%,rgba(124,92,252,.12),transparent 60%),radial-gradient(ellipse at 80% 20%,rgba(232,93,138,.1),transparent 55%)}
.login-box{width:100%;max-width:420px;padding:0 20px}
.login-card{background:var(--surface);border:1px solid var(--border);border-radius:20px;padding:40px 36px;animation:fadeUp .5s ease both}
.login-title{font-family:var(--font-head);font-size:26px;font-weight:800;margin-bottom:6px}
.login-sub{font-size:13px;color:var(--muted);margin-bottom:26px}
.login-card .form-group{margin-bottom:16px}
.submit-btn{width:100%;padding:13px;background:linear-gradient(135deg,var(--accent),var(--accent2));color:#fff;border:none;border-radius:10px;font-size:15px;font-weight:600;margin-top:6px}
.error-msg{color:var(--danger);font-size:13px;margin-top:12px;text-align:center}
`;

const shell = (title, body) => `<!DOCTYPE html>
<html lang="en"><head>
<meta charset="UTF-8"/><meta name="viewport" content="width=device-width, initial-scale=1.0"/>
<title>${esc(title)} — Face Trace Admin</title>
<link rel="icon" href="/assets/logo.png"/>
<link href="https://fonts.googleapis.com/css2?family=Syne:wght@400;600;700;800&family=DM+Sans:wght@300;400;500;600&display=swap" rel="stylesheet"/>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css"/>
<script src="https://cdn.jsdelivr.net/npm/chart.js@4.4.1/dist/chart.umd.min.js"></script>
<style>${CSS}</style></head>
<body>
${body}
<div id="toast"><i class="fas fa-check-circle"></i><span id="toast-msg"></span></div>
<script>
function showToast(msg, err){const t=document.getElementById('toast');document.getElementById('toast-msg').textContent=msg;t.classList.toggle('err',!!err);t.classList.add('show');setTimeout(()=>t.classList.remove('show'),2800);}
function confirmLogout(e){e.preventDefault();if(confirm('Are you sure you want to logout?'))location.href='/logout';return false;}
const sidebar=document.getElementById('sidebar'),overlay=document.getElementById('overlay'),toggleBtn=document.getElementById('toggleBtn');
if(toggleBtn&&sidebar){toggleBtn.onclick=()=>{if(innerWidth<=768){sidebar.classList.toggle('mobile-open');overlay.classList.toggle('active')}else sidebar.classList.toggle('collapsed')};
overlay.onclick=()=>{sidebar.classList.remove('mobile-open');overlay.classList.remove('active')};}
// live search + filter on any table with id=dataBody
function applyFilters(){const q=(document.getElementById('tableSearch')||{value:''}).value.toLowerCase();
const f=document.getElementById('tableFilter');const fv=f?f.value:'';let n=0;
document.querySelectorAll('#dataBody tr').forEach(tr=>{const ok=tr.textContent.toLowerCase().includes(q)&&(!fv||tr.dataset.status===fv);tr.style.display=ok?'':'none';if(ok)n++;});
const c=document.getElementById('tableCount');if(c)c.textContent=n+' records';}
['tableSearch','tableFilter'].forEach(id=>{const el=document.getElementById(id);if(el)el.addEventListener('input',applyFilters);});
// boolean toggle switches
async function toggleField(type,id,field,el){
  el.disabled=true;
  try{const r=await fetch('/api/toggle/'+type+'/'+id+'/'+field,{method:'POST'});const d=await r.json();
    if(!d.ok)throw new Error(d.error||'Failed');
    const txt=el.closest('.toggle-wrap').querySelector('.toggle-text');
    if(txt){txt.textContent=(el.dataset.on&&d.value)?el.dataset.on:(el.dataset.off&&!d.value)?el.dataset.off:'';txt.style.color=d.value?'var(--success)':'var(--danger)';}
    const tr=el.closest('tr');if(tr)tr.dataset.status=d.value?'on':'off';
    showToast('Updated: '+(d.value?el.dataset.on:el.dataset.off));
  }catch(e){el.checked=!el.checked;showToast(e.message,true);}
  el.disabled=false;
}
document.querySelectorAll('.confirm-form').forEach(f=>f.addEventListener('submit',e=>{if(!confirm(f.dataset.msg||'Are you sure?'))e.preventDefault();}));
</script></body></html>`;

const switchHtml = (type, id, field, value, onText, offText) => `
<div class="toggle-wrap">
  <label class="switch"><input type="checkbox" ${value ? 'checked' : ''} data-on="${onText}" data-off="${offText}"
    onchange="toggleField('${type}','${id}','${field}',this)"/><span class="slider"></span></label>
  <span class="toggle-text" style="color:${value ? 'var(--success)' : 'var(--danger)'}">${value ? onText : offText}</span>
</div>`;

const NAV = [
  ['home', '/home', 'fa-chart-pie', 'Dashboard', 'Main'],
  ['users', '/users', 'fa-users', 'Users', null],
  ['criminals', '/criminals', 'fa-user-secret', 'Criminal Records', 'Records'],
  ['sketches', '/sketches', 'fa-pencil-ruler', 'Saved Sketches', null],
  ['requests', '/requests', 'fa-inbox', 'Sketch Requests', null],
  ['servers', '/servers', 'fa-server', 'System', 'System'],
];

async function layout(title, active, content) {
  const pending = await SketchRequest.countDocuments({ status: 'pending' }).catch(() => 0);
  let nav = '';
  NAV.forEach(([key, href, icon, label, section]) => {
    if (section) nav += `<div class="nav-section-title">${section}</div>`;
    nav += `<a href="${href}" class="nav-item ${active === key ? 'active' : ''}"><i class="fas ${icon}"></i><span class="nav-label">${label}</span>${key === 'requests' && pending ? `<span class="nav-count nav-label">${pending}</span>` : ''}</a>`;
  });
  return shell(title, `
<div class="overlay" id="overlay"></div>
<div class="layout">
  <div class="sidebar" id="sidebar">
    <div class="sidebar-brand"><div class="brand-logo"><img src="/assets/logo.png" alt="" onerror="this.style.display='none'"/></div><div class="brand-text">Face Trace</div></div>
    <nav class="sidebar-nav">${nav}
      <a href="/logout" class="nav-item" onclick="return confirmLogout(event)"><i class="fas fa-sign-out-alt"></i><span class="nav-label">Logout</span></a>
    </nav>
    <div class="sidebar-footer"><div class="sidebar-user"><div class="sidebar-user-avatar">A</div><div><div class="name">Admin</div><div class="role">Super Admin</div></div></div></div>
  </div>
  <div class="main">
    <div class="header">
      <div class="header-left"><button class="toggle-btn" id="toggleBtn"><i class="fas fa-bars"></i></button><div class="breadcrumb">Face Trace &rsaquo; <span>${esc(title)}</span></div></div>
      <div class="header-right"><a href="/logout" class="logout-btn" onclick="return confirmLogout(event)"><i class="fas fa-sign-out-alt"></i> Logout</a></div>
    </div>
    <div class="content">${content}</div>
  </div>
</div>`);
}

const toolbar = (placeholder, count, filterOptions) => `
<div class="table-toolbar">
  <div style="display:flex;gap:10px;flex-wrap:wrap">
    <div class="search-box"><i class="fas fa-search"></i><input id="tableSearch" type="text" placeholder="${placeholder}"/></div>
    ${filterOptions ? `<select id="tableFilter" class="filter-select"><option value="">All</option>${filterOptions}</select>` : ''}
  </div>
  <div class="table-count" id="tableCount">${count} records</div>
</div>`;

const delForm = (action, msg) => `<form class="confirm-form" data-msg="${esc(msg)}" action="${action}" method="POST"><button class="btn btn-del" type="submit"><i class="fas fa-trash-alt"></i> Delete</button></form>`;
const wrap = (f) => (req, res) => Promise.resolve(f(req, res)).catch(err => { console.error(err); res.status(500).send('Server error: ' + esc(err.message)); });

// ─── Auth routes ──────────────────────────────────────────────────────────────
app.get('/', (req, res) => {
  if (validToken(getCookie(req, 'sid'))) return res.redirect('/home');
  const error = req.query.error ? '<p class="error-msg"><i class="fas fa-exclamation-circle"></i> Invalid username or password.</p>' : '';
  res.send(shell('Login', `
<div class="login-wrap"><div class="login-box"><div class="login-card">
  <div style="display:flex;justify-content:center;margin-bottom:20px"><img src="/assets/logo.png" alt="Logo" onerror="this.style.display='none'" style="width:80px;height:80px;object-fit:contain;border-radius:15px"></div>
  <div class="login-title">Welcome back</div><div class="login-sub">Sign in to Face Trace Admin Panel</div>
  <form action="/login" method="POST">
    <div class="form-group"><label class="form-label">Username</label><input class="form-input" type="text" name="username" placeholder="Enter username" required autofocus/></div>
    <div class="form-group"><label class="form-label">Password</label><input class="form-input" type="password" name="password" placeholder="Enter password" required/></div>
    <button class="submit-btn" type="submit">Sign In</button>${error}
  </form>
</div></div></div>`));
});

app.post('/login', (req, res) => {
  const { username = '', password = '' } = req.body;
  if (safeEq(username, ADMIN_USERNAME) && safeEq(password, ADMIN_PASSWORD)) {
    res.setHeader('Set-Cookie', `sid=${makeToken()}; ${cookieFlags}; Max-Age=28800`);
    return res.redirect('/home');
  }
  res.redirect('/?error=1');
});

app.get('/logout', (req, res) => {
  res.setHeader('Set-Cookie', `sid=; ${cookieFlags}; Max-Age=0`);
  res.redirect('/');
});

// ─── Generic toggle API (login access, criminal on/off) ──────────────────────
app.post('/api/toggle/:type/:id/:field', requireAuth, wrap(async (req, res) => {
  const { type, id, field } = req.params;
  const cfg = TOGGLES[type];
  if (!cfg || !cfg.fields.includes(field)) return res.status(400).json({ ok: false, error: 'Field not allowed' });
  if (!isId(id)) return res.status(400).json({ ok: false, error: 'Invalid id' });
  const doc = await cfg.model.findById(id);
  if (!doc) return res.status(404).json({ ok: false, error: 'Not found' });
  const value = !(doc.get(field) !== false); // missing field is treated as true
  await cfg.model.updateOne({ _id: id }, { $set: { [field]: value } });
  res.json({ ok: true, value });
}));

// ─── Dashboard ────────────────────────────────────────────────────────────────
app.get('/home', requireAuth, wrap(async (req, res) => {
  const [totalUsers, blockedUsers, totalCriminals, onlineCriminals, totalSketches, matchedSketches, pendingReq, basicCount, advanceCount] = await Promise.all([
    User.countDocuments(),
    User.countDocuments({ isLoginAllowed: false }),
    Criminal.countDocuments(),
    Criminal.countDocuments({ isOnline: { $ne: false } }),
    Sketch.countDocuments(),
    Sketch.countDocuments({ matchedCriminal: { $ne: null } }),
    SketchRequest.countDocuments({ status: 'pending' }),
    Quiz.countDocuments({ BasicQuiz: true }),
    Quiz.countDocuments({ AdvanceQuiz: true }),
  ]);
  const card = (cls, icon, val, label) => `<div class="stat-card ${cls} fade-up"><div class="stat-icon"><i class="fas ${icon}"></i></div><div class="stat-value">${val}</div><div class="stat-label">${label}</div></div>`;
  const html = await layout('Dashboard', 'home', `
<div class="page-title fade-up">Dashboard</div><div class="page-subtitle fade-up">Welcome back, Admin — live overview of Face Trace.</div>
<div class="stats-grid">
  ${card('purple', 'fa-users', totalUsers, 'Total Users')}
  ${card('red', 'fa-user-lock', blockedUsers, 'Login Blocked')}
  ${card('pink', 'fa-user-secret', totalCriminals, 'Criminal Records')}
  ${card('teal', 'fa-toggle-on', onlineCriminals, 'Criminals ON')}
  ${card('amber', 'fa-pencil-ruler', totalSketches, 'Saved Sketches')}
  ${card('teal', 'fa-bullseye', matchedSketches, 'Matched Sketches')}
  ${card('amber', 'fa-inbox', pendingReq, 'Pending Requests')}
  ${card('purple', 'fa-brain', basicCount + advanceCount, 'Quizzes Done')}
</div>
<div class="charts-grid">
  <div class="card"><div class="card-header"><div class="card-title"><i class="fas fa-chart-bar"></i>Overview</div></div><div class="card-body"><canvas id="barChart" height="220"></canvas></div></div>
  <div class="card"><div class="card-header"><div class="card-title"><i class="fas fa-chart-pie"></i>Criminal Status</div></div><div class="card-body"><canvas id="doughnutChart" height="220"></canvas></div></div>
</div>
<script>
new Chart(document.getElementById('barChart'),{type:'bar',data:{labels:['Users','Blocked','Criminals','Sketches','Matched','Requests'],datasets:[{data:[${totalUsers},${blockedUsers},${totalCriminals},${totalSketches},${matchedSketches},${pendingReq}],backgroundColor:['rgba(124,92,252,.7)','rgba(244,63,94,.7)','rgba(232,93,138,.7)','rgba(245,158,11,.7)','rgba(62,207,176,.7)','rgba(124,92,252,.4)'],borderRadius:8}]},options:{plugins:{legend:{display:false}},scales:{y:{beginAtZero:true,ticks:{color:'#6b7280',precision:0},grid:{color:'rgba(255,255,255,.05)'}},x:{ticks:{color:'#6b7280'},grid:{display:false}}}}});
new Chart(document.getElementById('doughnutChart'),{type:'doughnut',data:{labels:['ON (used in matching)','OFF'],datasets:[{data:[${onlineCriminals},${totalCriminals - onlineCriminals}],backgroundColor:['rgba(16,185,129,.8)','rgba(244,63,94,.6)'],borderColor:'transparent'}]},options:{cutout:'68%',plugins:{legend:{labels:{color:'#6b7280',padding:16}}}}});
</script>`);
  res.send(html);
}));

// ─── Users (with LOGIN ACCESS true/false control) ─────────────────────────────
app.get('/users', requireAuth, wrap(async (req, res) => {
  const users = await User.find().sort({ createdAt: -1 }).lean();
  const rows = users.map((u, i) => {
    const initials = (u.name || 'U').split(' ').map(w => w[0]).join('').slice(0, 2).toUpperCase();
    const allowed = u.isLoginAllowed !== false;
    return `<tr data-status="${allowed ? 'on' : 'off'}">
      <td class="muted">${i + 1}</td>
      <td><div class="avatar-cell"><div class="avatar">${esc(initials)}</div><div><div class="user-name">${esc(u.name || '—')}</div><div class="user-email">${esc(u.email || '—')}</div></div></div></td>
      <td class="muted">${fmtDate(u.createdAt)}</td>
      <td>${switchHtml('user', u._id, 'isLoginAllowed', allowed, 'Allowed', 'Blocked')}</td>
      <td><div class="actions"><a class="btn btn-edit" href="/users/${u._id}/edit"><i class="fas fa-pen"></i> Edit</a>${delForm('/users/' + u._id + '/delete', 'Delete this user? This cannot be undone.')}</div></td></tr>`;
  }).join('');
  res.send(await layout('Users', 'users', `
<div class="page-title fade-up">Users</div><div class="page-subtitle fade-up">Manage registered users and control who can log in.</div>
<div class="card fade-up">
  ${toolbar('Search by name or email…', users.length, '<option value="on">Login allowed</option><option value="off">Login blocked</option>')}
  <div class="table-wrap"><table><thead><tr><th>#</th><th>User</th><th>Joined</th><th>Login Access</th><th>Actions</th></tr></thead>
  <tbody id="dataBody">${rows || ''}</tbody></table>${users.length ? '' : '<div class="empty">No users yet.</div>'}</div>
</div>`));
}));

app.get('/users/:id/edit', requireAuth, wrap(async (req, res) => {
  if (!isId(req.params.id)) return res.redirect('/users');
  const u = await User.findById(req.params.id).lean();
  if (!u) return res.redirect('/users');
  res.send(await layout('Edit User', 'users', `
<div class="page-title">Edit User</div><div class="page-subtitle">${esc(u.email)}</div>
<div class="card"><div class="card-body"><form action="/users/${u._id}/update" method="POST">
  <div class="form-grid">
    <div class="form-group"><label class="form-label">Name</label><input class="form-input" name="name" value="${esc(u.name)}" required/></div>
    <div class="form-group"><label class="form-label">Email</label><input class="form-input" type="email" name="email" value="${esc(u.email)}" required/></div>
    <div class="form-group"><label class="form-label">New Password (leave blank to keep)</label><input class="form-input" name="password" placeholder="••••••••" autocomplete="new-password"/></div>
    <div class="form-group"><label class="form-label">Login Access</label>
      <select class="form-input" name="isLoginAllowed"><option value="true" ${u.isLoginAllowed !== false ? 'selected' : ''}>Allowed (true)</option><option value="false" ${u.isLoginAllowed === false ? 'selected' : ''}>Blocked (false)</option></select></div>
  </div>
  <div class="actions" style="margin-top:20px"><button class="btn btn-primary" type="submit"><i class="fas fa-save"></i> Save</button><a class="btn btn-ghost" href="/users">Cancel</a></div>
</form></div></div>`));
}));

app.post('/users/:id/update', requireAuth, wrap(async (req, res) => {
  if (!isId(req.params.id)) return res.redirect('/users');
  const { name, email, password, isLoginAllowed } = req.body;
  const set = { name, email, isLoginAllowed: isLoginAllowed !== 'false' };
  if (password && password.trim()) set.password = password.trim(); // NOTE: hash here if your app uses bcrypt
  await User.updateOne({ _id: req.params.id }, { $set: set });
  res.redirect('/users');
}));

app.post('/users/:id/delete', requireAuth, wrap(async (req, res) => {
  if (isId(req.params.id)) await User.findByIdAndDelete(req.params.id);
  res.redirect('/users');
}));
// backwards compatible with the old route
app.post('/delete-user/:id', requireAuth, wrap(async (req, res) => {
  if (isId(req.params.id)) await User.findByIdAndDelete(req.params.id);
  res.redirect('/users');
}));

// ─── Criminal records (with ON/OFF status) ────────────────────────────────────
const criminalForm = (c, action, submitLabel) => `
<form action="${action}" method="POST">
  <div class="form-grid">
    <div class="form-group"><label class="form-label">Full Name *</label><input class="form-input" name="name" value="${esc(c.name)}" required/></div>
    <div class="form-group"><label class="form-label">Father Name</label><input class="form-input" name="fatherName" value="${esc(c.fatherName)}"/></div>
    <div class="form-group"><label class="form-label">CNIC / ID</label><input class="form-input" name="cnic" value="${esc(c.cnic)}"/></div>
    <div class="form-group"><label class="form-label">Age</label><input class="form-input" type="number" min="0" name="age" value="${esc(c.age)}"/></div>
    <div class="form-group"><label class="form-label">Gender</label>
      <select class="form-input" name="gender"><option value="">—</option>${['Male', 'Female', 'Other'].map(g => `<option ${c.gender === g ? 'selected' : ''}>${g}</option>`).join('')}</select></div>
    <div class="form-group"><label class="form-label">Crime Type</label><input class="form-input" name="crimeType" value="${esc(c.crimeType)}"/></div>
    <div class="form-group"><label class="form-label">Crime Scene</label><input class="form-input" name="crimeScene" value="${esc(c.crimeScene)}"/></div>
    <div class="form-group"><label class="form-label">Crime Date</label><input class="form-input" type="date" name="crimeDate" value="${esc(c.crimeDate)}"/></div>
    <div class="form-group full"><label class="form-label">Face Attributes (used for sketch matching)</label><input class="form-input" name="attributes" value="${esc(c.attributes)}" placeholder="round face, black hair, beard, thick eyebrows"/></div>
    <div class="form-group full"><label class="form-label">Image URL</label><input class="form-input" name="imageUrl" value="${esc(c.imageUrl)}" placeholder="https://…"/></div>
    <div class="form-group full"><label class="form-label">Description / Notes</label><textarea class="form-input" name="description">${esc(c.description)}</textarea></div>
    <div class="form-group"><label class="form-label">Criminal Status</label>
      <select class="form-input" name="isOnline"><option value="true" ${c.isOnline !== false ? 'selected' : ''}>ON (included in matching)</option><option value="false" ${c.isOnline === false ? 'selected' : ''}>OFF (hidden from matching)</option></select></div>
  </div>
  <div class="actions" style="margin-top:20px"><button class="btn btn-primary" type="submit"><i class="fas fa-save"></i> ${submitLabel}</button><a class="btn btn-ghost" href="/criminals">Cancel</a></div>
</form>`;

const pickCriminal = (b) => ({
  name: b.name, fatherName: b.fatherName, cnic: b.cnic,
  age: b.age ? Number(b.age) : undefined, gender: b.gender,
  crimeType: b.crimeType, crimeScene: b.crimeScene, crimeDate: b.crimeDate,
  attributes: b.attributes, imageUrl: b.imageUrl, description: b.description,
  isOnline: b.isOnline !== 'false',
});

app.get('/criminals', requireAuth, wrap(async (req, res) => {
  const list = await Criminal.find().sort({ createdAt: -1 }).lean();
  const rows = list.map((c, i) => {
    const on = c.isOnline !== false;
    return `<tr data-status="${on ? 'on' : 'off'}">
      <td class="muted">${i + 1}</td>
      <td><div class="avatar-cell"><div class="avatar">${c.imageUrl ? `<img src="${esc(c.imageUrl)}" alt="" onerror="this.remove()"/>` : esc((c.name || 'C')[0].toUpperCase())}</div>
        <div><div class="user-name">${esc(c.name || '—')}</div><div class="user-email">${esc(c.cnic || '—')}</div></div></div></td>
      <td>${c.crimeType ? `<span class="pill purple">${esc(c.crimeType)}</span>` : '—'}</td>
      <td class="clip" title="${esc(c.crimeScene)}">${esc(c.crimeScene || '—')}</td>
      <td class="clip" title="${esc(c.attributes)}">${esc(c.attributes || '—')}</td>
      <td>${switchHtml('criminal', c._id, 'isOnline', on, 'ON', 'OFF')}</td>
      <td><div class="actions"><a class="btn btn-edit" href="/criminals/${c._id}/edit"><i class="fas fa-pen"></i> Edit</a>${delForm('/criminals/' + c._id + '/delete', 'Delete this criminal record?')}</div></td></tr>`;
  }).join('');
  res.send(await layout('Criminal Records', 'criminals', `
<div class="page-title fade-up">Criminal Records</div><div class="page-subtitle fade-up">Add, edit and switch records ON/OFF. Only ON records are used for sketch matching.</div>
<div class="card fade-up">
  <div class="card-header"><div class="card-title"><i class="fas fa-plus-circle"></i>Add Criminal Record</div></div>
  <div class="card-body">${criminalForm({}, '/criminals/add', 'Add Record')}</div>
</div>
<div class="card fade-up">
  ${toolbar('Search name, CNIC, crime…', list.length, '<option value="on">ON</option><option value="off">OFF</option>')}
  <div class="table-wrap"><table><thead><tr><th>#</th><th>Person</th><th>Crime</th><th>Crime Scene</th><th>Attributes</th><th>Status</th><th>Actions</th></tr></thead>
  <tbody id="dataBody">${rows}</tbody></table>${list.length ? '' : '<div class="empty">No criminal records yet.</div>'}</div>
</div>`));
}));

app.post('/criminals/add', requireAuth, wrap(async (req, res) => {
  await Criminal.create(pickCriminal(req.body));
  res.redirect('/criminals');
}));

app.get('/criminals/:id/edit', requireAuth, wrap(async (req, res) => {
  if (!isId(req.params.id)) return res.redirect('/criminals');
  const c = await Criminal.findById(req.params.id).lean();
  if (!c) return res.redirect('/criminals');
  res.send(await layout('Edit Criminal', 'criminals', `
<div class="page-title">Edit Criminal Record</div><div class="page-subtitle">${esc(c.name)}</div>
<div class="card"><div class="card-body">${criminalForm(c, '/criminals/' + c._id + '/update', 'Save Changes')}</div></div>`));
}));

app.post('/criminals/:id/update', requireAuth, wrap(async (req, res) => {
  if (isId(req.params.id)) await Criminal.updateOne({ _id: req.params.id }, { $set: pickCriminal(req.body) });
  res.redirect('/criminals');
}));

app.post('/criminals/:id/delete', requireAuth, wrap(async (req, res) => {
  if (isId(req.params.id)) await Criminal.findByIdAndDelete(req.params.id);
  res.redirect('/criminals');
}));

// ─── Saved sketches ───────────────────────────────────────────────────────────
app.get('/sketches', requireAuth, wrap(async (req, res) => {
  const list = await Sketch.find().sort({ createdAt: -1 }).populate('matchedCriminal').lean();
  const rows = list.map((s, i) => `<tr data-status="${s.matchedCriminal ? 'on' : 'off'}">
    <td class="muted">${i + 1}</td>
    <td>${s.imageUrl ? `<img class="thumb" src="${esc(s.imageUrl)}" alt="" onerror="this.style.visibility='hidden'"/>` : '—'}</td>
    <td>${esc(s.userEmail || '—')}</td>
    <td class="clip" title="${esc(s.attributes)}">${esc(s.attributes || '—')}</td>
    <td>${s.matchedCriminal ? `<span class="pill green"><i class="fas fa-check"></i> ${esc(s.matchedCriminal.name)}</span>` : '<span class="pill gray">No match</span>'}</td>
    <td class="muted">${fmtDate(s.createdAt)}</td>
    <td>${delForm('/sketches/' + s._id + '/delete', 'Delete this sketch?')}</td></tr>`).join('');
  res.send(await layout('Saved Sketches', 'sketches', `
<div class="page-title fade-up">Saved Sketches</div><div class="page-subtitle fade-up">Sketches generated by users and their matched criminal records.</div>
<div class="card fade-up">
  ${toolbar('Search by user or attributes…', list.length, '<option value="on">Matched</option><option value="off">Unmatched</option>')}
  <div class="table-wrap"><table><thead><tr><th>#</th><th>Sketch</th><th>User</th><th>Attributes</th><th>Match</th><th>Date</th><th>Actions</th></tr></thead>
  <tbody id="dataBody">${rows}</tbody></table>${list.length ? '' : '<div class="empty">No saved sketches yet.</div>'}</div>
</div>`));
}));
app.post('/sketches/:id/delete', requireAuth, wrap(async (req, res) => {
  if (isId(req.params.id)) await Sketch.findByIdAndDelete(req.params.id);
  res.redirect('/sketches');
}));

// ─── Sketch requests ("ask admin to add this sketch") ─────────────────────────
app.get('/requests', requireAuth, wrap(async (req, res) => {
  const list = await SketchRequest.find().sort({ createdAt: -1 }).lean();
  const pill = (s) => s === 'approved' ? 'green' : s === 'rejected' ? 'red' : 'amber';
  const rows = list.map((r, i) => `<tr data-status="${esc(r.status)}">
    <td class="muted">${i + 1}</td>
    <td>${r.imageUrl ? `<img class="thumb" src="${esc(r.imageUrl)}" alt="" onerror="this.style.visibility='hidden'"/>` : '—'}</td>
    <td>${esc(r.userEmail || '—')}</td>
    <td class="clip" title="${esc(r.description)}">${esc(r.description || '—')}</td>
    <td><span class="pill ${pill(r.status)}">${esc(r.status || 'pending')}</span></td>
    <td class="muted">${fmtDate(r.createdAt)}</td>
    <td><div class="actions">
      <form action="/requests/${r._id}/status" method="POST"><input type="hidden" name="status" value="approved"/><button class="btn btn-ok" type="submit"><i class="fas fa-check"></i> Approve</button></form>
      <form action="/requests/${r._id}/status" method="POST"><input type="hidden" name="status" value="rejected"/><button class="btn btn-del" type="submit"><i class="fas fa-times"></i> Reject</button></form>
      ${delForm('/requests/' + r._id + '/delete', 'Delete this request?')}</div></td></tr>`).join('');
  res.send(await layout('Sketch Requests', 'requests', `
<div class="page-title fade-up">Sketch Requests</div><div class="page-subtitle fade-up">Requests from users to add a sketch to the records.</div>
<div class="card fade-up">
  ${toolbar('Search requests…', list.length, '<option value="pending">Pending</option><option value="approved">Approved</option><option value="rejected">Rejected</option>')}
  <div class="table-wrap"><table><thead><tr><th>#</th><th>Sketch</th><th>User</th><th>Description</th><th>Status</th><th>Date</th><th>Actions</th></tr></thead>
  <tbody id="dataBody">${rows}</tbody></table>${list.length ? '' : '<div class="empty">No requests.</div>'}</div>
</div>`));
}));
app.post('/requests/:id/status', requireAuth, wrap(async (req, res) => {
  const status = ['pending', 'approved', 'rejected'].includes(req.body.status) ? req.body.status : 'pending';
  if (isId(req.params.id)) await SketchRequest.updateOne({ _id: req.params.id }, { $set: { status } });
  res.redirect('/requests');
}));
app.post('/requests/:id/delete', requireAuth, wrap(async (req, res) => {
  if (isId(req.params.id)) await SketchRequest.findByIdAndDelete(req.params.id);
  res.redirect('/requests');
}));

// ─── Quiz results ─────────────────────────────────────────────────────────────
app.get('/quiz', requireAuth, wrap(async (req, res) => {
  const list = await Quiz.find().lean();
  const score = (v) => v !== null && v !== undefined ? `<span class="score-chip">${esc(v)}</span>` : '<span class="muted">—</span>';
  const rows = list.map((q, i) => `<tr>
    <td class="muted">${i + 1}</td><td>${esc(q.email)}</td>
    <td><span class="pill ${q.BasicQuiz ? 'purple' : 'gray'}">${q.BasicQuiz ? 'Yes' : 'No'}</span></td><td>${score(q.BasicQuizMarks)}</td>
    <td><span class="pill ${q.AdvanceQuiz ? 'purple' : 'gray'}">${q.AdvanceQuiz ? 'Yes' : 'No'}</span></td><td>${score(q.AdvanceQuizMarks)}</td>
    <td>${delForm('/quiz/' + q._id + '/delete', 'Delete this quiz record?')}</td></tr>`).join('');
  res.send(await layout('Quiz Results', 'quiz', `
<div class="page-title fade-up">Quiz Results</div><div class="page-subtitle fade-up">All user quiz attempts and scores.</div>
<div class="card fade-up">
  ${toolbar('Search by email…', list.length)}
  <div class="table-wrap"><table><thead><tr><th>#</th><th>Email</th><th>Basic</th><th>Basic Score</th><th>Advanced</th><th>Advanced Score</th><th>Actions</th></tr></thead>
  <tbody id="dataBody">${rows}</tbody></table>${list.length ? '' : '<div class="empty">No quiz records.</div>'}</div>
</div>`));
}));
app.post('/quiz/:id/delete', requireAuth, wrap(async (req, res) => {
  if (isId(req.params.id)) await Quiz.findByIdAndDelete(req.params.id);
  res.redirect('/quiz');
}));

// ─── System / health (real data, not hard-coded) ──────────────────────────────
app.get('/servers', requireAuth, wrap(async (req, res) => {
  const t0 = Date.now();
  await mongoose.connection.db.admin().ping();
  const dbLatency = Date.now() - t0;
  const mem = process.memoryUsage();
  const memMB = Math.round(mem.rss / 1048576);
  const up = process.uptime();
  const upText = up > 3600 ? (up / 3600).toFixed(1) + ' h' : Math.round(up / 60) + ' min';
  const stateNames = ['disconnected', 'connected', 'connecting', 'disconnecting'];
  const card = (cls, icon, val, label) => `<div class="stat-card ${cls}"><div class="stat-icon"><i class="fas ${icon}"></i></div><div class="stat-value">${val}</div><div class="stat-label">${label}</div></div>`;
  res.send(await layout('System', 'servers', `
<div class="page-title fade-up">System Monitor</div><div class="page-subtitle fade-up">Live status of the Face Trace backend.</div>
<div class="stats-grid">
  ${card('teal', 'fa-database', stateNames[mongoose.connection.readyState], 'MongoDB')}
  ${card('purple', 'fa-tachometer-alt', dbLatency + ' ms', 'DB Latency')}
  ${card('amber', 'fa-memory', memMB + ' MB', 'Memory (RSS)')}
  ${card('pink', 'fa-clock', upText, 'Process Uptime')}
</div>
<div class="card"><div class="card-header"><div class="card-title"><i class="fas fa-info-circle"></i>Environment</div></div>
<div class="card-body no-pad"><table><tbody>
  <tr><td class="muted">Node.js</td><td>${esc(process.version)}</td></tr>
  <tr><td class="muted">Platform</td><td>${process.env.VERCEL ? 'Vercel (serverless)' : 'Local / Node server'}</td></tr>
  <tr><td class="muted">Database</td><td>${esc(mongoose.connection.name)}</td></tr>
  <tr><td class="muted">Collections</td><td>users, criminals, sketches, sketchrequests, quizzes</td></tr>
</tbody></table></div></div>`));
}));

// ─── Start (local) / export (Vercel) ──────────────────────────────────────────
if (require.main === module) {
  app.listen(PORT, () => console.log(`🚀 Face Trace Admin running on http://localhost:${PORT}`));
}
module.exports = app;