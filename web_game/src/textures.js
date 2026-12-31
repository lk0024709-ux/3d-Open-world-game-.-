import * as THREE from 'three';

function hash2(x, y, seed) {
  let h = (x * 374761393 + y * 668265263 + seed * 1442695041) | 0;
  h = ((h ^ (h >> 13)) * 1274126177) | 0;
  return ((h ^ (h >> 16)) >>> 0) / 4294967295;
}

function tileableNoise(u, v, cells, seed) {
  const x = u * cells;
  const y = v * cells;
  const ix = Math.floor(x);
  const iy = Math.floor(y);
  const fx = x - ix;
  const fy = y - iy;
  const sx = fx * fx * (3 - 2 * fx);
  const sy = fy * fy * (3 - 2 * fy);
  const x0 = ((ix % cells) + cells) % cells;
  const x1 = (x0 + 1) % cells;
  const y0 = ((iy % cells) + cells) % cells;
  const y1 = (y0 + 1) % cells;
  const a = hash2(x0, y0, seed);
  const b = hash2(x1, y0, seed);
  const c = hash2(x0, y1, seed);
  const d = hash2(x1, y1, seed);
  return (a * (1 - sx) + b * sx) * (1 - sy) + (c * (1 - sx) + d * sx) * sy;
}

function fbmTileable(u, v, baseCells, octaves, seed) {
  let sum = 0;
  let amp = 0.5;
  let norm = 0;
  let cells = baseCells;
  for (let i = 0; i < octaves; i++) {
    sum += amp * tileableNoise(u, v, cells, seed + i * 37);
    norm += amp;
    amp *= 0.5;
    cells *= 2;
  }
  return sum / norm;
}

function makeFieldTextures(size, baseCells, octaves, seed, colA, colB, bumpStrength) {
  const hmap = new Float32Array(size * size);
  const cData = new Uint8Array(size * size * 4);
  for (let y = 0; y < size; y++) {
    const v = y / size;
    for (let x = 0; x < size; x++) {
      const u = x / size;
      const t = fbmTileable(u, v, baseCells, octaves, seed);
      hmap[y * size + x] = t;
      const i = (y * size + x) * 4;
      cData[i + 0] = Math.round((colA[0] + (colB[0] - colA[0]) * t) * 255);
      cData[i + 1] = Math.round((colA[1] + (colB[1] - colA[1]) * t) * 255);
      cData[i + 2] = Math.round((colA[2] + (colB[2] - colA[2]) * t) * 255);
      cData[i + 3] = 255;
    }
  }
  const nData = heightToNormal(size, hmap, bumpStrength);
  const albedo = new THREE.DataTexture(cData, size, size, THREE.RGBAFormat);
  albedo.wrapS = albedo.wrapT = THREE.RepeatWrapping;
  albedo.colorSpace = THREE.SRGBColorSpace;
  albedo.generateMipmaps = true;
  albedo.minFilter = THREE.LinearMipmapLinearFilter;
  albedo.needsUpdate = true;

  const normal = new THREE.DataTexture(nData, size, size, THREE.RGBAFormat);
  normal.wrapS = normal.wrapT = THREE.RepeatWrapping;
  normal.generateMipmaps = true;
  normal.minFilter = THREE.LinearMipmapLinearFilter;
  normal.needsUpdate = true;

  return { albedo, normal };
}

function heightToNormal(size, hmap, strength) {
  const out = new Uint8Array(size * size * 4);
  const at = (x, y) => hmap[((y % size + size) % size) * size + ((x % size + size) % size)];
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const dx = (at(x + 1, y) - at(x - 1, y)) * strength;
      const dy = (at(x, y + 1) - at(x, y - 1)) * strength;
      let nx = -dx, ny = -dy, nz = 1;
      const len = Math.hypot(nx, ny, nz);
      nx /= len; ny /= len; nz /= len;
      const i = (y * size + x) * 4;
      out[i + 0] = Math.round((nx * 0.5 + 0.5) * 255);
      out[i + 1] = Math.round((ny * 0.5 + 0.5) * 255);
      out[i + 2] = Math.round((nz * 0.5 + 0.5) * 255);
      out[i + 3] = 255;
    }
  }
  return out;
}

function makeStonePavers(size) {
  const hmap = new Float32Array(size * size);
  const cData = new Uint8Array(size * size * 4);
  const tile = size / 4;
  for (let y = 0; y < size; y++) {
    const row = Math.floor(y / tile);
    const gy = y % tile;
    for (let x = 0; x < size; x++) {
      const ox = (x + (row % 2) * (tile >> 1)) % size;
      const colI = Math.floor(ox / tile);
      const gx = ox % tile;
      const mortar = gx < 3 || gy < 3;
      const grit = fbmTileable(x / size, y / size, 8, 3, 808) * 0.08;
      const tone = 0.25 + ((colI * 7 + row * 13) % 5) * 0.018 + grit;
      const i = (y * size + x) * 4;
      if (mortar) {
        cData[i] = 36; cData[i + 1] = 38; cData[i + 2] = 42; cData[i + 3] = 255;
        hmap[y * size + x] = 0.18;
      } else {
        cData[i] = Math.round(tone * 255);
        cData[i + 1] = Math.round((tone + 0.01) * 255);
        cData[i + 2] = Math.round((tone + 0.025) * 255);
        cData[i + 3] = 255;
        hmap[y * size + x] = 0.72 + grit;
      }
    }
  }
  const albedo = new THREE.DataTexture(cData, size, size, THREE.RGBAFormat);
  albedo.wrapS = albedo.wrapT = THREE.RepeatWrapping;
  albedo.colorSpace = THREE.SRGBColorSpace;
  albedo.generateMipmaps = true;
  albedo.needsUpdate = true;
  const normal = new THREE.DataTexture(heightToNormal(size, hmap, 3.0), size, size, THREE.RGBAFormat);
  normal.wrapS = normal.wrapT = THREE.RepeatWrapping;
  normal.generateMipmaps = true;
  normal.needsUpdate = true;
  return { albedo, normal };
}

function makeWeatheredPlanks(size) {
  const hmap = new Float32Array(size * size);
  const cData = new Uint8Array(size * size * 4);
  const plankH = size / 4;
  for (let y = 0; y < size; y++) {
    const row = Math.floor(y / plankH);
    const gy = y % plankH;
    for (let x = 0; x < size; x++) {
      const grain = fbmTileable(x / size, (y / size) * 4, 8, 3, 1212);
      const moss = fbmTileable(x / size, y / size, 6, 3, 1313);
      let r = 0.24 + 0.14 * grain;
      let g = 0.16 + 0.11 * grain;
      let b = 0.10 + 0.08 * grain;
      if (row % 2 === 1) { r *= 0.9; g *= 0.9; b *= 0.9; }
      if (moss > 0.62 && (x < 34 || x > size - 34)) {
        const k = Math.min(0.75, (moss - 0.62) * 2.5);
        r = r * (1 - k) + 0.16 * k;
        g = g * (1 - k) + 0.28 * k;
        b = b * (1 - k) + 0.10 * k;
      }
      let h = 0.6 + grain * 0.25;
      if (gy < 3 || gy > plankH - 3) {
        r *= 0.45; g *= 0.45; b *= 0.45;
        h = 0.15;
      }
      const i = (y * size + x) * 4;
      cData[i] = Math.round(r * 255);
      cData[i + 1] = Math.round(g * 255);
      cData[i + 2] = Math.round(b * 255);
      cData[i + 3] = 255;
      hmap[y * size + x] = h;
    }
  }
  const albedo = new THREE.DataTexture(cData, size, size, THREE.RGBAFormat);
  albedo.wrapS = albedo.wrapT = THREE.RepeatWrapping;
  albedo.colorSpace = THREE.SRGBColorSpace;
  albedo.generateMipmaps = true;
  albedo.needsUpdate = true;
  const normal = new THREE.DataTexture(heightToNormal(size, hmap, 3.2), size, size, THREE.RGBAFormat);
  normal.wrapS = normal.wrapT = THREE.RepeatWrapping;
  normal.generateMipmaps = true;
  normal.needsUpdate = true;
  return { albedo, normal };
}

function makeCanvasTex(size, drawFn) {
  const c = document.createElement('canvas');
  c.width = size; c.height = size;
  const ctx = c.getContext('2d');
  drawFn(ctx, size);
  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.needsUpdate = true;
  return tex;
}

export function createWorldTextures() {
  const grass = makeFieldTextures(256, 8, 4, 101, [0.14, 0.24, 0.10], [0.24, 0.36, 0.15], 2.2);
  const rock = makeFieldTextures(256, 6, 4, 202, [0.20, 0.19, 0.18], [0.42, 0.40, 0.38], 4.0);
  const snow = makeFieldTextures(256, 5, 3, 303, [0.48, 0.53, 0.60], [0.66, 0.71, 0.78], 1.6);
  const asphalt = makeFieldTextures(256, 24, 3, 404, [0.10, 0.11, 0.12], [0.18, 0.19, 0.21], 2.6);
  const water = makeFieldTextures(256, 8, 4, 707, [0.2, 0.4, 0.6], [0.5, 0.7, 0.9], 2.8);
  const bark = makeFieldTextures(128, 12, 3, 909, [0.16, 0.11, 0.07], [0.28, 0.19, 0.12], 3.0);
  const stone = makeStonePavers(256);
  const planks = makeWeatheredPlanks(256);

  const pineBranch = makeCanvasTex(128, (ctx, s) => {
    ctx.clearRect(0, 0, s, s);
    ctx.strokeStyle = '#3a2717';
    ctx.lineWidth = 5;
    ctx.beginPath(); ctx.moveTo(s / 2, s); ctx.lineTo(s / 2, 12); ctx.stroke();
    for (let y = 14; y < s - 6; y += 4) {
      const t = y / s;
      const w = (0.14 + 0.40 * t) * s * 0.5;
      for (let side of [-1, 1]) {
        ctx.strokeStyle = y % 8 === 0 ? '#1b471d' : '#255c24';
        ctx.lineWidth = 2.6;
        ctx.beginPath();
        ctx.moveTo(s / 2, y);
        ctx.lineTo(s / 2 + side * w, y + 8);
        ctx.stroke();
      }
    }
  });

  const grassTuft = makeCanvasTex(128, (ctx, s) => {
    ctx.clearRect(0, 0, s, s);
    const blades = [[28, 12, 92], [48, 36, 118], [64, 68, 124], [82, 96, 112], [102, 118, 86]];
    for (const [x0, tip, h] of blades) {
      const grad = ctx.createLinearGradient(0, s, 0, s - h);
      grad.addColorStop(0, '#213f18');
      grad.addColorStop(1, '#4b7328');
      ctx.fillStyle = grad;
      ctx.beginPath();
      ctx.moveTo(x0 - 4, s);
      ctx.quadraticCurveTo(x0, s - h * 0.6, tip, s - h);
      ctx.quadraticCurveTo(x0 + 3, s - h * 0.5, x0 + 4, s);
      ctx.fill();
    }
  });

  const flowerTuft = makeCanvasTex(128, (ctx, s) => {
    ctx.drawImage(grassTuft.image, 0, 0);
    const blooms = [[38, 28, '#935ad0'], [66, 18, '#b46bd8'], [92, 34, '#e6e0c2']];
    for (const [bx, by, col] of blooms) {
      ctx.fillStyle = col;
      ctx.beginPath(); ctx.ellipse(bx, by, 7, 13, 0, 0, Math.PI * 2); ctx.fill();
    }
  });

  const broadleaf = makeCanvasTex(128, (ctx, s) => {
    ctx.clearRect(0, 0, s, s);
    ctx.fillStyle = '#1f541d';
    ctx.beginPath();
    ctx.ellipse(s / 2, s * 0.52, s * 0.34, s * 0.45, 0, 0, Math.PI * 2);
    ctx.fill();
    ctx.globalCompositeOperation = 'destination-out';
    for (let i = 0; i < 4; i++) {
      const y = 32 + i * 20;
      ctx.fillRect(0, y, 28, 5);
      ctx.fillRect(s - 28, y + 6, 28, 5);
    }
    ctx.globalCompositeOperation = 'source-over';
    ctx.strokeStyle = '#386f27';
    ctx.lineWidth = 3;
    ctx.beginPath(); ctx.moveTo(s / 2, s); ctx.lineTo(s / 2, 10); ctx.stroke();
  });

  const heliconia = makeCanvasTex(128, (ctx, s) => {
    ctx.drawImage(grassTuft.image, 0, 0);
    for (let i = 0; i < 5; i++) {
      const y = 18 + i * 12;
      const dir = i % 2 === 0 ? -1 : 1;
      ctx.fillStyle = i % 2 === 0 ? '#d8381a' : '#ef7e24';
      ctx.beginPath();
      ctx.ellipse(s / 2 + dir * 10, y, 12, 5, dir * -0.35, 0, Math.PI * 2);
      ctx.fill();
    }
  });

  return {
    grass, rock, snow, asphalt, water, bark, stone, planks,
    pineBranch, grassTuft, flowerTuft, broadleaf, heliconia,
  };
}
