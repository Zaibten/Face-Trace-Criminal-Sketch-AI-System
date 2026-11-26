// ═══════════════════════════════════════════════════════════════
//  FaceTrace – index.js  (ALL APIs in this one file)
//   • Every data route needs a logged-in user (x-auth-token) → data is per user
//   • Reports store the submitter's username; approved = isOnline (admin switch)
//   • Every generated sketch is auto-saved (SavedSketch) – identical sketches are grouped
//   • Sketch → matched against ONLINE reports; "mine" = already reported by you
//   • Records list (all approved) or ?mine=true (my reports, approved / pending)
// ═══════════════════════════════════════════════════════════════
console.log('');
console.log('******* Face Trace Server Side *******');
console.log('');
require('dotenv').config();

const express = require('express');
const mongoose = require('mongoose');
const axios = require('axios');
const jwt = require('jsonwebtoken');
const cloudinary = require('cloudinary').v2;
const nodemailer = require('nodemailer');

const authRouter = require('./routes/auth.js');

const app = express();
const PORT = process.env.PORT || 9000;
const DB = process.env.MONGO_URI;

// Photo matching sends a base64 image, so the JSON limit is raised.
app.use(express.json({ limit: '12mb' }));
app.use(authRouter);

// ───────────────────────────────────────────────────────────────
//  CONFIG
// ───────────────────────────────────────────────────────────────
const SMTP_USER = process.env.SMTP_USER || '';
const SMTP_PASS = process.env.SMTP_PASS || '';
const REPORT_TO = process.env.REPORT_TO || SMTP_USER;

// Must be the SAME secret your routes/auth.js signs the login token with.
const JWT_SECRET = process.env.JWT_SECRET || 'passwordKey';

const SKETCH_MATCH_MIN_SCORE = 0.6;
const PHOTO_MATCH_MIN_SCORE = 0.5;
const MIN_ATTRS_COMPARED = 3;

// ───────────────────────────────────────────────────────────────
//  CLOUDINARY
// ───────────────────────────────────────────────────────────────
cloudinary.config({
  cloud_name: process.env.CLOUDINARY_CLOUD_NAME,
  api_key: process.env.CLOUDINARY_API_KEY,
  api_secret: process.env.CLOUDINARY_API_SECRET,
});

async function uploadToCloudinary(base64Image, folder = 'facetrace') {
  try {
    const result = await cloudinary.uploader.upload(
      `data:image/png;base64,${base64Image}`,
      { folder, transformation: [{ quality: 'auto' }, { fetch_format: 'auto' }] }
    );
    console.log(`✅ Uploaded to Cloudinary: ${result.secure_url}`);
    return result.secure_url;
  } catch (error) {
    console.error('❌ Cloudinary upload error:', error.message);
    throw new Error('Failed to upload image to Cloudinary');
  }
}

// ───────────────────────────────────────────────────────────────
//  DATABASE MODELS
// ───────────────────────────────────────────────────────────────
const reportSchema = new mongoose.Schema(
  {
    caseNumber: { type: String, unique: true, index: true },
    imageUrl: String,
    attributes: { type: mongoose.Schema.Types.Mixed, default: {} },
    description: { type: String, default: '' },
    additionalPrompt: { type: String, default: '' },
    reporterName: String,
    reporterContact: String,
    station: { type: String, default: '' },
    externalCase: { type: String, default: '' },
    notes: { type: String, default: '' },
    // ── who submitted it (logged-in user)
    ownerId: { type: String, default: '', index: true },
    ownerName: { type: String, default: '' },
    signature: { type: String, default: '' }, // same-sketch fingerprint
    // ── crime scene info (shown when a sketch matches this record)
    crimeScene: { type: String, default: '' },
    crimeType: { type: String, default: '' },
    crimeDate: { type: Date },
    crimeDetails: { type: String, default: '' },
    isOnline: { type: Boolean, default: false, index: true }, // false = pending, true = approved
    emailSent: { type: Boolean, default: false },
    visionAttributes: { type: mongoose.Schema.Types.Mixed, default: {} },
    visionDone: { type: Boolean, default: false },
  },
  { timestamps: true, minimize: false }
);
const Report = mongoose.models.Report || mongoose.model('Report', reportSchema);

const sketchSchema = new mongoose.Schema(
  {
    ownerId: { type: String, default: '', index: true },
    ownerName: { type: String, default: '' },
    signature: { type: String, default: '' },
    imageUrl: String,
    attributes: { type: mongoose.Schema.Types.Mixed, default: {} },
    description: { type: String, default: '' },
    additionalPrompt: { type: String, default: '' },
    topMatchScore: { type: Number, default: 0 },
    visionAttributes: { type: mongoose.Schema.Types.Mixed, default: {} },
    visionDone: { type: Boolean, default: false },
  },
  { timestamps: true, minimize: false }
);
const SavedSketch =
  mongoose.models.SavedSketch || mongoose.model('SavedSketch', sketchSchema);

// ───────────────────────────────────────────────────────────────
//  LOGIN CHECK  – every user only sees / changes their own data
// ───────────────────────────────────────────────────────────────
async function requireUser(req, res, next) {
  try {
    const token = req.header('x-auth-token');
    if (!token) return res.status(401).json({ success: false, error: 'Please log in first.' });

    const v = jwt.verify(token, JWT_SECRET);
    const id = String(v.id || v._id || v.userId || '');
    if (!id) return res.status(401).json({ success: false, error: 'Invalid login. Please log in again.' });

    const User = mongoose.models.User || mongoose.models.user;
    let name = v.username || v.name || '';
    if (User) {
      const u = await User.findById(id).lean();
      if (!u) return res.status(401).json({ success: false, error: 'Account not found. Please log in again.' });
      name = u.username || u.name || u.email || name;
    }
    req.user = { id, name: String(name || 'user') };
    next();
  } catch (_) {
    res.status(401).json({ success: false, error: 'Session expired. Please log in again.' });
  }
}

app.get('/api/me', requireUser, (req, res) => {
  res.json({ success: true, user: { id: req.user.id, name: req.user.name } });
});

// ───────────────────────────────────────────────────────────────
//  ATTRIBUTES  (labels, match weights, allowed values)
// ───────────────────────────────────────────────────────────────
const ATTR_LABELS = {
  gender: 'Gender', ageGroup: 'Approximate age', ethnicity: 'Ethnicity',
  complexion: 'Skin complexion', build: 'Build', hairColor: 'Hair color',
  hairStyle: 'Hair style', expression: 'Facial expression', glasses: 'Eyewear',
  headCovering: 'Head covering', faceShape: 'Face shape', eyes: 'Eyes',
  eyeColor: 'Eye color', nose: 'Nose', ears: 'Ears', lips: 'Mouth / Lips',
  eyebrows: 'Eyebrows', jaw: 'Jaw / Chin', forehead: 'Forehead',
  cheekbones: 'Cheekbones', facialHair: 'Facial hair', scarsMarks: 'Scars / Marks',
  skinTexture: 'Skin texture',
};

// How much each attribute counts when two faces are compared.
const MATCH_WEIGHTS = {
  gender: 3, ageGroup: 2, ethnicity: 2, faceShape: 2, complexion: 1.5,
  hairColor: 1, hairStyle: 1, build: 1, eyes: 1, eyeColor: 1, nose: 1.5,
  ears: 1, lips: 1, eyebrows: 1, jaw: 1.5, forehead: 1, cheekbones: 1,
  facialHair: 1.5, scarsMarks: 2, skinTexture: 0.5, glasses: 0.5,
  headCovering: 0.5,
  // expression is ignored – it changes from photo to photo
};

// Values the photo-analysis AI is allowed to answer with (same as the app).
const ATTR_OPTIONS = {
  gender: ['Male', 'Female'],
  ageGroup: ['Child (5-12)', 'Teen (13-19)', 'Young Adult (20-30)', 'Adult (31-45)', 'Middle Age (46-60)', 'Senior (61+)'],
  ethnicity: ['South Asian', 'East Asian', 'African', 'Caucasian', 'Middle Eastern', 'Hispanic', 'Mixed'],
  complexion: ['Very Fair', 'Fair', 'Wheat', 'Medium', 'Olive', 'Dark', 'Very Dark'],
  build: ['Slim', 'Average', 'Athletic', 'Heavy', 'Muscular', 'Obese'],
  hairColor: ['Black', 'Dark Brown', 'Light Brown', 'Blonde', 'Red', 'Grey', 'White', 'Bald'],
  hairStyle: ['Bald', 'Very Short', 'Short', 'Medium', 'Long', 'Curly', 'Wavy', 'Straight', 'Shaved sides'],
  glasses: ['None', 'Thin frame', 'Thick frame', 'Sunglasses', 'Half-rim', 'Rimless'],
  headCovering: ['None', 'Cap', 'Hat', 'Turban', 'Hijab', 'Hood', 'Beanie'],
  faceShape: ['Oval', 'Round', 'Square', 'Heart', 'Diamond', 'Oblong', 'Triangular'],
  eyes: ['Small', 'Large', 'Almond', 'Round', 'Deep-set', 'Close-set', 'Wide-set', 'Hooded', 'Upturned'],
  eyeColor: ['Black', 'Dark Brown', 'Light Brown', 'Hazel', 'Green', 'Blue', 'Grey', 'Amber'],
  nose: ['Flat', 'Pointed', 'Wide', 'Narrow', 'Hooked', 'Bulbous', 'Upturned', 'Roman', 'Snub'],
  ears: ['Small', 'Large', 'Protruding', 'Flat', 'Attached lobe', 'Free lobe'],
  lips: ['Thin lips', 'Full lips', 'Wide mouth', 'Small mouth', 'Downturned', 'Upturned', 'Bow-shaped'],
  eyebrows: ['Thick', 'Thin', 'Arched', 'Straight', 'Bushy', 'Sparse', 'Monobrow', 'High-set', 'Low-set'],
  jaw: ['Strong', 'Soft', 'Pointed', 'Receding', 'Double chin', 'Cleft chin', 'Wide'],
  forehead: ['High', 'Low', 'Wide', 'Narrow', 'Prominent', 'Sloped'],
  cheekbones: ['High', 'Low', 'Prominent', 'Flat', 'Chubby', 'Hollow'],
  facialHair: ['None', 'Clean shaven', 'Light stubble', 'Heavy stubble', 'Moustache only', 'Goatee', 'Chin strap', 'Short beard', 'Long beard', 'Full beard'],
  scarsMarks: ['None', 'Scar on left cheek', 'Scar on right cheek', 'Scar on forehead', 'Scar on chin', 'Birthmark', 'Tattoo on face', 'Mole', 'Acne marks', 'Burns'],
  skinTexture: ['Smooth', 'Rough', 'Wrinkled', 'Pockmarked', 'Freckled', 'Oily', 'Dry', 'Aged'],
};

// ───────────────────────────────────────────────────────────────
//  SMALL HELPERS
// ───────────────────────────────────────────────────────────────
function clip(value, max) {
  return String(value ?? '').trim().slice(0, max);
}

function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
}

function escapeRegex(s) {
  return String(s).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

/** Keep only known attribute keys with short string values. */
function cleanAttrs(raw) {
  const out = {};
  if (!raw || typeof raw !== 'object') return out;
  for (const key of Object.keys(ATTR_LABELS)) {
    const v = clip(raw[key], 120);
    if (v) out[key] = v;
  }
  return out;
}

function toBool(v) {
  return v === true || String(v).toLowerCase() === 'true';
}

function toDateOrUndefined(v) {
  if (!v) return undefined;
  const d = new Date(v);
  return isNaN(d.getTime()) ? undefined : d;
}

function isAllowedImageUrl(url) {
  try {
    const u = new URL(url);
    if (u.protocol !== 'https:') return false;
    const h = u.hostname.toLowerCase();
    return h.endsWith('.cloudinary.com') || h.endsWith('.blob.core.windows.net');
  } catch (_) {
    return false;
  }
}

function makeCaseNumber() {
  const d = new Date();
  const ymd =
    `${d.getUTCFullYear()}` +
    `${String(d.getUTCMonth() + 1).padStart(2, '0')}` +
    `${String(d.getUTCDate()).padStart(2, '0')}`;
  const rnd = Math.random().toString(36).slice(2, 7).toUpperCase();
  return `FT-${ymd}-${rnd}`;
}

// ───────────────────────────────────────────────────────────────
//  MATCHING ENGINE
// ───────────────────────────────────────────────────────────────
// "Male / مرد" → "male",  "Turban / پگڑی" → "turban"
function norm(v) {
  return String(v ?? '').split('/')[0].trim().toLowerCase();
}

function sameValue(a, b) {
  if (a === b) return true;
  return a.length > 3 && b.length > 3 && (a.includes(b) || b.includes(a));
}

/** Fingerprint of a sketch request: same attributes + same texts = same sketch. */
function sketchSignature(d) {
  const a = cleanAttrs(d && d.attributes);
  const attrPart = Object.keys(a).sort().map((k) => `${k}=${norm(a[k])}`).join('|');
  const text = (s) => String(s || '').toLowerCase().replace(/\s+/g, ' ').trim();
  return `${attrPart}#${text(d && d.description)}#${text(d && d.additionalPrompt)}`;
}

/** Groups identical sketches (list must be newest first). Newest = group[0]. */
function groupSketches(list) {
  const map = new Map();
  for (const s of list) {
    const key = s.signature || sketchSignature(s);
    const g = map.get(key);
    if (g) g.push(s);
    else map.set(key, [s]);
  }
  return [...map.values()];
}

// Pencil images have no real colour, so colour guesses are never used.
const VISION_SKIP_KEYS = ['complexion', 'hairColor', 'eyeColor', 'ethnicity'];
// If a document has fewer attributes than this, the image is read by AI.
const VISION_MIN_ATTRS = 6;

/** Saved attributes win; AI-read features only fill the gaps. */
function effectiveAttrs(doc) {
  const out = cleanAttrs(doc && doc.attributes);
  const seen = cleanAttrs(doc && doc.visionAttributes);
  for (const [k, v] of Object.entries(seen)) {
    if (!out[k] && !VISION_SKIP_KEYS.includes(k)) out[k] = v;
  }
  return out;
}

function needsVision(doc) {
  return (
    doc && doc.imageUrl && !doc.visionDone &&
    Object.keys(effectiveAttrs(doc)).length < VISION_MIN_ATTRS
  );
}

/** Read the image once with the vision model and cache the result. */
async function ensureVision(Model, doc) {
  if (!needsVision(doc)) return doc;
  try {
    const seen = await describeImageSource(doc.imageUrl);
    await Model.updateOne({ _id: doc._id }, { visionAttributes: seen, visionDone: true });
    doc.visionAttributes = seen;
    doc.visionDone = true;
  } catch (e) {
    console.error('⚠️ Vision read failed:', e.response?.data?.error?.message || e.message);
  }
  return doc;
}

async function ensureVisionMany(Model, docs, max = 6) {
  const todo = docs.filter(needsVision).slice(0, max);
  await Promise.all(todo.map((d) => ensureVision(Model, d)));
  return docs;
}

const imageKey = (url) => String(url || '').split('?')[0];

/** Compare two attribute maps. Returns null when they cannot be compared. */
function scoreAttributes(a, b) {
  let comparedW = 0;
  let matchedW = 0;
  let compared = 0;
  const matchedFields = [];

  for (const [key, w] of Object.entries(MATCH_WEIGHTS)) {
    const va = norm(a[key]);
    const vb = norm(b[key]);
    if (!va || !vb) continue;

    // Different gender = different person, stop here.
    if (key === 'gender' && !sameValue(va, vb)) return null;

    compared++;
    comparedW += w;
    if (sameValue(va, vb)) {
      matchedW += w;
      matchedFields.push(ATTR_LABELS[key]);
    }
  }

  if (compared < MIN_ATTRS_COMPARED || comparedW === 0) return null;
  return { score: matchedW / comparedW, compared, matchedFields };
}

/** Side-by-side comparison, so the app can show why a record matched. */
function compareAttributes(a, b) {
  const rows = [];
  for (const key of Object.keys(MATCH_WEIGHTS)) {
    const va = norm(a[key]);
    const vb = norm(b[key]);
    if (!va || !vb) continue;
    rows.push({
      key,
      label: ATTR_LABELS[key],
      sketch: a[key],
      record: b[key],
      match: sameValue(va, vb),
    });
  }
  return rows;
}

// What the API returns for a record (edit here to expose/hide fields).
function publicRecord(r, extra = {}, viewerId = '') {
  return {
    id: String(r._id),
    caseNumber: r.caseNumber,
    imageUrl: r.imageUrl,
    attributes: effectiveAttrs(r),
    description: r.description || '',
    additionalPrompt: r.additionalPrompt || '',
    station: r.station || '',
    externalCase: r.externalCase || '',
    notes: r.notes || '',
    crimeScene: r.crimeScene || '',
    crimeType: r.crimeType || '',
    crimeDate: r.crimeDate || null,
    crimeDetails: r.crimeDetails || '',
    submittedBy: r.ownerName || '',                    // username of the reporter
    mine: !!viewerId && r.ownerId === viewerId,        // reported by the logged-in user
    isOnline: !!r.isOnline,
    approved: !!r.isOnline,
    createdAt: r.createdAt,
    // reporterName / reporterContact are intentionally NOT returned.
    ...extra,
  };
}

/** Only reports with Online = true (approved) take part in matching. */
async function loadOnlineReports() {
  return Report.find({ isOnline: true }).sort({ createdAt: -1 }).limit(1000).lean();
}

function rankMatches(records, attrs, minScore, limit, imageUrls = [], viewerId = '') {
  const imgKeys = new Set([].concat(imageUrls || []).filter(Boolean).map(imageKey));
  const out = [];
  for (const r of records) {
    const recAttrs = effectiveAttrs(r);

    // Same picture saved as a record = certain match.
    if (imgKeys.size && imgKeys.has(imageKey(r.imageUrl))) {
      out.push(
        publicRecord(r, {
          score: 1,
          comparedCount: 0,
          matchedFields: ['Identical image'],
          comparison: compareAttributes(attrs, recAttrs),
        }, viewerId)
      );
      continue;
    }

    const s = scoreAttributes(attrs, recAttrs);
    if (!s || s.score < minScore) continue;
    out.push(
      publicRecord(r, {
        score: Math.round(s.score * 100) / 100,
        comparedCount: s.compared,
        matchedFields: s.matchedFields,
        comparison: compareAttributes(attrs, recAttrs),
      }, viewerId)
    );
  }
  out.sort((x, y) => y.score - x.score);
  return out.slice(0, limit);
}

async function findMatches(attributes, { minScore, limit = 5, imageUrls = [], viewerId = '' } = {}) {
  const attrs = cleanAttrs(attributes);
  if (Object.keys(attrs).length < MIN_ATTRS_COMPARED && !imageUrls.length) return [];
  const records = await loadOnlineReports();
  await ensureVisionMany(Report, records, 6); // read record images once, cached
  return rankMatches(records, attrs, minScore, limit, imageUrls, viewerId);
}

// ───────────────────────────────────────────────────────────────
//  IMAGE GENERATION
// ───────────────────────────────────────────────────────────────
const IMAGE_MODELS = ['gpt-image-1', 'gpt-image-1.5', 'gpt-image-2'];

function mapSize(size) {
  const map = {
    '1024x1024': '1024x1024',
    '1792x1024': '1536x1024',
    '1024x1792': '1024x1536',
  };
  return map[size] || '1024x1024';
}

async function callImageAPI(prompt, size = '1024x1024', type = 'general') {
  const OPENAI_KEY = process.env.OPENAI_API_KEY;
  if (!OPENAI_KEY) throw new Error('OPENAI_API_KEY is not set in .env file');

  const imageSize = mapSize(size);
  let lastError;

  for (const model of IMAGE_MODELS) {
    try {
      console.log(`\n🎨 Trying model: ${model}`);
      console.log(`📐 Size: ${imageSize}`);
      console.log(`📝 Prompt: ${prompt.substring(0, 100)}…`);

      const requestBody = { model, prompt, n: 1, size: imageSize };
      if (!model.includes('gpt-image')) requestBody.quality = 'standard';

      const response = await axios.post(
        'https://api.openai.com/v1/images/generations',
        requestBody,
        {
          headers: {
            Authorization: `Bearer ${OPENAI_KEY}`,
            'Content-Type': 'application/json',
          },
          timeout: 120_000,
        }
      );

      const item = response.data?.data?.[0];
      if (!item) throw new Error('Empty data array in OpenAI response');

      if (item.url) {
        console.log(`✅ [${model}] Got hosted URL`);
        return item.url;
      }

      if (item.b64_json) {
        const folder = type === 'sketch' ? 'facetrace/sketches' : 'facetrace/general';
        const imageUrl = await uploadToCloudinary(item.b64_json, folder);
        console.log(`✅ [${model}] Uploaded to Cloudinary → ${imageUrl}`);
        return imageUrl;
      }

      throw new Error('Response contained neither url nor b64_json');
    } catch (err) {
      const status = err.response?.status;
      const message = err.response?.data?.error?.message || err.message || '';
      console.error(`❌ [${model}] HTTP ${status ?? 'N/A'}: ${message}`);

      if (
        status === 404 ||
        message.toLowerCase().includes('does not exist') ||
        message.toLowerCase().includes('unknown model') ||
        (status === 400 && message.toLowerCase().includes('unknown parameter'))
      ) {
        lastError = new Error(`${model}: ${message}`);
        continue;
      }
      throw err;
    }
  }

  throw lastError || new Error('All image models failed. Check your OpenAI plan and API key.');
}

// ───────────────────────────────────────────────────────────────
//  ROUTE: General image generation
// ───────────────────────────────────────────────────────────────
app.post('/api/generate-image', async (req, res) => {
  try {
    console.log('\n📨 POST /api/generate-image');
    const { prompt, size } = req.body;

    if (!prompt || typeof prompt !== 'string' || !prompt.trim()) {
      return res.status(400).json({ success: false, error: 'prompt is required and must be a non-empty string' });
    }
    if (prompt.trim().length > 4000) {
      return res.status(400).json({ success: false, error: 'prompt must be less than 4000 characters' });
    }

    const imageUrl = await callImageAPI(prompt.trim(), size, 'general');
    return res.status(200).json({ success: true, imageUrl, message: 'Image generated successfully' });
  } catch (err) {
    console.error('❌ /api/generate-image error:', err.message);
    if (err.code === 'ECONNABORTED') {
      return res.status(504).json({ success: false, error: 'Request to OpenAI timed out. Please try again.' });
    }
    const status = err.response?.status ?? 500;
    const errorMsg = err.response?.data?.error?.message || err.message || 'Internal server error';
    return res.status(status).json({ success: false, error: errorMsg });
  }
});

// ───────────────────────────────────────────────────────────────
//  ROUTE: Criminal sketch generation  (+ auto-save + match check)
// ───────────────────────────────────────────────────────────────
app.post('/api/generate-sketch', requireUser, async (req, res) => {
  try {
    console.log('\n📨 POST /api/generate-sketch');

    const { attributes = {}, description = '', additionalPrompt = '' } = req.body;
    const attrs = cleanAttrs(attributes);

    const parts = [
      'Create a professional police forensic pencil sketch portrait of a criminal suspect for law enforcement use.',
      'Art style: authentic pencil-on-paper forensic composite sketch,',
      'black and white with realistic cross-hatching and shading,',
      'proportionally accurate, professional law enforcement composite art.',
      'Show only the face and head portrait. No body. Plain white background.',
    ];

    for (const [key, label] of Object.entries(ATTR_LABELS)) {
      if (attrs[key]) parts.push(`${label}: ${attrs[key]}.`);
    }
    if (description?.trim()) parts.push(`Witness description: ${description.trim()}.`);
    if (additionalPrompt?.trim()) parts.push(`Additional details: ${additionalPrompt.trim()}.`);
    parts.push('Make it look exactly like an official police composite sketch used in real criminal investigations.');

    const finalPrompt = parts.join(' ');
    console.log(`📝 Built prompt (${finalPrompt.length} chars)`);

    if (finalPrompt.length > 4000) {
      return res.status(400).json({ success: false, error: 'Combined prompt is too long. Please reduce descriptions.' });
    }

    const imageUrl = await callImageAPI(finalPrompt, '1024x1024', 'sketch');

    // ── Auto-save (per user) + match against ONLINE records.
    //    A failure here must never lose the generated sketch.
    let sketchId = null;
    let matches = [];
    let sameCount = 1;
    try {
      const desc = clip(description, 3000);
      const extra = clip(additionalPrompt, 2000);
      const signature = sketchSignature({ attributes: attrs, description: desc, additionalPrompt: extra });
      const before = await SavedSketch.countDocuments({ ownerId: req.user.id, signature });
      sameCount = before + 1;

      const saved = await SavedSketch.create({
        ownerId: req.user.id,
        ownerName: req.user.name,
        signature,
        imageUrl,
        attributes: attrs,
        description: desc,
        additionalPrompt: extra,
      });
      sketchId = String(saved._id);

      await ensureVision(SavedSketch, saved);
      matches = await findMatches(effectiveAttrs(saved), {
        minScore: SKETCH_MATCH_MIN_SCORE, limit: 5, imageUrls: [imageUrl], viewerId: req.user.id,
      });
      if (matches.length) {
        await SavedSketch.updateOne({ _id: saved._id }, { topMatchScore: matches[0].score });
      }
      console.log(`💾 Sketch saved (${sketchId}) for ${req.user.name}, ${matches.length} possible match(es)`);
    } catch (dbErr) {
      console.error('⚠️ Auto-save / match failed:', dbErr.message);
    }

    return res.status(200).json({
      success: true,
      imageUrl,
      sketchId,
      matches,
      sameCount,
      alreadySaved: sameCount > 1,
      promptUsed: finalPrompt,
      message: 'Forensic sketch generated successfully',
    });
  } catch (err) {
    console.error('❌ /api/generate-sketch error:', err.message);
    if (err.code === 'ECONNABORTED') {
      return res.status(504).json({ success: false, error: 'Request timed out. Please try again.' });
    }
    const status = err.response?.status ?? 500;
    const errorMsg = err.response?.data?.error?.message || err.message || 'Internal server error';
    return res.status(status).json({ success: false, error: errorMsg });
  }
});

// ───────────────────────────────────────────────────────────────
//  PHOTO / IMAGE READING  (AI only DESCRIBES visible features;
//  it never identifies anyone)
// ───────────────────────────────────────────────────────────────
async function describeImageSource(src) {
  const OPENAI_KEY = process.env.OPENAI_API_KEY;
  if (!OPENAI_KEY) throw new Error('OPENAI_API_KEY is not set in .env file');

  const system =
    'You describe the visible physical features of a face in an image for a police composite database. ' +
    'Never identify or name the person. Answer with ONE JSON object only. ' +
    'Use ONLY these keys and, for each key, ONLY one of the listed values. ' +
    'Leave out any key you cannot judge reliably from the image.\n' +
    JSON.stringify(ATTR_OPTIONS);

  const r = await axios.post(
    'https://api.openai.com/v1/chat/completions',
    {
      model: process.env.VISION_MODEL || 'gpt-4o-mini',
      response_format: { type: 'json_object' },
      max_tokens: 600,
      messages: [
        { role: 'system', content: system },
        {
          role: 'user',
          content: [
            { type: 'text', text: 'Describe the visible facial and physical features as JSON.' },
            { type: 'image_url', image_url: { url: src } },
          ],
        },
      ],
    },
    {
      headers: { Authorization: `Bearer ${OPENAI_KEY}`, 'Content-Type': 'application/json' },
      timeout: 60_000,
    }
  );

  const text = r.data?.choices?.[0]?.message?.content || '{}';
  return cleanAttrs(JSON.parse(text));
}

const describePhoto = (base64, mimeType) =>
  describeImageSource(`data:${mimeType};base64,${base64}`);

/** deep = force a fresh AI read of the sketch image. */
async function sketchAttributes(sketch, deep) {
  if (deep && sketch.imageUrl) {
    try {
      const seen = await describeImageSource(sketch.imageUrl);
      await SavedSketch.updateOne({ _id: sketch._id }, { visionAttributes: seen, visionDone: true });
      sketch.visionAttributes = seen;
      sketch.visionDone = true;
    } catch (e) {
      console.error('⚠️ Sketch image analysis failed:', e.message);
    }
  } else {
    await ensureVision(SavedSketch, sketch);
  }
  return effectiveAttrs(sketch);
}

// ───────────────────────────────────────────────────────────────
//  SAVED SKETCHES  (own sketches only, identical ones grouped)
// ───────────────────────────────────────────────────────────────

// List: one entry per group of identical sketches, with live match status.
// Optional: ?onlyMatched=true returns only groups that have a match.
app.get('/api/saved-sketches', requireUser, async (req, res) => {
  try {
    const viewer = req.user.id;
    const [list, records] = await Promise.all([
      SavedSketch.find({ ownerId: viewer }).sort({ createdAt: -1 }).limit(200).lean(),
      loadOnlineReports(),
    ]);
    const groups = groupSketches(list);

    await Promise.all([
      ensureVisionMany(Report, records, 6),
      ensureVisionMany(SavedSketch, groups.map((g) => g[0]), 6),
    ]);

    let sketches = groups.map((g) => {
      const s = g[0];
      const attrs = effectiveAttrs(s);
      const matches = rankMatches(
        records, attrs, SKETCH_MATCH_MIN_SCORE, 10, g.map((x) => x.imageUrl), viewer
      );
      const top = matches[0];
      return {
        id: String(s._id),
        count: g.length,
        images: g.map((x) => x.imageUrl).slice(0, 30),                                  // identical sketches grouped
        // images: g.map((x) => x.imageUrl).slice(0, 6),
        imageUrl: s.imageUrl,
        attributes: attrs,
        description: s.description || '',
        additionalPrompt: s.additionalPrompt || '',
        topMatchScore: top ? top.score : 0,
        matchCount: matches.length,
        topMatch: top ? { ...top, comparison: undefined } : null,
        createdAt: s.createdAt,
      };
    });

    if (toBool(req.query.onlyMatched)) sketches = sketches.filter((s) => s.matchCount > 0);
    res.json({ success: true, sketches });
  } catch (err) {
    res.status(500).json({ success: false, error: err.message });
  }
});

// All matching records (full details + crime scene) for one sketch group.
// ?deep=true also reads the sketch image with the vision model.
app.get('/api/saved-sketches/:id/matches', requireUser, async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid sketch id' });
    }
    const viewer = req.user.id;
    const s = await SavedSketch.findOne({ _id: req.params.id, ownerId: viewer }).lean();
    if (!s) return res.status(404).json({ success: false, error: 'Sketch not found' });

    const sig = s.signature || sketchSignature(s);
    const mine = await SavedSketch.find({ ownerId: viewer }).limit(200).lean();
    const same = mine.filter((x) => (x.signature || sketchSignature(x)) === sig);

    const attrs = await sketchAttributes(s, toBool(req.query.deep));
    const matches = await findMatches(attrs, {
      minScore: SKETCH_MATCH_MIN_SCORE, limit: 10,
      imageUrls: same.map((x) => x.imageUrl), viewerId: viewer,
    });

    await SavedSketch.updateMany(
      { _id: { $in: same.map((x) => x._id) } },
      { topMatchScore: matches.length ? matches[0].score : 0 }
    );

    res.json({
      success: true,
      sketchId: String(s._id),
      sketchImageUrl: s.imageUrl,
      sketchAttributes: attrs,
      groupCount: same.length,
      matchCount: matches.length,
      matches,
    });
  } catch (err) {
    res.status(500).json({ success: false, error: err.message });
  }
});

// One matched record in full, compared attribute by attribute with the sketch.
app.get('/api/saved-sketches/:id/matches/:recordId', requireUser, async (req, res) => {
  try {
    const { id, recordId } = req.params;
    if (!mongoose.isValidObjectId(id) || !mongoose.isValidObjectId(recordId)) {
      return res.status(400).json({ success: false, error: 'Invalid id' });
    }
    const [s, r] = await Promise.all([
      SavedSketch.findOne({ _id: id, ownerId: req.user.id }).lean(),
      Report.findOne({ _id: recordId, isOnline: true }).lean(),
    ]);
    if (!s) return res.status(404).json({ success: false, error: 'Sketch not found' });
    if (!r) return res.status(404).json({ success: false, error: 'Record not found' });

    await Promise.all([ensureVision(SavedSketch, s), ensureVision(Report, r)]);
    const sketchAttrs = effectiveAttrs(s);
    const recAttrs = effectiveAttrs(r);
    const identical = imageKey(s.imageUrl) === imageKey(r.imageUrl);
    const sc = scoreAttributes(sketchAttrs, recAttrs);
    res.json({
      success: true,
      sketch: { id: String(s._id), imageUrl: s.imageUrl, attributes: sketchAttrs },
      record: publicRecord(r, {
        score: identical ? 1 : sc ? Math.round(sc.score * 100) / 100 : 0,
        matchedFields: identical ? ['Identical image'] : sc ? sc.matchedFields : [],
        comparison: compareAttributes(sketchAttrs, recAttrs),
      }, req.user.id),
    });
  } catch (err) {
    res.status(500).json({ success: false, error: err.message });
  }
});

// Deletes the sketch AND the identical copies grouped with it (own sketches only).
app.delete('/api/saved-sketches/:id', requireUser, async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid sketch id' });
    }
    const s = await SavedSketch.findOne({ _id: req.params.id, ownerId: req.user.id }).lean();
    if (!s) return res.status(404).json({ success: false, error: 'Sketch not found' });

    const sig = s.signature || sketchSignature(s);
    const mine = await SavedSketch.find({ ownerId: req.user.id }).limit(200).lean();
    const ids = mine
      .filter((x) => (x.signature || sketchSignature(x)) === sig)
      .map((x) => x._id);
    await SavedSketch.deleteMany({ _id: { $in: ids } });
    res.json({ success: true, deleted: ids.length, message: 'Sketch deleted' });
  } catch (err) {
    res.status(500).json({ success: false, error: err.message });
  }
});

// One-off helper: read the images of records / sketches that have no
// attributes yet (so matching works for old data). Needs ADMIN_KEY in .env.
//   POST /api/backfill-vision      header: x-admin-key: <ADMIN_KEY>
app.post('/api/backfill-vision', async (req, res) => {
  try {
    const key = process.env.ADMIN_KEY;
    if (!key || req.headers['x-admin-key'] !== key) {
      return res.status(403).json({ success: false, error: 'Set ADMIN_KEY in .env and send it as x-admin-key.' });
    }
    const [reports, sketches] = await Promise.all([
      Report.find({ visionDone: { $ne: true } }).limit(20).lean(),
      SavedSketch.find({ visionDone: { $ne: true } }).limit(20).lean(),
    ]);
    await Promise.all([
      ensureVisionMany(Report, reports, 20),
      ensureVisionMany(SavedSketch, sketches, 20),
    ]);
    res.json({
      success: true,
      reportsProcessed: reports.filter((d) => d.visionDone).length,
      sketchesProcessed: sketches.filter((d) => d.visionDone).length,
      note: 'Call again until both counts are 0 / nothing is left.',
    });
  } catch (err) {
    res.status(500).json({ success: false, error: err.message });
  }
});

// ───────────────────────────────────────────────────────────────
//  RECORDS
//    default      → approved (Online) records of everyone
//    ?mine=true   → only MY reports, approved or pending
// ───────────────────────────────────────────────────────────────
// GET /api/records?gender=Male&ageGroup=Adult…&q=text&mine=true&page=1&limit=30
app.get('/api/records', requireUser, async (req, res) => {
  try {
    const mine = toBool(req.query.mine);
    const filter = mine ? { ownerId: req.user.id } : { isOnline: true };

    for (const key of Object.keys(ATTR_LABELS)) {
      const v = req.query[key];
      if (v && typeof v === 'string' && v.trim()) {
        // prefix match so "Male" also finds "Male / مرد"
        filter[`attributes.${key}`] = new RegExp('^' + escapeRegex(v.trim()), 'i');
      }
    }

    const q = typeof req.query.q === 'string' ? req.query.q.trim() : '';
    if (q) {
      const rx = new RegExp(escapeRegex(q), 'i');
      filter.$or = [
        { caseNumber: rx }, { station: rx }, { externalCase: rx },
        { description: rx }, { additionalPrompt: rx }, { notes: rx },
        { crimeScene: rx }, { crimeType: rx }, { crimeDetails: rx },
        { ownerName: rx },
      ];
    }

    const limit = Math.min(parseInt(req.query.limit, 10) || 30, 100);
    const page = Math.max(parseInt(req.query.page, 10) || 1, 1);

    const [records, total] = await Promise.all([
      Report.find(filter).sort({ createdAt: -1 }).skip((page - 1) * limit).limit(limit).lean(),
      Report.countDocuments(filter),
    ]);

    res.json({
      success: true, total, page,
      records: records.map((r) => publicRecord(r, {}, req.user.id)),
    });
  } catch (err) {
    console.error('❌ /api/records error:', err.message);
    res.status(500).json({ success: false, error: err.message });
  }
});

// A record opens if it is approved, or if it is your own report.
app.get('/api/records/:id', requireUser, async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid record id' });
    }
    const r = await Report.findById(req.params.id).lean();
    if (!r || (!r.isOnline && r.ownerId !== req.user.id)) {
      return res.status(404).json({ success: false, error: 'Record not found' });
    }
    res.json({ success: true, record: publicRecord(r, {}, req.user.id) });
  } catch (err) {
    res.status(500).json({ success: false, error: err.message });
  }
});

// Other approved records that look like this one.
app.get('/api/records/:id/similar', requireUser, async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid record id' });
    }
    const r = await Report.findById(req.params.id).lean();
    if (!r || (!r.isOnline && r.ownerId !== req.user.id)) {
      return res.status(404).json({ success: false, error: 'Record not found' });
    }
    const others = (await loadOnlineReports()).filter((x) => String(x._id) !== String(r._id));
    await ensureVisionMany(Report, [r, ...others], 6);
    const matches = rankMatches(others, effectiveAttrs(r), SKETCH_MATCH_MIN_SCORE, 5, [], req.user.id);
    res.json({ success: true, matches });
  } catch (err) {
    res.status(500).json({ success: false, error: err.message });
  }
});

// APPROVE / un-approve a report (admin only).
//   PATCH /api/records/:id/online   header: x-admin-key   body: { "isOnline": true }
app.patch('/api/records/:id/online', async (req, res) => {
  try {
    const key = process.env.ADMIN_KEY;
    if (!key || req.headers['x-admin-key'] !== key) {
      return res.status(403).json({ success: false, error: 'Admin key required (x-admin-key).' });
    }
    if (!mongoose.isValidObjectId(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid record id' });
    }
    const r = await Report.findById(req.params.id);
    if (!r) return res.status(404).json({ success: false, error: 'Record not found' });
    r.isOnline = toBool((req.body || {}).isOnline);
    await r.save();
    res.json({ success: true, isOnline: r.isOnline });
  } catch (err) {
    res.status(500).json({ success: false, error: err.message });
  }
});

// ───────────────────────────────────────────────────────────────
//  PHOTO MATCH  – upload a photo, find similar records
//  The photo itself is not stored. (Not used by the records screen any more.)
// ───────────────────────────────────────────────────────────────
app.post('/api/match-photo', requireUser, async (req, res) => {
  try {
    console.log('\n📨 POST /api/match-photo');
    const { imageBase64, mimeType = 'image/jpeg' } = req.body || {};

    if (!imageBase64 || typeof imageBase64 !== 'string') {
      return res.status(400).json({ success: false, error: 'imageBase64 is required' });
    }
    if (!['image/jpeg', 'image/png', 'image/webp'].includes(mimeType)) {
      return res.status(400).json({ success: false, error: 'Only JPEG, PNG or WEBP photos are supported' });
    }
    if (imageBase64.length > 9 * 1024 * 1024) {
      return res.status(413).json({ success: false, error: 'Photo is too large. Please choose a smaller one.' });
    }

    let attributes;
    try {
      attributes = await describePhoto(imageBase64, mimeType);
    } catch (e) {
      console.error('❌ Photo analysis failed:', e.response?.data?.error?.message || e.message);
      return res.status(422).json({ success: false, error: 'Could not read facial features from this photo. Try a clearer, front-facing photo.' });
    }

    if (Object.keys(attributes).length < MIN_ATTRS_COMPARED) {
      return res.status(422).json({ success: false, error: 'Not enough facial features could be read from this photo.' });
    }

    const matches = await findMatches(attributes, {
      minScore: PHOTO_MATCH_MIN_SCORE, limit: 10, viewerId: req.user.id,
    });
    res.json({ success: true, attributes, matches });
  } catch (err) {
    console.error('❌ /api/match-photo error:', err.message);
    res.status(500).json({ success: false, error: err.message || 'Photo matching failed' });
  }
});

// ═══════════════════════════════════════════════════════════════
//  REPORT E-MAIL
// ═══════════════════════════════════════════════════════════════
function createMailTransporter() {
  const user = SMTP_USER.trim();
  const pass = SMTP_PASS.replace(/\s+/g, '');
  if (!user || !pass) {
    throw new Error('Set SMTP_USER and SMTP_PASS in your .env file.');
  }
  return nodemailer.createTransport({
    host: 'smtp.gmail.com',
    port: 465,
    secure: true,
    auth: { user, pass },
  });
}

// ⬇⬇⬇  REPLACE THESE TWO SIMPLE FUNCTIONS WITH YOUR EXISTING  ⬇⬇⬇
// ⬇⬇⬇  buildReportEmailHtml(d) AND buildReportEmailText(d)     ⬇⬇⬇
// (They only use the `d` object built in /api/submit-report.)
function buildReportEmailHtml(d) {
  const rows = d.attrList
    .map(([k, v]) => `<tr><td style="padding:4px 10px;color:#666">${escapeHtml(k)}</td><td style="padding:4px 10px"><b>${escapeHtml(v)}</b></td></tr>`)
    .join('');
  return `
  <div style="font-family:Arial,sans-serif;max-width:620px;margin:auto">
    <h2 style="color:#0b3d91">FaceTrace – Composite Sketch Report</h2>
    <p><b>Case:</b> ${escapeHtml(d.caseNo)}<br><b>Submitted:</b> ${escapeHtml(d.submittedAt)}<br><b>Submitted by:</b> @${escapeHtml(d.username)}</p>
    <img src="cid:facetrace-sketch" alt="Composite sketch" style="max-width:100%;border:1px solid #ccc"/>
    <h3>Reporter</h3>
    <p>${escapeHtml(d.reporterName)} ${d.reporterContact ? '(' + escapeHtml(d.reporterContact) + ')' : ''}<br>
    Station: ${escapeHtml(d.station || '-')}<br>External case: ${escapeHtml(d.externalCase || '-')}</p>
    <h3>Crime scene</h3>
    <p>${escapeHtml(d.crimeScene || '-')} ${d.crimeType ? '· ' + escapeHtml(d.crimeType) : ''}<br>${escapeHtml(d.crimeDetails || '')}</p>
    <h3>Features</h3><table>${rows}</table>
    <h3>Notes</h3><p>${escapeHtml(d.notes || '-')}</p>
  </div>`;
}

function buildReportEmailText(d) {
  return [
    `FaceTrace – Composite Sketch Report`,
    `Case: ${d.caseNo}`,
    `Submitted: ${d.submittedAt}`,
    `Submitted by: @${d.username}`,
    `Reporter: ${d.reporterName} ${d.reporterContact || ''}`,
    `Station: ${d.station || '-'}`,
    `External case: ${d.externalCase || '-'}`,
    `Crime scene: ${d.crimeScene || '-'} ${d.crimeType || ''}`,
    `Crime details: ${d.crimeDetails || '-'}`,
    '',
    ...d.attrList.map(([k, v]) => `${k}: ${v}`),
    '',
    `Notes: ${d.notes || '-'}`,
  ].join('\n');
}
// ⬆⬆⬆  END OF REPLACEABLE EMAIL TEMPLATE FUNCTIONS  ⬆⬆⬆

// Rate limit: 5 reports / 10 minutes / IP
const reportHits = new Map();
function reportRateLimited(req) {
  const ip = (req.headers['x-forwarded-for'] || req.ip || 'unknown').toString().split(',')[0].trim();
  const now = Date.now();
  const windowMs = 10 * 60 * 1000;
  const hits = (reportHits.get(ip) || []).filter((t) => now - t < windowMs);
  if (hits.length >= 5) {
    reportHits.set(ip, hits);
    return true;
  }
  hits.push(now);
  reportHits.set(ip, hits);
  return false;
}

// ───────────────────────────────────────────────────────────────
//  ROUTE: Submit report  → saved in DB first (pending approval), then e-mailed
// ───────────────────────────────────────────────────────────────
app.post('/api/submit-report', requireUser, async (req, res) => {
  try {
    console.log('\n📨 POST /api/submit-report');

    if (reportRateLimited(req)) {
      return res.status(429).json({ success: false, error: 'Too many reports submitted. Please wait a few minutes and try again.' });
    }

    const {
      imageUrl,
      reporterContact = '',
      station = '',
      externalCase = '',
      notes = '',
      attributes = {},
      description = '',
      additionalPrompt = '',
      crimeScene = '',
      crimeType = '',
      crimeDate = '',
      crimeDetails = '',
    } = req.body || {};

    if (!imageUrl || typeof imageUrl !== 'string' || !isAllowedImageUrl(imageUrl)) {
      return res.status(400).json({ success: false, error: 'A valid sketch image URL is required.' });
    }

    const caseNo = makeCaseNumber();
    const attrs = cleanAttrs(attributes);
    const signature = sketchSignature({
      attributes: attrs,
      description: clip(description, 3000),
      additionalPrompt: clip(additionalPrompt, 2000),
    });

    // Same sketch already reported by this user?
    const dup = await Report.findOne({
      ownerId: req.user.id,
      $or: [{ imageUrl }, { signature }],
    }).lean();
    if (dup) {
      return res.status(409).json({
        success: false,
        alreadyReported: true,
        caseNumber: dup.caseNumber,
        approved: !!dup.isOnline,
        error: `Already reported by you (Case ${dup.caseNumber}, ${dup.isOnline ? 'approved' : 'pending approval'}).`,
      });
    }

    // 1) SAVE IN DATABASE – always pending until an admin approves it
    const report = await Report.create({
      caseNumber: caseNo,
      imageUrl,
      attributes: attrs,
      signature,
      description: clip(description, 3000),
      additionalPrompt: clip(additionalPrompt, 2000),
      ownerId: req.user.id,
      ownerName: req.user.name,
      reporterName: req.user.name,
      reporterContact: clip(reporterContact, 120),
      station: clip(station, 160),
      externalCase: clip(externalCase, 80),
      notes: clip(notes, 2000),
      crimeScene: clip(crimeScene, 200),
      crimeType: clip(crimeType, 80),
      crimeDate: toDateOrUndefined(crimeDate),
      crimeDetails: clip(crimeDetails, 3000),
      isOnline: false,
    });
    console.log(`💾 Report ${caseNo} saved by ${req.user.name} (pending approval)`);

    // 2) E-MAIL IT (a mail problem must not lose the saved report)
    let emailSent = false;
    let emailError = '';
    try {
      const imgRes = await axios.get(imageUrl, {
        responseType: 'arraybuffer',
        timeout: 30_000,
        maxContentLength: 15 * 1024 * 1024,
      });
      const contentType = (imgRes.headers['content-type'] || 'image/png').split(';')[0];
      const ext = contentType.includes('jpeg') ? 'jpg' : contentType.includes('webp') ? 'webp' : 'png';
      const imageBuffer = Buffer.from(imgRes.data);
      const fileName = `composite-sketch-${caseNo}.${ext}`;

      const submittedAt =
        new Date().toLocaleString('en-GB', {
          timeZone: 'Asia/Karachi',
          day: '2-digit', month: 'short', year: 'numeric',
          hour: '2-digit', minute: '2-digit', hour12: true,
        }) + ' (PKT)';

      const attrList = [];
      for (const [key, label] of Object.entries(ATTR_LABELS)) {
        if (attrs[key]) attrList.push([label, attrs[key]]);
      }

      const data = {
        caseNo, fileName, submittedAt,
        username: req.user.name,
        reporterName: report.reporterName,
        reporterContact: report.reporterContact,
        station: report.station,
        externalCase: report.externalCase,
        notes: report.notes,
        description: report.description,
        additionalPrompt: report.additionalPrompt,
        crimeScene: report.crimeScene,
        crimeType: report.crimeType,
        crimeDetails: report.crimeDetails,
        attrList,
      };

      const transporter = createMailTransporter();
      const looksLikeEmail = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(data.reporterContact);

      const info = await transporter.sendMail({
        from: `"FaceTrace Forensic System" <${SMTP_USER}>`,
        to: REPORT_TO,
        ...(looksLikeEmail ? { replyTo: data.reporterContact } : {}),
        subject: `[FaceTrace] Composite Sketch Report – ${caseNo}`,
        text: buildReportEmailText(data),
        html: buildReportEmailHtml(data),
        attachments: [{ filename: fileName, content: imageBuffer, contentType, cid: 'facetrace-sketch' }],
      });

      emailSent = true;
      await Report.updateOne({ _id: report._id }, { emailSent: true });
      console.log(`✅ Report ${caseNo} e-mailed to ${REPORT_TO} (${info.messageId})`);
    } catch (mailErr) {
      emailError = mailErr.code === 'EAUTH'
        ? 'E-mail login failed. Check SMTP_USER / SMTP_PASS in .env.'
        : mailErr.message;
      console.error('⚠️ E-mail step failed:', emailError);
    }

    return res.status(200).json({
      success: true,
      caseNumber: caseNo,
      isOnline: report.isOnline,
      approved: report.isOnline,
      submittedBy: req.user.name,
      emailSent,
      ...(emailError ? { emailError } : {}),
      message: emailSent ? 'Report saved and e-mailed' : 'Report saved (e-mail could not be sent)',
    });
  } catch (err) {
    console.error('❌ /api/submit-report error:', err.message);
    return res.status(500).json({ success: false, error: err.message || 'Failed to save the report. Please try again.' });
  }
});

// ───────────────────────────────────────────────────────────────
//  MISC
// ───────────────────────────────────────────────────────────────
app.get('/api/ai-link', (req, res) => {
  const link = process.env.AI_LINK;
  if (!link) {
    return res.status(500).json({ success: false, message: 'AI_LINK is not configured on the server' });
  }
  return res.status(200).json({ success: true, url: link });
});

app.get('/api/health', (_req, res) => {
  res.status(200).json({
    success: true,
    message: 'FaceTrace API is running',
    timestamp: new Date().toISOString(),
    openaiConfigured: !!process.env.OPENAI_API_KEY,
    cloudinaryConfigured: !!(process.env.CLOUDINARY_CLOUD_NAME && process.env.CLOUDINARY_API_KEY),
    emailConfigured: !!(SMTP_USER && SMTP_PASS),
    dbState: mongoose.connection.readyState, // 1 = connected
    modelsToTry: IMAGE_MODELS,
  });
});

app.get('/api/email-check', async (_req, res) => {
  try {
    const transporter = createMailTransporter();
    await transporter.verify();
    res.status(200).json({ success: true, user: SMTP_USER, message: 'SMTP login OK' });
  } catch (err) {
    res.status(500).json({ success: false, user: SMTP_USER, error: err.message });
  }
});

// ───────────────────────────────────────────────────────────────
//  DATABASE & SERVER START
// ───────────────────────────────────────────────────────────────
mongoose
  .connect(DB)
  .then(() => console.log('✅ MongoDB connection successful'))
  .catch((e) => console.log('❌ MongoDB error:', e.message));

if (process.env.VERCEL) {
  module.exports = app;
} else {
  app.listen(PORT, '0.0.0.0', () => {
    console.log(`✅ Server running on port ${PORT}`);
    console.log(`📡 Health   : GET   /api/health`);
    console.log(`👤 Me       : GET   /api/me`);
    console.log(`🖼️  Sketch   : POST  /api/generate-sketch   (auto-saves + matches)`);
    console.log(`🚔 Report   : POST  /api/submit-report     (saves in DB + e-mail)`);
    console.log(`📁 Records  : GET   /api/records[?mine=true] , /api/records/:id`);
    console.log(`💾 Sketches : GET   /api/saved-sketches , /:id/matches , /:id/matches/:recordId`);
    console.log('');
  });
}