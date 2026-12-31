import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as THREE from '../../web_game/node_modules/three/build/three.module.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, '../..');
const modelsRoot = path.join(repoRoot, 'assets', 'models');
const outManifest = path.join(repoRoot, 'web_game', 'public', 'assets', 'manifest.json');

function parseGlb(filePath) {
  const buf = fs.readFileSync(filePath);
  const magic = buf.readUInt32LE(0);
  if (magic !== 0x46546c67) {
    throw new Error(`Invalid GLB magic in ${filePath}`);
  }
  const chunk0Len = buf.readUInt32LE(12);
  const jsonStr = buf.toString('utf8', 20, 20 + chunk0Len);
  const gltf = JSON.parse(jsonStr);

  let vertices = 0;
  let hasUv = false;
  let hasNormal = false;
  for (const mesh of gltf.meshes || []) {
    for (const prim of mesh.primitives || []) {
      const posIdx = prim.attributes?.POSITION;
      if (posIdx !== undefined && gltf.accessors?.[posIdx]) {
        vertices += gltf.accessors[posIdx].count || 0;
      }
      if (prim.attributes?.TEXCOORD_0 !== undefined) hasUv = true;
      if (prim.attributes?.NORMAL !== undefined) hasNormal = true;
    }
  }

  let pbrMaps = 0;
  for (const mat of gltf.materials || []) {
    if (mat.pbrMetallicRoughness?.baseColorTexture) pbrMaps++;
    if (mat.pbrMetallicRoughness?.metallicRoughnessTexture) pbrMaps++;
    if (mat.normalTexture) pbrMaps++;
  }

  const animations = (gltf.animations || []).map((a) => a.name);
  const bytes = buf.length;
  return {
    threeVersion: THREE.REVISION,
    bytes,
    vertices,
    hasUv,
    hasNormal,
    materials: (gltf.materials || []).length,
    images: (gltf.images || []).length,
    pbrMaps,
    animations,
  };
}

const cats = ['characters_men', 'characters_women', 'fps_guns', 'guns_pack', 'buildings', 'props'];
const manifest = { generatedAt: new Date().toISOString(), threeRevision: THREE.REVISION, assets: {} };
let totalModels = 0;
let totalVerts = 0;
let totalMaps = 0;

for (const cat of cats) {
  const dir = path.join(modelsRoot, cat);
  if (!fs.existsSync(dir)) continue;
  manifest.assets[cat] = [];
  for (const f of fs.readdirSync(dir).sort()) {
    if (!f.endsWith('.glb')) continue;
    const full = path.join(dir, f);
    const info = parseGlb(full);
    if (!info.hasUv || !info.hasNormal || info.pbrMaps === 0) {
      throw new Error(`GLB failed PBR/UV verification: ${cat}/${f}`);
    }
    manifest.assets[cat].push({ file: f, url: `./assets/models/${cat}/${f}`, ...info });
    totalModels++;
    totalVerts += info.vertices;
    totalMaps += info.pbrMaps;
    console.log(`[Three.js Verify] ${cat}/${f}: verts=${info.vertices} uvs=${info.hasUv} mats=${info.materials} pbrMaps=${info.pbrMaps} anims=${info.animations.length} (${Math.round(info.bytes / 1024)}KB)`);
  }
}

fs.mkdirSync(path.dirname(outManifest), { recursive: true });
fs.writeFileSync(outManifest, JSON.stringify(manifest, null, 2));
console.log(`\n[Three.js Asset Pipeline] Verified ${totalModels} realistic GLBs | totalVerts=${totalVerts} | totalPBRBindings=${totalMaps} | Three r${THREE.REVISION}`);
