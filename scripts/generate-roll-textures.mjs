import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const outDir = path.resolve(__dirname, "../addon/ForeverRoll/Textures");

const SIZE = 128;

function clamp01(v) {
  return v < 0 ? 0 : v > 1 ? 1 : v;
}

function smoothstep(edge0, edge1, x) {
  const t = clamp01((x - edge0) / (edge1 - edge0));
  return t * t * (3 - 2 * t);
}

function writeTGA(filePath, width, height, pixelFn) {
  const header = Buffer.alloc(18, 0);
  header[2] = 2; // Uncompressed true-color
  header.writeUInt16LE(width, 12);
  header.writeUInt16LE(height, 14);
  header[16] = 32; // 32-bit BGRA
  header[17] = 0x08; // 8-bit alpha, bottom-left origin

  const data = Buffer.alloc(width * height * 4);
  for (let y = 0; y < height; y++) {
    // Bottom-left origin in TGA: row 0 is bottom
    const ny = (y + 0.5) / height * 2 - 1;
    for (let x = 0; x < width; x++) {
      const nx = (x + 0.5) / width * 2 - 1;
      const [r, g, b, a] = pixelFn(nx, ny);
      const idx = (y * width + x) * 4;
      data[idx + 0] = Math.round(clamp01(b) * 255);
      data[idx + 1] = Math.round(clamp01(g) * 255);
      data[idx + 2] = Math.round(clamp01(r) * 255);
      data[idx + 3] = Math.round(clamp01(a) * 255);
    }
  }

  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  fs.writeFileSync(filePath, Buffer.concat([header, data]));
}

// Distance to line segment in 2D
function distToSegment(px, py, ax, ay, bx, by) {
  const vx = bx - ax;
  const vy = by - ay;
  const wx = px - ax;
  const wy = py - ay;
  const c1 = vx * wx + vy * wy;
  if (c1 <= 0) return Math.hypot(px - ax, py - ay);
  const c2 = vx * vx + vy * vy;
  if (c2 <= c1) return Math.hypot(px - bx, py - by);
  const b = c1 / c2;
  return Math.hypot(px - (ax + b * vx), py - (ay + b * vy));
}

// Polygon signed distance (regular N-gon, radius R, rotated by rot)
function regularPolyDist(px, py, sides, radius, rot = 0) {
  const angle = Math.atan2(py, px) - rot;
  const sector = (2 * Math.PI) / sides;
  const a = ((angle % sector) + sector) % sector - sector / 2;
  const r = Math.hypot(px, py);
  return r * Math.cos(a) - radius * Math.cos(sector / 2);
}

// 1. d100_body.tga: Faceted decagonal/polyhedral die body (white/silver for SetVertexColor)
function generateBody() {
  const outerR = 0.86;
  const innerR = 0.50;
  const sides = 10;
  const rot = Math.PI / sides;

  // Precompute vertices
  const outerVerts = [];
  const innerVerts = [];
  for (let i = 0; i < sides; i++) {
    const ao = (i * 2 * Math.PI) / sides + rot;
    const ai = ao + Math.PI / sides;
    outerVerts.push([Math.cos(ao) * outerR, Math.sin(ao) * outerR]);
    innerVerts.push([Math.cos(ai) * innerR, Math.sin(ai) * innerR]);
  }

  writeTGA(path.join(outDir, "d100_body.tga"), SIZE, SIZE, (x, y) => {
    const dOuter = regularPolyDist(x, y, sides, outerR, rot);
    const alpha = 1 - smoothstep(-0.025, 0.025, dOuter);
    if (alpha <= 0.001) return [0, 0, 0, 0];

    const r = Math.hypot(x, y);
    const dInner = regularPolyDist(x, y, sides, innerR, rot + Math.PI / sides);

    // Directional top-left highlight for 3D bevel feel
    const light = clamp01(0.74 - x * 0.16 + y * 0.22);

    // Facet edge lines
    let minEdge = 10;
    minEdge = Math.min(minEdge, Math.abs(dInner));
    for (let i = 0; i < sides; i++) {
      const ov = outerVerts[i];
      const iv1 = innerVerts[i];
      const iv2 = innerVerts[(i + sides - 1) % sides];
      minEdge = Math.min(minEdge, distToSegment(x, y, ov[0], ov[1], iv1[0], iv1[1]));
      minEdge = Math.min(minEdge, distToSegment(x, y, ov[0], ov[1], iv2[0], iv2[1]));
    }

    const edgeFactor = smoothstep(0.010, 0.036, minEdge);
    const rimFactor = smoothstep(-0.085, -0.010, dOuter);

    // Deeper center table so white/green/gold numbers pop with high contrast
    const centerMask = 1 - smoothstep(-0.03, 0.03, dInner);
    let shade = light * (0.88 + 0.12 * (1 - r / outerR));
    shade = shade * (1 - centerMask * 0.36);
    shade = shade * (0.48 + 0.52 * edgeFactor);
    shade = shade * (1 - rimFactor * 0.42);

    const val = clamp01(shade);
    return [val, val, Math.min(1, val * 1.03), alpha];
  });
}

// 2. d100_ring.tga: Segmented arcane/tick outer ring
function generateRing() {
  writeTGA(path.join(outDir, "d100_ring.tga"), SIZE, SIZE, (x, y) => {
    const r = Math.hypot(x, y);
    const angle = Math.atan2(y, x);

    // Outer thin ring
    const ring1 = 1 - smoothstep(0.012, 0.032, Math.abs(r - 0.90));
    // Segmented inner ticks (20 segments)
    const seg = Math.abs(Math.sin(angle * 10));
    const segMask = smoothstep(0.28, 0.45, seg);
    const ring2 = (1 - smoothstep(0.015, 0.038, Math.abs(r - 0.80))) * segMask;

    // 4 cardinal diamond accents
    const card = Math.pow(Math.max(Math.abs(Math.cos(angle * 2)), 0), 16);
    const cardRing = (1 - smoothstep(0.02, 0.05, Math.abs(r - 0.90))) * card;

    const a = clamp01(ring1 * 0.65 + ring2 * 0.85 + cardRing * 0.95);
    return [1, 1, 1, a];
  });
}

// 3. d100_glow.tga: Soft radial glow halo
function generateGlow() {
  writeTGA(path.join(outDir, "d100_glow.tga"), SIZE, SIZE, (x, y) => {
    const r = Math.hypot(x, y);
    const falloff = clamp01(1 - r);
    const a = Math.pow(falloff, 2.1) * 0.95;
    return [1, 1, 1, a];
  });
}

generateBody();
generateRing();
generateGlow();
console.log("Generated d100 TGA textures in:", outDir);
