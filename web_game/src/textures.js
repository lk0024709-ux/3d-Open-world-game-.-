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

function makeStonePavers(size) {
  const hmap = new Float32Array(size * size);
  const cData = new Uint8Array(size * size * 4);
  const wTile = size / 8;
  const hTile = size / 16;
  for (let y = 0; y < size; y++) {
    const row = Math.floor(y / hTile);
    const gy = y % hTile;
    for (let x = 0; x < size; x++) {
      const ox = (x + (row % 2) * (wTile >> 1)) % size;
      const colI = Math.floor(ox / wTile);
      const gx = ox % wTile;
      const mortar = gx < 2 || gy < 2;
      const grit = fbmTileable(x / size, y / size, 12, 3, 808) * 0.07;
      const tid = colI * 11 + row * 17;
      const tone = 0.29 + (tid % 7) * 0.015 + grit;
      const warm = ((tid * 3) % 5) * 0.006;
      const i = (y * size + x) * 4;
      if (mortar) {
        cData[i] = Math.round((0.22 + grit * 0.4) * 255);
        cData[i + 1] = Math.round((0.22 + grit * 0.4) * 255);
        cData[i + 2] = Math.round((0.23 + grit * 0.4) * 255);
        cData[i + 3] = 255;
        hmap[y * size + x] = 0.28;
      } else {
        cData[i] = Math.round((tone + warm) * 255);
        cData[i + 1] = Math.round((tone + 0.005) * 255);
        cData[i + 2] = Math.round((tone + 0.018 - warm * 0.5) * 255);
        cData[i + 3] = 255;
        hmap[y * size + x] = 0.70 + grit;
      }
    }
  }
  const albedo = new THREE.DataTexture(cData, size, size, THREE.RGBAFormat);
  albedo.wrapS = albedo.wrapT = THREE.RepeatWrapping;
  albedo.colorSpace = THREE.SRGBColorSpace;
  albedo.generateMipmaps = true;
  albedo.needsUpdate = true;
  const normal = new THREE.DataTexture(heightToNormal(size, hmap, 2.4), size, size, THREE.RGBAFormat);
  normal.wrapS = normal.wrapT = THREE.RepeatWrapping;
  normal.generateMipmaps = true;
  normal.needsUpdate = true;
  return { albedo, normal };
}

function makeSidewalk(size) {
  const hmap = new Float32Array(size * size);
  const cData = new Uint8Array(size * size * 4);
  const step = size / 4;
  for (let y = 0; y < size; y++) {
    const gy = y % step;
    for (let x = 0; x < size; x++) {
      const gx = x % step;
      const seam = gx < 2 || gy < 2;
      const g = (0.36 + fbmTileable(x / size, y / size, 10, 3, 841) * 0.09) * (seam ? 0.74 : 1.0);
      const i = (y * size + x) * 4;
      cData[i] = Math.round(g * 255);
      cData[i + 1] = Math.round(g * 0.99 * 255);
      cData[i + 2] = Math.round(g * 0.96 * 255);
      cData[i + 3] = 255;
      hmap[y * size + x] = seam ? 0.25 : 0.72;
    }
  }
  const albedo = new THREE.DataTexture(cData, size, size, THREE.RGBAFormat);
  albedo.wrapS = albedo.wrapT = THREE.RepeatWrapping;
  albedo.colorSpace = THREE.SRGBColorSpace;
  albedo.generateMipmaps = true;
  albedo.needsUpdate = true;
  const normal = new THREE.DataTexture(heightToNormal(size, hmap, 2.2), size, size, THREE.RGBAFormat);
  normal.wrapS = normal.wrapT = THREE.RepeatWrapping;
  normal.generateMipmaps = true;
  normal.needsUpdate = true;
  return { albedo, normal };
}

function makeWeatheredPlanks(size) {
  const hmap = new Float32Array(size * size);
  const cData = new Uint8Array(size * size * 4);
  const plankH = size / 6;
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
  const normal = new THREE.DataTexture(heightToNormal(size, hmap, 3.0), size, size, THREE.RGBAFormat);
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
  const grass = makeFieldTextures(512, 14, 5, 101, [0.09, 0.19, 0.06], [0.23, 0.37, 0.12], 3.2);
  const rock = makeFieldTextures(512, 8, 5, 202, [0.19, 0.18, 0.17], [0.41, 0.39, 0.37], 4.4);
  const snow = makeFieldTextures(256, 5, 3, 303, [0.56, 0.62, 0.68], [0.76, 0.80, 0.85], 1.6);
  const asphalt = makeFieldTextures(512, 28, 4, 404, [0.08, 0.09, 0.10], [0.15, 0.16, 0.18], 2.8);
  const water = makeFieldTextures(512, 10, 4, 707, [0.2, 0.4, 0.6], [0.5, 0.7, 0.9], 2.8);
  const bark = makeFieldTextures(256, 12, 3, 909, [0.16, 0.11, 0.07], [0.28, 0.19, 0.12], 3.2);
  const stone = makeStonePavers(512);
  const sidewalk = makeSidewalk(256);
  const planks = makeWeatheredPlanks(512);

  const grassTuft = makeCanvasTex(128, (ctx, s) => {
    ctx.clearRect(0, 0, s, s);
    const blades = [[24, 8, 92], [44, 30, 118], [64, 66, 124], [84, 100, 112], [104, 120, 86]];
    for (const [x0, tip, h] of blades) {
      const grad = ctx.createLinearGradient(0, s, 0, s - h);
      grad.addColorStop(0, '#183011');
      grad.addColorStop(1, '#4b7826');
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
    const blooms = [[38, 28, '#8b4ecb'], [66, 16, '#b05fd6'], [92, 32, '#df84dd']];
    for (const [bx, by, col] of blooms) {
      ctx.fillStyle = col;
      ctx.beginPath(); ctx.ellipse(bx, by, 7, 15, 0, 0, Math.PI * 2); ctx.fill();
    }
  });

  const broadleaf = makeCanvasTex(128, (ctx, s) => {
    ctx.clearRect(0, 0, s, s);
    // Feathered multi-frond alpine fern tuft (replaces solid cartoon green oval!)
    const fronds = [
      { ang: -0.92, len: 74, w: 7.5 },
      { ang: -0.58, len: 92, w: 8.5 },
      { ang: -0.24, len: 106, w: 9.0 },
      { ang: 0.04, len: 114, w: 9.0 },
      { ang: 0.30, len: 102, w: 8.5 },
      { ang: 0.64, len: 88, w: 8.0 },
      { ang: 0.96, len: 72, w: 7.0 },
    ];
    for (const fr of fronds) {
      ctx.save();
      ctx.translate(s * 0.5, s * 0.98);
      ctx.rotate(fr.ang);
      ctx.strokeStyle = '#254a18';
      ctx.lineWidth = 2.4;
      ctx.beginPath();
      ctx.moveTo(0, 0);
      ctx.lineTo(0, -fr.len);
      ctx.stroke();
      for (let t = 0.16; t <= 0.96; t += 0.12) {
        const y = -fr.len * t;
        const pw = fr.w * (1.0 - t * 0.62) * (0.65 + 0.35 * Math.sin(t * Math.PI));
        const g = Math.round(74 + t * 56);
        ctx.fillStyle = `rgb(${Math.round(28 + t * 24)}, ${g}, ${Math.round(22 + t * 14)})`;
        ctx.beginPath();
        ctx.ellipse(-pw * 0.72, y, pw * 0.72, 2.6, -0.28, 0, Math.PI * 2);
        ctx.ellipse(pw * 0.72, y, pw * 0.72, 2.6, 0.28, 0, Math.PI * 2);
        ctx.fill();
      }
      ctx.restore();
    }
  });

  const heliconia = makeCanvasTex(128, (ctx, s) => {
    ctx.drawImage(grassTuft.image, 0, 0);
    for (let i = 0; i < 5; i++) {
      const y = 26 + i * 11;
      const dir = i % 2 === 0 ? -1 : 1;
      ctx.fillStyle = i % 2 === 0 ? '#d8451e' : '#ef8528';
      ctx.beginPath();
      ctx.ellipse(s / 2 + dir * 9, y, 10, 4.5, dir * -0.35, 0, Math.PI * 2);
      ctx.fill();
    }
  });

  return {
    grass, rock, snow, asphalt, water, bark, stone, sidewalk, planks,
    grassTuft, flowerTuft, broadleaf, heliconia,
  };
}
