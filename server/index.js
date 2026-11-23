// ═══════════════════════════════════════════════════════════════
//  FaceTrace – index.js  (ALL APIs in this one file)
//  New in this version:
//   • Reports are saved in MongoDB (Report model) with isOnline (default false)
//   • Every generated sketch is auto-saved (SavedSketch model)
//   • Sketch → matched against previous reports (attribute similarity)
//   • Photo upload → AI describes visible features → matched against reports
//   • Records list/detail with filters, saved-sketch list/delete
// ═══════════════════════════════════════════════════════════════
console.log('');
console.log('******* Face Trace Server Side *******');
console.log('');
require('dotenv').config();

const express = require('express');
const mongoose = require('mongoose');
const axios = require('axios');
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
// SMTP now comes from .env (SMTP_USER, SMTP_PASS, REPORT_TO).
const SMTP_USER = process.env.SMTP_USER || '';
const SMTP_PASS = process.env.SMTP_PASS || '';
const REPORT_TO = process.env.REPORT_TO || SMTP_USER;

// false = sketches/photos are matched against ALL saved reports
// true  = only against reports whose Online switch is ON
const MATCH_ONLY_ONLINE = process.env.MATCH_ONLY_ONLINE === 'true';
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
    isOnline: { type: Boolean, default: false, index: true }, // default OFF
    emailSent: { type: Boolean, default: false },
  },
  { timestamps: true, minimize: false }
);
const Report = mongoose.models.Report || mongoose.model('Report', reportSchema);

const sketchSchema = new mongoose.Schema(
  {
    imageUrl: String,
    attributes: { type: mongoose.Schema.Types.Mixed, default: {} },
    description: { type: String, default: '' },
    additionalPrompt: { type: String, default: '' },
    topMatchScore: { type: Number, default: 0 },
  },
  { timestamps: true, minimize: false }
);
const SavedSketch =
  mongoose.models.SavedSketch || mongoose.model('SavedSketch', sketchSchema);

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

// What the API returns for a record (edit here to expose/hide fields).
function publicRecord(r, extra = {}) {
  return {
    id: String(r._id),
    caseNumber: r.caseNumber,
    imageUrl: r.imageUrl,
    attributes: r.attributes || {},
    description: r.description || '',
    additionalPrompt: r.additionalPrompt || '',
    station: r.station || '',
    externalCase: r.externalCase || '',
    notes: r.notes || '',
    isOnline: !!r.isOnline,
    createdAt: r.createdAt,
    // reporterName / reporterContact are intentionally NOT returned.
    ...extra,
  };
}

async function findMatches(attributes, { minScore, limit = 5 } = {}) {
  const attrs = cleanAttrs(attributes);
  if (Object.keys(attrs).length < MIN_ATTRS_COMPARED) return [];

  const filter = MATCH_ONLY_ONLINE ? { isOnline: true } : {};
  const records = await Report.find(filter)
    .sort({ createdAt: -1 })
    .limit(1000)
    .lean();

  const out = [];
  for (const r of records) {
    const s = scoreAttributes(attrs, r.attributes || {});
    if (!s || s.score < minScore) continue;
    out.push(
      publicRecord(r, {
        score: Math.round(s.score * 100) / 100,
        comparedCount: s.compared,
        matchedFields: s.matchedFields,
      })
    );
  }
  out.sort((x, y) => y.score - x.score);
  return out.slice(0, limit);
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
app.post('/api/generate-sketch', async (req, res) => {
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

    // ── Auto-save + match against previous records.
    //    A failure here must never lose the generated sketch.
    let sketchId = null;
    let matches = [];
    try {
      const saved = await SavedSketch.create({
        imageUrl,
        attributes: attrs,
        description: clip(description, 3000),
        additionalPrompt: clip(additionalPrompt, 2000),
      });
      sketchId = String(saved._id);

      matches = await findMatches(attrs, { minScore: SKETCH_MATCH_MIN_SCORE, limit: 5 });
      if (matches.length) {
        await SavedSketch.updateOne({ _id: saved._id }, { topMatchScore: matches[0].score });
      }
      console.log(`💾 Sketch saved (${sketchId}), ${matches.length} possible match(es)`);
    } catch (dbErr) {
      console.error('⚠️ Auto-save / match failed:', dbErr.message);
    }

    return res.status(200).json({
      success: true,
      imageUrl,
      sketchId,
      matches,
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
//  SAVED SKETCHES
// ───────────────────────────────────────────────────────────────
app.get('/api/saved-sketches', async (_req, res) => {
  try {
    const list = await SavedSketch.find().sort({ createdAt: -1 }).limit(200).lean();
    res.json({
      success: true,
      sketches: list.map((s) => ({
        id: String(s._id),
        imageUrl: s.imageUrl,
        attributes: s.attributes || {},
        description: s.description || '',
        additionalPrompt: s.additionalPrompt || '',
        topMatchScore: s.topMatchScore || 0,
        createdAt: s.createdAt,
      })),
    });
  } catch (err) {
    res.status(500).json({ success: false, error: err.message });
  }
});

// Re-check one saved sketch against the records (they may have grown).
app.get('/api/saved-sketches/:id/matches', async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid sketch id' });
    }
    const s = await SavedSketch.findById(req.params.id).lean();
    if (!s) return res.status(404).json({ success: false, error: 'Sketch not found' });

    const matches = await findMatches(s.attributes, { minScore: SKETCH_MATCH_MIN_SCORE, limit: 5 });
    res.json({ success: true, matches });
  } catch (err) {
    res.status(500).json({ success: false, error: err.message });
  }
});

app.delete('/api/saved-sketches/:id', async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid sketch id' });
    }
    await SavedSketch.deleteOne({ _id: req.params.id });
    res.json({ success: true, message: 'Sketch deleted' });
  } catch (err) {
    res.status(500).json({ success: false, error: err.message });
  }
});

// ───────────────────────────────────────────────────────────────
//  CRIMINAL RECORDS  (only reports with Online = true are listed)
// ───────────────────────────────────────────────────────────────
// GET /api/records?gender=Male&ageGroup=Adult…&q=text&page=1&limit=30
app.get('/api/records', async (req, res) => {
  try {
    const filter = { isOnline: true };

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
      ];
    }

    const limit = Math.min(parseInt(req.query.limit, 10) || 30, 100);
    const page = Math.max(parseInt(req.query.page, 10) || 1, 1);

    const [records, total] = await Promise.all([
      Report.find(filter).sort({ createdAt: -1 }).skip((page - 1) * limit).limit(limit).lean(),
      Report.countDocuments(filter),
    ]);

    res.json({ success: true, total, page, records: records.map((r) => publicRecord(r)) });
  } catch (err) {
    console.error('❌ /api/records error:', err.message);
    res.status(500).json({ success: false, error: err.message });
  }
});

app.get('/api/records/:id', async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid record id' });
    }
    const r = await Report.findById(req.params.id).lean();
    if (!r || (MATCH_ONLY_ONLINE && !r.isOnline)) {
      return res.status(404).json({ success: false, error: 'Record not found' });
    }
    res.json({ success: true, record: publicRecord(r) });
  } catch (err) {
    res.status(500).json({ success: false, error: err.message });
  }
});

// Turn a report Online/Offline later. Needs the case number as a simple guard.
app.patch('/api/records/:id/online', async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid record id' });
    }
    const { isOnline, caseNumber } = req.body || {};
    const r = await Report.findById(req.params.id);
    if (!r || r.caseNumber !== String(caseNumber || '')) {
      return res.status(404).json({ success: false, error: 'Record not found or case number mismatch' });
    }
    r.isOnline = toBool(isOnline);
    await r.save();
    res.json({ success: true, isOnline: r.isOnline });
  } catch (err) {
    res.status(500).json({ success: false, error: err.message });
  }
});

// ───────────────────────────────────────────────────────────────
//  PHOTO MATCH  – upload a photo, find similar records
//  The AI only DESCRIBES visible features (it does not identify
//  anyone); those features are compared with saved reports.
//  The photo itself is not stored.
// ───────────────────────────────────────────────────────────────
async function describePhoto(base64, mimeType) {
  const OPENAI_KEY = process.env.OPENAI_API_KEY;
  if (!OPENAI_KEY) throw new Error('OPENAI_API_KEY is not set in .env file');

  const system =
    'You describe the visible physical features of a face in a photo for a police composite database. ' +
    'Never identify or name the person. Answer with ONE JSON object only. ' +
    'Use ONLY these keys and, for each key, ONLY one of the listed values. ' +
    'Leave out any key you cannot judge reliably from the photo.\n' +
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
            { type: 'image_url', image_url: { url: `data:${mimeType};base64,${base64}` } },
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

app.post('/api/match-photo', async (req, res) => {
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

    const matches = await findMatches(attributes, { minScore: PHOTO_MATCH_MIN_SCORE, limit: 10 });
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

// ⬇⬇⬇  PASTE YOUR EXISTING  buildReportEmailHtml(d)  AND  ⬇⬇⬇
// ⬇⬇⬇  buildReportEmailText(d)  FUNCTIONS HERE, UNCHANGED  ⬇⬇⬇
// (They only use the `d` object built below, which has the same shape as before.)
// function buildReportEmailHtml(d) { … }
// function buildReportEmailText(d) { … }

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
//  ROUTE: Submit report  → saved in DB first, then e-mailed
// ───────────────────────────────────────────────────────────────
app.post('/api/submit-report', async (req, res) => {
  try {
    console.log('\n📨 POST /api/submit-report');

    if (reportRateLimited(req)) {
      return res.status(429).json({ success: false, error: 'Too many reports submitted. Please wait a few minutes and try again.' });
    }

    const {
      imageUrl,
      reporterName = '',
      reporterContact = '',
      station = '',
      externalCase = '',
      notes = '',
      attributes = {},
      description = '',
      additionalPrompt = '',
      isOnline = false, // Online switch – default false
    } = req.body || {};

    if (!imageUrl || typeof imageUrl !== 'string' || !isAllowedImageUrl(imageUrl)) {
      return res.status(400).json({ success: false, error: 'A valid sketch image URL is required.' });
    }
    if (!String(reporterName).trim()) {
      return res.status(400).json({ success: false, error: 'Reporter name is required.' });
    }

    const caseNo = makeCaseNumber();
    const attrs = cleanAttrs(attributes);

    // 1) SAVE IN DATABASE
    const report = await Report.create({
      caseNumber: caseNo,
      imageUrl,
      attributes: attrs,
      description: clip(description, 3000),
      additionalPrompt: clip(additionalPrompt, 2000),
      reporterName: clip(reporterName, 120),
      reporterContact: clip(reporterContact, 120),
      station: clip(station, 160),
      externalCase: clip(externalCase, 80),
      notes: clip(notes, 2000),
      isOnline: toBool(isOnline),
    });
    console.log(`💾 Report ${caseNo} saved (online: ${report.isOnline})`);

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
        reporterName: report.reporterName,
        reporterContact: report.reporterContact,
        station: report.station,
        externalCase: report.externalCase,
        notes: report.notes,
        description: report.description,
        additionalPrompt: report.additionalPrompt,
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
    matchOnlyOnline: MATCH_ONLY_ONLINE,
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
    console.log(`🖼️  Sketch   : POST  /api/generate-sketch   (auto-saves + matches)`);
    console.log(`🚔 Report   : POST  /api/submit-report     (saves in DB + e-mail)`);
    console.log(`📁 Records  : GET   /api/records , /api/records/:id`);
    console.log(`📷 Photo    : POST  /api/match-photo`);
    console.log(`💾 Sketches : GET   /api/saved-sketches`);
    console.log('');
  });
}