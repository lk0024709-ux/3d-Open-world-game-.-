import * as THREE from 'three';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import * as SkeletonUtils from 'three/examples/jsm/utils/SkeletonUtils.js';
import { createWorldTextures } from './textures.js';
import { audio } from './audio.js';

export const WORLD_HALF = 210;
export const LAKE_CENTER = new THREE.Vector2(126, 34);
export const LAKE_RADIUS = 30;
export const WATER_LEVEL = -0.45;

function hash2(ix, iz) {
  const n = Math.sin(ix * 127.1 + iz * 311.7) * 43758.5453123;
  return n - Math.floor(n);
}

function vnoise(x, z) {
  const ix = Math.floor(x);
  const iz = Math.floor(z);
  let fx = x - ix;
  let fz = z - iz;
  fx = fx * fx * (3 - 2 * fx);
  fz = fz * fz * (3 - 2 * fz);
  const a = hash2(ix, iz);
  const b = hash2(ix + 1, iz);
  const c = hash2(ix, iz + 1);
  const d = hash2(ix + 1, iz + 1);
  return (a * (1 - fx) + b * fx) * (1 - fz) + (c * (1 - fx) + d * fx) * fz;
}

function ridgedMountain(x, z) {
  const px = x * 0.015;
  const pz = z * 0.015;
  const v1 = 1 - Math.abs(vnoise(px, pz) * 2 - 1);
  const v2 = 1 - Math.abs(vnoise(px * 2.3 + 4.1, pz * 2.3 - 2.7) * 2 - 1);
  const v3 = 1 - Math.abs(vnoise(px * 4.8 - 1.9, pz * 4.8 + 5.3) * 2 - 1);
  return v1 * v1 * 0.58 + v2 * v2 * 0.28 + v3 * 0.14;
}

function smoothstepJS(edge0, edge1, x) {
  const t = Math.min(1, Math.max(0, (x - edge0) / (edge1 - edge0)));
  return t * t * (3 - 2 * t);
}

export function getTerrainHeight(x, z) {
  const maxAbs = Math.max(Math.abs(x), Math.abs(z));
  const radialD = Math.hypot(x, z);
  let baseH = 0;

  if (maxAbs > 92) {
    const roll = (vnoise(x * 0.025 + 7, z * 0.025 + 3) - 0.35) * 8.0;
    const hillK = Math.min(1, Math.max(0, (maxAbs - 92) / 42));
    baseH = Math.max(0, roll) * hillK;

    if (radialD > 134) {
      const ridgeK = Math.pow(Math.min(1, Math.max(0, (radialD - 134) / 68)), 1.38);
      baseH += ridgedMountain(x, z) * 48.0 * ridgeK;
    }

    const campD = Math.hypot(x + 104, z + 98);
    if (campD < 24) {
      baseH = 4.4 + (baseH - 4.4) * smoothstepJS(13, 24, campD);
    }
  }

  const cabinD = Math.hypot(x - 95, z - 22);
  if (cabinD < 13) {
    baseH = 0.35 + (baseH - 0.35) * smoothstepJS(6, 13, cabinD);
  }

  const lakeD = Math.hypot(x - LAKE_CENTER.x, z - LAKE_CENTER.y);
  if (lakeD < LAKE_RADIUS + 12) {
    const t = Math.min(1, Math.max(0, 1 - lakeD / (LAKE_RADIUS + 5)));
    const s = t * t * (3 - 2 * t);
    baseH = baseH + (-3.6 - baseH) * s;
  }
  return baseH;
}

function seededRand(seed) {
  let s = seed | 0;
  return () => {
    s = (s * 1664525 + 1013904223) | 0;
    return ((s >>> 0) / 4294967296);
  };
}

export class AssetBank {
  constructor() {
    this.loader = new GLTFLoader();
    this.cache = new Map();
  }
  async load(url) {
    if (this.cache.has(url)) return this.cache.get(url);
    const p = this.loader.loadAsync(url);
    this.cache.set(url, p);
    return p;
  }
}

export class OpenWorld {
  constructor(scene, assetBank) {
    this.scene = scene;
    this.assets = assetBank;
    this.tex = createWorldTextures();
    this.root = new THREE.Group();
    this.scene.add(this.root);

    this.colliders = [];
    this.buildingFootprints = [];
    this.streetLights = [];
    this.shaderTimeUniforms = [];
    this.grassInstanced = [];
    this.tracers = [];
    this.fxSystems = [];
    this.npcs = [];
    this.enemies = [];
    this.pickups = [];
    this.barrels = [];
    this.outposts = [];
  }

  async build() {
    this._buildTerrain();
    await this._buildRoadsAndPlaza();
    await this._buildLagoonAndBridge();
    this._buildStreetlamps();
    await this._build3DForestAndFoliage();
    await Promise.all([
      this._buildBuildings(),
      this._buildVehiclesAndFurniture(),
      this._buildCharactersAndOutposts(),
      this._buildPickups(),
    ]);
  }

  _addBoxCollider(cx, cz, sx, sz, maxY = 12) {
    this.colliders.push({
      minX: cx - sx * 0.5,
      maxX: cx + sx * 0.5,
      minZ: cz - sz * 0.5,
      maxZ: cz + sz * 0.5,
      maxY,
    });
  }

  resolveHorizontalCollision(pos, radius = 0.48) {
    let x = Math.max(-198, Math.min(198, pos.x));
    let z = Math.max(-198, Math.min(198, pos.z));
    for (const c of this.colliders) {
      if (pos.y > c.maxY) continue;
      const nearX = Math.max(c.minX, Math.min(x, c.maxX));
      const nearZ = Math.max(c.minZ, Math.min(z, c.maxZ));
      const dx = x - nearX;
      const dz = z - nearZ;
      const distSq = dx * dx + dz * dz;
      if (distSq < radius * radius) {
        const dist = Math.sqrt(distSq);
        if (dist > 0.0001) {
          const push = (radius - dist) / dist;
          x += dx * push;
          z += dz * push;
        } else {
          const penL = Math.abs(x - c.minX);
          const penR = Math.abs(c.maxX - x);
          const penT = Math.abs(z - c.minZ);
          const penB = Math.abs(c.maxZ - z);
          const m = Math.min(penL, penR, penT, penB);
          if (m === penL) x = c.minX - radius;
          else if (m === penR) x = c.maxX + radius;
          else if (m === penT) z = c.minZ - radius;
          else z = c.maxZ + radius;
        }
      }
    }
    pos.x = x;
    pos.z = z;
  }

  getFloorHeight(x, z) {
    let h = getTerrainHeight(x, z);
    if (x >= LAKE_CENTER.x - 30 && x <= LAKE_CENTER.x - 12 && Math.abs(z - LAKE_CENTER.y) <= 1.7) {
      h = Math.max(h, 0.36);
    }
    if (Math.abs(x) <= 15.5 && Math.abs(z) <= 15.5) {
      h = Math.max(h, 0.05);
    }
    return h;
  }

  async _spawnProp(url, pos, rotDegY, scale = 1, addCollider = false, collPad = 0.9) {
    const gltf = await this.assets.load(url);
    const m = gltf.scene.clone(true);
    m.position.set(pos[0], pos[1], pos[2]);
    m.rotation.y = THREE.MathUtils.degToRad(rotDegY);
    m.scale.setScalar(scale);
    m.traverse((o) => {
      if (o.isMesh) { o.castShadow = true; o.receiveShadow = true; }
    });
    this.root.add(m);
    if (addCollider) {
      const box = new THREE.Box3().setFromObject(m);
      const sz = new THREE.Vector3();
      const ct = new THREE.Vector3();
      box.getSize(sz);
      box.getCenter(ct);
      this._addBoxCollider(ct.x, ct.z, sz.x * collPad, sz.z * collPad, box.max.y);
    }
    return m;
  }

  _buildTerrain() {
    const geo = new THREE.PlaneGeometry(WORLD_HALF * 2, WORLD_HALF * 2, 144, 144);
    geo.rotateX(-Math.PI / 2);
    const pos = geo.attributes.position;
    for (let i = 0; i < pos.count; i++) {
      const x = pos.getX(i);
      const z = pos.getZ(i);
      pos.setY(i, getTerrainHeight(x, z));
    }
    geo.computeVertexNormals();

    const mat = new THREE.MeshStandardMaterial({
      map: this.tex.grass.albedo,
      normalMap: this.tex.grass.normal,
      normalScale: new THREE.Vector2(0.85, 0.85),
      roughness: 0.92,
      metalness: 0.02,
    });
    const uniforms = {
      uRockAlb: { value: this.tex.rock.albedo },
      uSnowAlb: { value: this.tex.snow.albedo },
    };
    mat.onBeforeCompile = (shader) => {
      shader.uniforms.uRockAlb = uniforms.uRockAlb;
      shader.uniforms.uSnowAlb = uniforms.uSnowAlb;
      shader.vertexShader = shader.vertexShader
        .replace('#include <common>', '#include <common>\nvarying vec3 vWorldPos;\nvarying vec3 vWorldNrm;')
        .replace('#include <worldpos_vertex>', '#include <worldpos_vertex>\nvWorldPos = (modelMatrix * vec4(transformed, 1.0)).xyz;\nvWorldNrm = normalize(mat3(modelMatrix) * objectNormal);');
      shader.fragmentShader = shader.fragmentShader
        .replace('#include <common>', '#include <common>\nuniform sampler2D uRockAlb;\nuniform sampler2D uSnowAlb;\nvarying vec3 vWorldPos;\nvarying vec3 vWorldNrm;')
        .replace('#include <map_fragment>', `
          vec2 wuv = vWorldPos.xz * 0.42;
          vec2 wuvMacro = vWorldPos.xz * 0.032;
          vec3 gCol = texture2D(map, wuv).rgb;
          vec3 gMacro = texture2D(map, wuvMacro).rgb;
          gCol = mix(gCol * 0.82, gCol * (0.72 + gMacro.g * 1.25), 0.62);
          vec3 rCol = texture2D(uRockAlb, vWorldPos.xz * 0.16).rgb * (0.82 + 0.36 * texture2D(uRockAlb, vWorldPos.xz * 0.48).r);
          vec3 sCol = texture2D(uSnowAlb, vWorldPos.xz * 0.16).rgb;
          float slope = 1.0 - clamp(vWorldNrm.y, 0.0, 1.0);
          float rockMix = smoothstep(0.16, 0.36, slope);
          float shoreMix = 1.0 - smoothstep(-0.35, 0.55, vWorldPos.y);
          float snowMix = smoothstep(21.5, 29.0, vWorldPos.y) * (1.0 - smoothstep(0.36, 0.62, slope));
          float trailDist = abs(vWorldPos.z - 34.0) + smoothstep(98.0, 108.0, vWorldPos.x) * 6.0;
          float trailK = (1.0 - smoothstep(1.2, 2.8, trailDist)) * step(54.0, vWorldPos.x) * step(vWorldPos.x, 100.0);
          vec3 finalCol = mix(gCol, rCol, rockMix);
          finalCol = mix(finalCol, vec3(0.24, 0.20, 0.14), trailK * 0.72);
          finalCol = mix(finalCol, rCol * 0.78, shoreMix * 0.80);
          finalCol = mix(finalCol, sCol, snowMix);
          diffuseColor.rgb *= finalCol * 3.15;
        `);
    };

    const terrain = new THREE.Mesh(geo, mat);
    terrain.receiveShadow = true;
    terrain.name = 'Terrain';
    this.root.add(terrain);
  }

  async _buildRoadsAndPlaza() {
    const roadMat = new THREE.MeshStandardMaterial({
      map: this.tex.asphalt.albedo,
      normalMap: this.tex.asphalt.normal,
      normalScale: new THREE.Vector2(0.7, 0.7),
      roughness: 0.92,
      metalness: 0.04,
    });
    const addSlab = (w, h, d, x, y, z, mat) => {
      const m = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), mat);
      m.position.set(x, y, z);
      m.receiveShadow = true;
      this.root.add(m);
      return m;
    };

    const stoneAlb = this.tex.stone.albedo.clone();
    stoneAlb.repeat.set(12, 12);
    stoneAlb.needsUpdate = true;
    const stoneNrm = this.tex.stone.normal.clone();
    stoneNrm.repeat.set(12, 12);
    stoneNrm.needsUpdate = true;
    const plazaMat = new THREE.MeshStandardMaterial({
      map: stoneAlb,
      normalMap: stoneNrm,
      normalScale: new THREE.Vector2(0.75, 0.75),
      roughness: 0.88,
    });

    const swAlb = this.tex.sidewalk.albedo.clone();
    swAlb.repeat.set(22, 22);
    swAlb.needsUpdate = true;
    const swNrm = this.tex.sidewalk.normal.clone();
    swNrm.repeat.set(22, 22);
    swNrm.needsUpdate = true;
    const sidewalkMat = new THREE.MeshStandardMaterial({
      map: swAlb, normalMap: swNrm, normalScale: new THREE.Vector2(0.65, 0.65), roughness: 0.90,
    });

    addSlab(31, 0.04, 31, 0, 0.022, 0, sidewalkMat);
    addSlab(27, 0.05, 27, 0, 0.030, 0, plazaMat);
    addSlab(14.8, 0.02, 180, 0, 0.008, 0, sidewalkMat);
    addSlab(180, 0.02, 14.8, 0, 0.009, 0, sidewalkMat);

    const roadMatNS = roadMat.clone();
    roadMatNS.map = this.tex.asphalt.albedo.clone();
    roadMatNS.map.repeat.set(2, 26);
    roadMatNS.map.needsUpdate = true;
    addSlab(11, 0.03, 180, 0, 0.017, 0, roadMatNS);
    addSlab(180, 0.03, 11, 0, 0.018, 0, roadMatNS);
    addSlab(156, 0.03, 9, 0, 0.017, -54, roadMat);
    addSlab(156, 0.03, 9, 0, 0.017, 54, roadMat);
    addSlab(9, 0.03, 156, -54, 0.017, 0, roadMat);
    addSlab(9, 0.03, 156, 54, 0.017, 0, roadMat);

    const stripeMat = new THREE.MeshStandardMaterial({ color: 0xd4b038, roughness: 0.84 });
    const cwMat = new THREE.MeshStandardMaterial({ color: 0xc2c8ce, roughness: 0.86 });
    for (let o = -80; o <= 80; o += 10) {
      if (Math.abs(o) > 17) {
        addSlab(0.24, 0.01, 4.0, 0, 0.036, o, stripeMat);
        addSlab(4.0, 0.01, 0.24, o, 0.036, 0, stripeMat);
      }
    }
    for (let cw = -4; cw <= 4; cw++) {
      addSlab(0.55, 0.01, 2.4, cw * 1.15, 0.037, -16.5, cwMat);
      addSlab(0.55, 0.01, 2.4, cw * 1.15, 0.037, 16.5, cwMat);
      addSlab(2.4, 0.01, 0.55, -16.5, 0.037, cw * 1.15, cwMat);
      addSlab(2.4, 0.01, 0.55, 16.5, 0.037, cw * 1.15, cwMat);
    }

    // Ornate Carved Granite Town Fountain (replaces old blue box!)
    await this._spawnProp('./assets/models/props/plaza_fountain.glb', [0, 0.04, 0], 0, 1.15, true, 0.88);
    const fl = new THREE.PointLight(0x47c7ff, 2.2, 12);
    fl.position.set(0, 1.8, 0);
    this.root.add(fl);
  }

  async _buildLagoonAndBridge() {
    const tUni = { value: 0 };
    this.shaderTimeUniforms.push(tUni);
    const waterMat = new THREE.ShaderMaterial({
      transparent: true,
      uniforms: { uTime: tUni, uNormal: { value: this.tex.water.normal } },
      vertexShader: `
        varying vec2 vUv;
        varying vec3 vWorldPos;
        void main() {
          vUv = uv;
          vec4 wp = modelMatrix * vec4(position, 1.0);
          vWorldPos = wp.xyz;
          gl_Position = projectionMatrix * viewMatrix * wp;
        }
      `,
      fragmentShader: `
        uniform float uTime;
        uniform sampler2D uNormal;
        varying vec2 vUv;
        varying vec3 vWorldPos;
        void main() {
          vec2 uv1 = vUv * 6.5 + vec2(uTime * 0.024, uTime * 0.017);
          vec2 uv2 = vUv * 8.4 + vec2(-uTime * 0.019, uTime * 0.028);
          vec3 n1 = texture2D(uNormal, uv1).rgb * 2.0 - 1.0;
          vec3 n2 = texture2D(uNormal, uv2).rgb * 2.0 - 1.0;
          vec3 nrm = normalize(vec3((n1.xy + n2.xy) * 0.45, 1.0));
          vec3 viewDir = normalize(cameraPosition - vWorldPos);
          float fresnel = pow(1.0 - clamp(dot(nrm, viewDir), 0.0, 1.0), 2.5);
          vec3 deep = vec3(0.025, 0.15, 0.20);
          vec3 sky = vec3(0.45, 0.62, 0.78);
          float edge = smoothstep(0.36, 0.49, length(vUv - 0.5));
          float wfStreak = exp(-pow((vUv.y - 0.5) * 9.5, 2.0)) * smoothstep(0.45, 0.90, vUv.x + nrm.x * 0.05);
          float glowStreak = exp(-pow((vUv.y - 0.36) * 8.0, 2.0)) * (1.0 - smoothstep(0.10, 0.42, vUv.x)) * (0.65 + 0.35 * sin(nrm.y * 12.0 + uTime * 2.0));
          vec3 col = mix(deep, sky, clamp(fresnel * 0.85 + 0.14, 0.0, 0.92));
          col = mix(col, vec3(0.84, 0.91, 0.96), wfStreak * 0.55);
          col += vec3(0.95, 0.64, 0.26) * glowStreak * 0.45;
          col = mix(col, vec3(0.75, 0.84, 0.88), edge * 0.40);
          gl_FragColor = vec4(col, mix(0.90, 0.66, edge));
        }
      `,
    });
    const water = new THREE.Mesh(new THREE.PlaneGeometry(LAKE_RADIUS * 2.15, LAKE_RADIUS * 2.15, 18, 18), waterMat);
    water.rotation.x = -Math.PI / 2;
    water.position.set(LAKE_CENTER.x, WATER_LEVEL, LAKE_CENTER.y);
    this.root.add(water);

    // Lakeside Glowing Log Cabin + Canoe
    await Promise.all([
      this._spawnProp('./assets/models/props/log_cabin.glb', [LAKE_CENTER.x - 31, 0.2, LAKE_CENTER.y - 12], -62, 1.1, true, 0.9),
      this._spawnProp('./assets/models/props/wood_canoe.glb', [LAKE_CENTER.x - 16.5, WATER_LEVEL + 0.08, LAKE_CENTER.y + 3.2], 28, 1.05, false),
      this._spawnProp('./assets/models/props/cliff_gorge.glb', [LAKE_CENTER.x + 28, 5.2, LAKE_CENTER.y - 7.8], 18, 1.25, true, 0.8),
      this._spawnProp('./assets/models/props/cliff_gorge.glb', [LAKE_CENTER.x + 28, 5.5, LAKE_CENTER.y + 7.8], -26, 1.25, true, 0.8),
      this._spawnProp('./assets/models/props/cliff_gorge.glb', [LAKE_CENTER.x + 32.5, 6.4, LAKE_CENTER.y], 92, 1.40, true, 0.8),
      this._spawnProp('./assets/models/props/boulder_mossy.glb', [LAKE_CENTER.x + 22, WATER_LEVEL + 0.1, LAKE_CENTER.y - 3.6], 40, 1.6, false),
      this._spawnProp('./assets/models/props/boulder_mossy.glb', [LAKE_CENTER.x + 20.5, WATER_LEVEL, LAKE_CENTER.y + 2.8], -65, 1.4, false),
    ]);
    const cabLight = new THREE.PointLight(0xffbd5c, 4.0, 16);
    cabLight.position.set(LAKE_CENTER.x - 27.5, 2.5, LAKE_CENTER.y - 10);
    this.root.add(cabLight);

    // Weathered Plank & Rope Bridge
    const plankMat = new THREE.MeshStandardMaterial({ map: this.tex.planks.albedo, normalMap: this.tex.planks.normal, roughness: 0.88 });
    const postMat = new THREE.MeshStandardMaterial({ map: this.tex.bark.albedo, normalMap: this.tex.bark.normal, color: 0x9b8672, roughness: 0.88 });
    const ropeMat = new THREE.MeshStandardMaterial({ color: 0x8b7350, roughness: 0.95 });

    for (let i = 0; i < 24; i++) {
      const t = i / 23;
      const px = -29.5 + t * 17.0;
      const sag = -Math.sin(t * Math.PI) * 0.12;
      const m = new THREE.Mesh(new THREE.BoxGeometry(0.58, 0.14, 3.1), plankMat);
      m.position.set(LAKE_CENTER.x + px, 0.34 + sag, LAKE_CENTER.y);
      m.rotation.x = Math.sin(i * 1.7) * 0.022;
      m.castShadow = true; m.receiveShadow = true;
      this.root.add(m);
    }
    const postXs = [-29.0, -24.8, -20.6, -16.4, -12.6];
    for (let i = 0; i < postXs.length; i++) {
      const px = postXs[i];
      for (const pz of [-1.45, 1.45]) {
        const post = new THREE.Mesh(new THREE.BoxGeometry(0.24, 2.3, 0.24), postMat);
        post.position.set(LAKE_CENTER.x + px, 0.25, LAKE_CENTER.y + pz);
        post.castShadow = true;
        this.root.add(post);
      }
      if (i < postXs.length - 1) {
        const nx = postXs[i + 1];
        const seg = Math.abs(nx - px);
        const mx = (px + nx) * 0.5;
        for (const pz of [-1.45, 1.45]) {
          const r1 = new THREE.Mesh(new THREE.BoxGeometry(seg, 0.07, 0.07), ropeMat);
          r1.position.set(LAKE_CENTER.x + mx, 1.18, LAKE_CENTER.y + pz);
          this.root.add(r1);
          const r2 = new THREE.Mesh(new THREE.BoxGeometry(seg, 0.05, 0.05), ropeMat);
          r2.position.set(LAKE_CENTER.x + mx, 0.78, LAKE_CENTER.y + pz);
          this.root.add(r2);
        }
      }
    }

    const lantMat = new THREE.MeshStandardMaterial({ color: 0xffdc78, emissive: 0xffbd50, emissiveIntensity: 2.6 });
    for (const pz of [-1.45, 1.45]) {
      const l = new THREE.Mesh(new THREE.BoxGeometry(0.30, 0.34, 0.30), lantMat);
      l.position.set(LAKE_CENTER.x - 12.6, 1.54, LAKE_CENTER.y + pz);
      this.root.add(l);
      const pt = new THREE.PointLight(0xffb858, 3.0, 14);
      pt.position.set(LAKE_CENTER.x - 12.6, 1.75, LAKE_CENTER.y + pz);
      this.root.add(pt);
      this.streetLights.push(pt);
    }

    const wfMat = new THREE.ShaderMaterial({
      transparent: true, depthWrite: false, side: THREE.DoubleSide,
      uniforms: { uTime: tUni, uNoise: { value: this.tex.water.albedo } },
      vertexShader: `varying vec2 vUv; void main(){ vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }`,
      fragmentShader: `
        uniform float uTime;
        uniform sampler2D uNoise;
        varying vec2 vUv;
        void main() {
          float edgeX = smoothstep(0.0, 0.16, vUv.x) * (1.0 - smoothstep(0.84, 1.0, vUv.x));
          float streamSplit = 0.50 + 0.50 * sin(vUv.x * 28.0 + sin(vUv.y * 5.0 + uTime * 2.2) * 0.8);
          float n1 = texture2D(uNoise, vUv * vec2(2.5, 4.5) + vec2(0.0, uTime * 1.75)).r;
          float n2 = texture2D(uNoise, vUv * vec2(4.5, 6.5) + vec2(0.0, uTime * 2.35)).g;
          float foam = smoothstep(0.24, 0.80, n1 * 0.6 + n2 * 0.4);
          float splash = smoothstep(0.72, 1.0, 1.0 - vUv.y);
          vec3 col = mix(vec3(0.48, 0.72, 0.86), vec3(0.96, 0.99, 1.0), clamp(foam * 0.85 + splash * 0.65, 0.0, 1.0));
          gl_FragColor = vec4(col, clamp(edgeX * (0.48 + streamSplit * 0.45 + splash * 0.35), 0.0, 0.92));
        }
      `,
    });
    const wf = new THREE.Mesh(new THREE.PlaneGeometry(6.2, 14.5), wfMat);
    wf.position.set(LAKE_CENTER.x + 25.5, 6.2, LAKE_CENTER.y);
    wf.rotation.y = -Math.PI / 2;
    this.root.add(wf);

    // Waterfall Base Mist & Sunbeam Shafts
    const mistMat = new THREE.ShaderMaterial({
      transparent: true, depthWrite: false, side: THREE.DoubleSide,
      uniforms: { uTime: tUni },
      vertexShader: `varying vec2 vUv; void main(){ vUv=uv; gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.0); }`,
      fragmentShader: `
        uniform float uTime; varying vec2 vUv;
        void main() {
          float d = length(vUv - 0.5) * 2.0;
          float drift = 0.78 + 0.22 * sin(uTime * 1.4 + vUv.x * 5.0);
          float a = clamp((1.0 - smoothstep(0.25, 0.98, d)) * 0.48 * drift, 0.0, 0.55);
          gl_FragColor = vec4(0.88, 0.93, 0.97, a);
        }
      `,
    });
    const mist = new THREE.Mesh(new THREE.PlaneGeometry(10.5, 5.2), mistMat);
    mist.position.set(LAKE_CENTER.x + 22.8, 1.2, LAKE_CENTER.y);
    mist.rotation.y = -Math.PI / 2;
    this.root.add(mist);

    // Subtle frothy plunge-pool water foam ring at waterfall base
    const ringMat = new THREE.MeshBasicMaterial({ color: 0xe6f2f8, transparent: true, opacity: 0.42, depthWrite: false });
    const splashRing = new THREE.Mesh(new THREE.CircleGeometry(4.6, 20), ringMat);
    splashRing.rotation.x = -Math.PI / 2;
    splashRing.position.set(LAKE_CENTER.x + 23.8, WATER_LEVEL + 0.04, LAKE_CENTER.y);
    this.root.add(splashRing);
  }

  _buildStreetlamps() {
    const poleMat = new THREE.MeshStandardMaterial({ color: 0x242830, metalness: 0.7, roughness: 0.4 });
    const bulbMat = new THREE.MeshStandardMaterial({ color: 0xffe4a0, emissive: 0xffc668, emissiveIntensity: 2.4 });
    const positions = [
      [7.5, 18], [-7.5, -18], [18, 7.5], [-18, -7.5],
      [7.5, 44], [-7.5, -44], [44, 7.5], [-44, -7.5],
    ];
    for (const [lx, lz] of positions) {
      const pole = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.12, 4.6, 8), poleMat);
      pole.position.set(lx, 2.3, lz); pole.castShadow = true;
      this.root.add(pole);
      const bulb = new THREE.Mesh(new THREE.SphereGeometry(0.24, 8, 8), bulbMat);
      bulb.position.set(lx, 4.7, lz);
      this.root.add(bulb);
      const pt = new THREE.PointLight(0xffcb78, 3.2, 16);
      pt.position.set(lx, 4.5, lz);
      pt.visible = false;
      this.root.add(pt);
      this.streetLights.push(pt);
    }
  }

  async _build3DForestAndFoliage() {
    const rand = seededRand(42077);
    const [tallGltf, medGltf, boulderGltf] = await Promise.all([
      this.assets.load('./assets/models/props/pine_tall.glb'),
      this.assets.load('./assets/models/props/pine_med.glb'),
      this.assets.load('./assets/models/props/boulder_mossy.glb'),
    ]);

    const extractMeshes = (sceneObj) => {
      sceneObj.updateWorldMatrix(true, true);
      const list = [];
      sceneObj.traverse((o) => {
        if (o.isMesh && o.geometry) {
          list.push({ mesh: o, relMat: o.matrixWorld.clone() });
        }
      });
      return list;
    };
    const tallParts = extractMeshes(tallGltf.scene);
    const medParts = extractMeshes(medGltf.scene);
    const boulderParts = extractMeshes(boulderGltf.scene);

    const tallXfs = [];
    const medXfs = [];
    const boulderXfs = [];
    const dummy = new THREE.Object3D();

    let attempts = 0;
    while ((tallXfs.length + medXfs.length) < 340 && attempts < 2200) {
      attempts++;
      const rx = (rand() * 2 - 1) * 190;
      const rz = (rand() * 2 - 1) * 190;
      if (Math.abs(rx) < 15 || Math.abs(rz) < 15) continue;
      if (Math.abs(Math.abs(rx) - 54) < 12 || Math.abs(Math.abs(rz) - 54) < 12) continue;
      if (Math.hypot(rx - LAKE_CENTER.x, rz - LAKE_CENTER.y) < LAKE_RADIUS + 4.5) continue;
      if (Math.abs(rx) < 84 && Math.abs(rz) < 84 && rand() < 0.72) continue;
      if (Math.hypot(rx + 104, rz + 98) < 20) continue;
      if (Math.hypot(rx - 95, rz - 22) < 11) continue;
      const ry = getTerrainHeight(rx, rz);
      if (ry > 22.5 || ry < WATER_LEVEL + 0.25) continue;
      const s = 0.85 + rand() * 0.70;
      dummy.position.set(rx, ry - 0.15, rz);
      dummy.rotation.set(0, rand() * Math.PI * 2, 0);
      dummy.scale.setScalar(s);
      dummy.updateMatrix();
      if (rand() < 0.55) tallXfs.push(dummy.matrix.clone());
      else medXfs.push(dummy.matrix.clone());
    }

    const addInstancedParts = (parts, xfs, shadows) => {
      if (!parts || parts.length === 0 || xfs.length === 0) return;
      const tmp = new THREE.Matrix4();
      for (const part of parts) {
        const im = new THREE.InstancedMesh(part.mesh.geometry, part.mesh.material, xfs.length);
        xfs.forEach((m, i) => {
          tmp.multiplyMatrices(m, part.relMat);
          im.setMatrixAt(i, tmp);
        });
        im.instanceMatrix.needsUpdate = true;
        im.castShadow = shadows;
        im.receiveShadow = true;
        this.root.add(im);
      }
    };
    addInstancedParts(tallParts, tallXfs, true);
    addInstancedParts(medParts, medXfs, true);

    for (let b = 0; b < 65; b++) {
      const bx = (rand() * 2 - 1) * 175;
      const bz = (rand() * 2 - 1) * 175;
      if (Math.abs(bx) < 16 || Math.abs(bz) < 16) continue;
      if (Math.abs(Math.abs(bx) - 54) < 11 || Math.abs(Math.abs(bz) - 54) < 11) continue;
      if (Math.abs(bx) < 78 && Math.abs(bz) < 78) continue;
      const by = getTerrainHeight(bx, bz);
      if (by < WATER_LEVEL + 0.1) continue;
      const s = 0.9 + rand() * 1.6;
      dummy.position.set(bx, by + 0.2 * s, bz);
      dummy.rotation.set(0, rand() * Math.PI * 2, 0);
      dummy.scale.set(s, s * 0.85, s);
      dummy.updateMatrix();
      boulderXfs.push(dummy.matrix.clone());
    }
    addInstancedParts(boulderParts, boulderXfs, true);

    // Grass / Wildflowers / Ferns
    const makeCrossedTuftGeo = (w, h) => {
      const g1 = new THREE.PlaneGeometry(w, h);
      const g2 = new THREE.PlaneGeometry(w, h);
      g2.rotateY(Math.PI / 2);
      const pos1 = g1.attributes.position.array, pos2 = g2.attributes.position.array;
      const uv1 = g1.attributes.uv.array, uv2 = g2.attributes.uv.array;
      const idx1 = g1.index.array, idx2 = g2.index.array;
      const geo = new THREE.BufferGeometry();
      const pos = new Float32Array(pos1.length + pos2.length);
      pos.set(pos1, 0); pos.set(pos2, pos1.length);
      const uvs = new Float32Array(uv1.length + uv2.length);
      uvs.set(uv1, 0); uvs.set(uv2, uv1.length);
      const nrm = new Float32Array(pos.length);
      for (let i = 0; i < nrm.length; i += 3) nrm[i + 1] = 1;
      const idx = new Uint16Array(idx1.length + idx2.length);
      idx.set(idx1, 0);
      for (let i = 0; i < idx2.length; i++) idx[idx1.length + i] = idx2[i] + 4;
      geo.setAttribute('position', new THREE.BufferAttribute(pos, 3));
      geo.setAttribute('normal', new THREE.BufferAttribute(nrm, 3));
      geo.setAttribute('uv', new THREE.BufferAttribute(uvs, 2));
      geo.setIndex(new THREE.BufferAttribute(idx, 1));
      return geo;
    };

    const spawnInstanced = (geo, tex, transforms) => {
      if (transforms.length === 0) return;
      const mat = new THREE.MeshStandardMaterial({ map: tex, alphaTest: 0.42, side: THREE.DoubleSide, roughness: 0.85 });
      const im = new THREE.InstancedMesh(geo, mat, transforms.length);
      transforms.forEach((m, i) => im.setMatrixAt(i, m));
      im.instanceMatrix.needsUpdate = true;
      this.root.add(im);
      this.grassInstanced.push({ mesh: im, fullCount: transforms.length });
    };

    const grassXfs = [], flowerXfs = [];
    let gAttempts = 0;
    while (grassXfs.length < 2200 && gAttempts < 8000) {
      gAttempts++;
      const x = (rand() * 2 - 1) * 165;
      const z = (rand() * 2 - 1) * 165;
      if (Math.abs(x) < 12 || Math.abs(z) < 12) continue;
      if (Math.abs(Math.abs(x) - 54) < 8.5 || Math.abs(Math.abs(z) - 54) < 8.5) continue;
      const y = getTerrainHeight(x, z);
      if (y < WATER_LEVEL + 0.12 || y > 12.0) continue;
      const sc = 0.75 + rand() * 0.7;
      dummy.position.set(x, y + 0.34 * sc, z);
      dummy.rotation.set(0, rand() * Math.PI * 2, 0);
      dummy.scale.setScalar(sc);
      dummy.updateMatrix();
      if (rand() < 0.22) flowerXfs.push(dummy.matrix.clone());
      else grassXfs.push(dummy.matrix.clone());
    }
    spawnInstanced(makeCrossedTuftGeo(0.95, 0.78), this.tex.grassTuft, grassXfs);
    spawnInstanced(makeCrossedTuftGeo(0.80, 0.96), this.tex.flowerTuft, flowerXfs);

    const fernXfs = [], heliXfs = [];
    for (let k = 0; k < 110; k++) {
      const ang = rand() * Math.PI * 2;
      const rad = LAKE_RADIUS - 3.5 + rand() * 13.0;
      const lx = LAKE_CENTER.x + Math.cos(ang) * rad;
      const lz = LAKE_CENTER.y + Math.sin(ang) * rad;
      const ly = getTerrainHeight(lx, lz);
      if (ly < WATER_LEVEL + 0.05) continue;
      const sc = 0.78 + rand() * 0.45;
      dummy.position.set(lx, ly + 0.28 * sc, lz);
      dummy.rotation.set(0, rand() * Math.PI * 2, 0);
      dummy.scale.setScalar(sc);
      dummy.updateMatrix();
      if (k % 4 === 0) heliXfs.push(dummy.matrix.clone());
      else fernXfs.push(dummy.matrix.clone());
    }
    spawnInstanced(makeCrossedTuftGeo(0.96, 0.72), this.tex.broadleaf, fernXfs);
    spawnInstanced(makeCrossedTuftGeo(0.74, 1.05), this.tex.heliconia, heliXfs);

    // Animated Butterflies
    const tUni = this.shaderTimeUniforms[0];
    const bfMat = new THREE.ShaderMaterial({
      side: THREE.DoubleSide,
      uniforms: { uTime: tUni },
      vertexShader: `
        attribute float aSeed; varying vec2 vUv; varying float vSeed; uniform float uTime;
        void main() {
          vUv = uv; vSeed = aSeed; vec3 p = position;
          float phase = aSeed * 19.0;
          float flap = sin(uTime * 14.0 + phase) * 0.85;
          p.y += abs(p.x) * flap + sin(uTime * 2.4 + phase) * 0.25;
          p.x += sin(uTime * 1.1 + phase) * 0.35;
          p.z += cos(uTime * 0.9 + phase) * 0.35;
          gl_Position = projectionMatrix * modelViewMatrix * instanceMatrix * vec4(p, 1.0);
        }
      `,
      fragmentShader: `
        varying vec2 vUv; varying float vSeed;
        void main() {
          float wing = smoothstep(0.02, 0.14, abs(vUv.x - 0.5)) * (1.0 - smoothstep(0.32, 0.50, length(vUv - 0.5)));
          if (wing < 0.22) discard;
          gl_FragColor = vec4(mix(vec3(0.18, 0.62, 0.96), vec3(0.95, 0.65, 0.16), step(0.5, fract(vSeed * 3.7))), 1.0);
        }
      `,
    });
    const bfGeo = new THREE.PlaneGeometry(0.36, 0.25);
    bfGeo.rotateX(-Math.PI / 2);
    const bfCount = 32;
    const seeds = new Float32Array(bfCount);
    for (let i = 0; i < bfCount; i++) seeds[i] = rand();
    bfGeo.setAttribute('aSeed', new THREE.InstancedBufferAttribute(seeds, 1));
    const bfMesh = new THREE.InstancedMesh(bfGeo, bfMat, bfCount);
    for (let i = 0; i < bfCount; i++) {
      let bx, bz;
      if (i < 20) {
        const ang = rand() * Math.PI * 2;
        const r = 6 + rand() * (LAKE_RADIUS - 6);
        bx = LAKE_CENTER.x - 8 + Math.cos(ang) * r * 0.7;
        bz = LAKE_CENTER.y + Math.sin(ang) * r * 0.7;
      } else {
        bx = (rand() * 2 - 1) * 42;
        bz = (rand() * 2 - 1) * 42;
      }
      const by = Math.max(WATER_LEVEL + 1.0, getTerrainHeight(bx, bz) + 0.8 + rand() * 1.8);
      dummy.position.set(bx, by, bz);
      dummy.rotation.set(0, rand() * Math.PI * 2, 0);
      dummy.scale.setScalar(1);
      dummy.updateMatrix();
      bfMesh.setMatrixAt(i, dummy.matrix);
    }
    bfMesh.instanceMatrix.needsUpdate = true;
    this.root.add(bfMesh);
  }

  async _buildBuildings() {
    const specs = [
      { path: './assets/models/buildings/Building1_Large.glb', pos: [-28, 0, -28], rot: 0, scale: 2.4, foot: [19, 8] },
      { path: './assets/models/buildings/Building2_Large.glb', pos: [-28, 0, -74], rot: 180, scale: 2.4, foot: [14, 7] },
      { path: './assets/models/buildings/Building3_Small.glb', pos: [-74, 0, -28], rot: 90, scale: 2.4, foot: [11, 8] },
      { path: './assets/models/buildings/Building3_Big.glb', pos: [28, 0, -28], rot: 0, scale: 2.4, foot: [12, 11] },
      { path: './assets/models/buildings/Building4.glb', pos: [28, 0, -74], rot: 180, scale: 2.4, foot: [12, 10] },
      { path: './assets/models/buildings/Building1_Small.glb', pos: [74, 0, -28], rot: -90, scale: 2.4, foot: [9, 7] },
      { path: './assets/models/buildings/Building2_Small.glb', pos: [28, 0, 28], rot: 180, scale: 2.4, foot: [9, 7] },
      { path: './assets/models/buildings/Building1_Large.glb', pos: [74, 0, 28], rot: -90, scale: 2.4, foot: [8, 19] },
      { path: './assets/models/buildings/Building4.glb', pos: [28, 0, 74], rot: 0, scale: 2.4, foot: [12, 10] },
      { path: './assets/models/buildings/House1.glb', pos: [-26, 0, 26], rot: 180, scale: 2.5, foot: [10, 7] },
      { path: './assets/models/buildings/House2.glb', pos: [-26, 0, 74], rot: 0, scale: 2.5, foot: [9, 8] },
      { path: './assets/models/buildings/House1.glb', pos: [-74, 0, 28], rot: 90, scale: 2.5, foot: [7, 10] },
      { path: './assets/models/buildings/House2.glb', pos: [74, 0, 74], rot: -90, scale: 2.5, foot: [8, 9] },
    ];

    await Promise.all(specs.map(async (spec) => {
      const m = await this._spawnProp(spec.path, spec.pos, spec.rot, spec.scale, true, 0.94);
      if (m) this.buildingFootprints.push({ x: spec.pos[0], z: spec.pos[2], w: spec.foot[0], h: spec.foot[1] });
    }));
  }

  async _buildVehiclesAndFurniture() {
    const vehicles = [
      ['./assets/models/props/car_sedan.glb', [4.2, 0.02, 26], 0],
      ['./assets/models/props/car_suv.glb', [-4.2, 0.02, -32], 180],
      ['./assets/models/props/truck_pickup.glb', [36, 0.02, -4], -90],
      ['./assets/models/props/car_sedan.glb', [-34, 0.02, 4], 90],
      ['./assets/models/props/car_suv.glb', [54, 0.02, 40], 180],
      ['./assets/models/props/truck_pickup.glb', [-54, 0.02, -42], 0],
      ['./assets/models/props/car_sedan.glb', [14, 0.02, 54], 90],
      ['./assets/models/props/car_suv.glb', [92, 0.02, 16], -30],
    ];
    const benches = [
      [[-9.5, 0.05, 0], -90],
      [[9.5, 0.05, 0], 90],
      [[0, 0.05, -9.5], 180],
      [[0, 0.05, 9.5], 0],
    ];
    await Promise.all([
      ...vehicles.map(([p, pos, r]) => this._spawnProp(p, pos, r, 1.0, true, 0.92)),
      ...benches.map(([pos, r]) => this._spawnProp('./assets/models/props/bench_park.glb', pos, r, 1.0, true, 0.92)),
      this._spawnProp('./assets/models/props/concrete_barrier.glb', [-42, 0.02, -59.5], 0, 1.0, true),
      this._spawnProp('./assets/models/props/concrete_barrier.glb', [42, 0.02, 59.5], 0, 1.0, true),
    ]);
  }

  async _spawnCharacterEntity(modelPath, pos, isHostile, displayName, outpostIdx = -1, isQuestGiver = false) {
    const gltf = await this.assets.load(modelPath);
    const root = new THREE.Group();
    root.position.copy(pos);

    const visual = SkeletonUtils.clone(gltf.scene);
    visual.scale.setScalar(0.375);
    visual.traverse((o) => {
      if (o.isMesh) { o.castShadow = true; o.receiveShadow = true; }
    });
    root.add(visual);

    const mixer = new THREE.AnimationMixer(visual);
    const actions = {};
    for (const clip of gltf.animations) {
      const short = clip.name.replace(/^.*_(?=[A-Za-z]+$)/, '');
      const act = mixer.clipAction(clip);
      if (['Idle', 'Walk', 'Run', 'Clapping', 'Standing'].includes(short)) act.setLoop(THREE.LoopRepeat);
      else { act.setLoop(THREE.LoopOnce); act.clampWhenFinished = true; }
      actions[short] = act;
    }

    const playAnim = (name, speedScale = 1.0) => {
      const next = actions[name] || actions.Idle;
      if (!next) return;
      next.timeScale = speedScale;
      if (root.userData.curAnim === name) return;
      const prev = actions[root.userData.curAnim];
      if (prev && prev !== next) prev.fadeOut(0.18);
      next.reset().fadeIn(0.18).play();
      root.userData.curAnim = name;
    };

    if (isHostile) {
      const gunUrls = [
        './assets/models/guns_pack/AssaultRifle_1.glb',
        './assets/models/guns_pack/SubmachineGun_1.glb',
        './assets/models/guns_pack/Shotgun_1.glb',
      ];
      const gGltf = await this.assets.load(gunUrls[Math.floor(Math.random() * gunUrls.length)]);
      const gun = gGltf.scene.clone(true);
      const palmR = visual.getObjectByName('PalmR') || visual.getObjectByName('Palm.R');
      if (palmR) {
        const gp = new THREE.Group();
        gp.position.set(0.08, 0.20, 0.08);
        gp.rotation.set(0, -Math.PI / 2, THREE.MathUtils.degToRad(-82));
        gp.scale.setScalar(0.46);
        gp.add(gun);
        palmR.add(gp);
      } else {
        gun.position.set(-0.75, 2.55, 0.7);
        gun.rotation.y = -Math.PI / 2;
        gun.scale.setScalar(0.45);
        visual.add(gun);
      }

      const bg = new THREE.Mesh(new THREE.PlaneGeometry(0.92, 0.075), new THREE.MeshBasicMaterial({ color: 0x14161c, side: THREE.DoubleSide }));
      bg.position.y = 2.12;
      root.add(bg);
      const fg = new THREE.Mesh(new THREE.PlaneGeometry(0.88, 0.05), new THREE.MeshBasicMaterial({ color: 0xf23838, side: THREE.DoubleSide }));
      fg.position.y = 2.12;
      fg.position.z = 0.01;
      root.add(fg);
      root.userData.hpBg = bg;
      root.userData.hpFg = fg;
    } else if (isQuestGiver) {
      const marker = new THREE.Mesh(
        new THREE.OctahedronGeometry(0.14, 0),
        new THREE.MeshBasicMaterial({ color: 0xffd738 })
      );
      marker.position.y = 2.22;
      root.add(marker);
      root.userData.marker = marker;
    }

    const hitbox = new THREE.Mesh(
      new THREE.CylinderGeometry(0.44, 0.44, 1.85, 8),
      new THREE.MeshBasicMaterial({ visible: false })
    );
    hitbox.position.y = 0.92;
    hitbox.userData.entity = root;
    root.add(hitbox);

    root.userData = {
      ...root.userData,
      isHostile,
      displayName,
      outpostIdx,
      isQuestGiver,
      hp: isHostile ? 90 : 999,
      maxHp: isHostile ? 90 : 999,
      dead: false,
      deathTimer: 0,
      alerted: false,
      fireCooldown: 0.4 + Math.random() * 0.8,
      patrolOrigin: pos.clone(),
      patrolTarget: pos.clone(),
      waitTimer: 0.5,
      mixer,
      playAnim,
      hitbox,
      curAnim: '',
    };
    playAnim('Idle', 1.0);
    this.root.add(root);
    if (isHostile) this.enemies.push(root);
    else this.npcs.push(root);
    return root;
  }

  async _buildCharactersAndOutposts() {
    const outpostDefs = [
      { name: 'Industrial Yard', center: new THREE.Vector3(84, 0, -78), count: 4 },
      { name: 'Old Suburbs', center: new THREE.Vector3(-84, 0, 78), count: 4 },
      { name: 'Hilltop Camp', center: new THREE.Vector3(-104, getTerrainHeight(-104, -98), -98), count: 5 },
    ];
    const raiderModels = [
      './assets/models/characters_men/Male_Suit.glb',
      './assets/models/characters_men/Male_Casual.glb',
      './assets/models/characters_women/Female_Alternative.glb',
      './assets/models/characters_women/Female_TankTop.glb',
    ];

    const barrelGltf = await this.assets.load('./assets/models/props/fuel_barrel.glb');
    const tasks = [];
    for (let idx = 0; idx < outpostDefs.length; idx++) {
      const od = outpostDefs[idx];
      this.outposts.push({ name: od.name, center: od.center, total: od.count, remaining: od.count, cleared: false });
      tasks.push(this._spawnProp('./assets/models/props/watchtower.glb', [od.center.x - 5.5, od.center.y, od.center.z - 5.5], 35, 1.0, true));

      for (let k = 0; k < 4; k++) {
        const ang = k * (Math.PI * 0.5) + 0.35;
        const cx = od.center.x + Math.cos(ang) * 7.5;
        const cz = od.center.z + Math.sin(ang) * 7.5;
        const cy = getTerrainHeight(cx, cz);
        tasks.push(this._spawnProp('./assets/models/props/sandbag_bunker.glb', [cx, cy, cz], THREE.MathUtils.radToDeg(-ang) + 90, 1.15, true));

        if (k < 2) {
          const bx = od.center.x + Math.cos(ang + 0.55) * 5.2;
          const bz = od.center.z + Math.sin(ang + 0.55) * 5.2;
          const by = getTerrainHeight(bx, bz);
          const br = barrelGltf.scene.clone(true);
          br.position.set(bx, by, bz);
          br.traverse((o) => { if (o.isMesh) { o.castShadow = true; o.receiveShadow = true; } });
          const hb = new THREE.Mesh(new THREE.CylinderGeometry(0.45, 0.45, 1.25, 8), new THREE.MeshBasicMaterial({ visible: false }));
          hb.position.y = 0.6;
          hb.userData.barrel = br;
          br.add(hb);
          br.userData = { hp: 35, exploded: false, hitbox: hb };
          this.root.add(br);
          this.barrels.push(br);
          this._addBoxCollider(bx, bz, 0.8, 0.8, by + 1.3);
        }
      }
      for (let r = 0; r < od.count; r++) {
        const ang = (r / od.count) * Math.PI * 2;
        const rx = od.center.x + Math.cos(ang) * 5.0;
        const rz = od.center.z + Math.sin(ang) * 5.0;
        const ry = getTerrainHeight(rx, rz);
        tasks.push(this._spawnCharacterEntity(
          raiderModels[(idx + r) % raiderModels.length],
          new THREE.Vector3(rx, ry, rz),
          true,
          'Raider',
          idx,
          false
        ));
      }
    }

    tasks.push(this._spawnCharacterEntity('./assets/models/characters_men/Male_Suit.glb', new THREE.Vector3(5.5, 0.05, -7.5), false, 'Commander Vance', -1, true));
    const citizens = [
      ['./assets/models/characters_women/Female_Casual.glb', -11, 8],
      ['./assets/models/characters_men/Male_Shirt.glb', 12, 11],
      ['./assets/models/characters_women/Female_Dress.glb', -14, -16],
      ['./assets/models/characters_men/Male_LongSleeve.glb', 16, -14],
      ['./assets/models/characters_women/Female_TankTop.glb', -36, 10],
      ['./assets/models/characters_men/Male_Casual.glb', 38, 8],
    ];
    for (const [mpath, cx, cz] of citizens) {
      tasks.push(this._spawnCharacterEntity(mpath, new THREE.Vector3(cx, 0.05, cz), false, 'Citizen', -1, false));
    }

    await Promise.all(tasks);
  }

  async _buildPickups() {
    const drops = [
      { type: 'weapon', id: 'revolver', model: './assets/models/guns_pack/Revolver_1.glb', x: -10, z: -10, respawn: 0 },
      { type: 'weapon', id: 'p90', model: './assets/models/guns_pack/SubmachineGun_1.glb', x: 46, z: -48, respawn: 0 },
      { type: 'weapon', id: 'shotgun', model: './assets/models/guns_pack/Shotgun_1.glb', x: -48, z: 48, respawn: 0 },
      { type: 'weapon', id: 'sniper', model: './assets/models/guns_pack/SniperRifle_1.glb', x: 84, z: -68, respawn: 0 },
      { type: 'weapon', id: 'rifle', model: './assets/models/guns_pack/AssaultRifle_1.glb', x: -84, z: 68, respawn: 0 },
      { type: 'health', id: '', model: '', x: -8, z: 12, respawn: 22 },
      { type: 'ammo', id: '', model: '', x: 9, z: 12, respawn: 20 },
      { type: 'health', id: '', model: '', x: 54, z: 0, respawn: 25 },
      { type: 'ammo', id: '', model: '', x: -54, z: 0, respawn: 25 },
    ];
    await Promise.all(drops.map(async (d) => {
      await this.spawnPickup(d.type, d.id, d.model, d.x, d.z, d.respawn);
    }));
  }

  async spawnPickup(type, weaponId, modelPath, x, z, respawnTime = 0) {
    const g = new THREE.Group();
    const y = getTerrainHeight(x, z) + 0.05;
    g.position.set(x, y, z);
    const pivot = new THREE.Group();
    pivot.position.y = 0.95;
    g.add(pivot);

    let accent = 0x38d8ff;
    if (type === 'health') {
      accent = 0x3bf06e;
      pivot.add(new THREE.Mesh(new THREE.BoxGeometry(0.55, 0.38, 0.38), new THREE.MeshStandardMaterial({ color: 0xeaf0f0 })));
      const cmat = new THREE.MeshStandardMaterial({ color: 0x2bd655, emissive: 0x2bd655 });
      pivot.add(new THREE.Mesh(new THREE.BoxGeometry(0.28, 0.09, 0.41), cmat));
      pivot.add(new THREE.Mesh(new THREE.BoxGeometry(0.09, 0.28, 0.41), cmat));
    } else if (type === 'ammo') {
      accent = 0xffc832;
      pivot.add(new THREE.Mesh(new THREE.BoxGeometry(0.58, 0.36, 0.36), new THREE.MeshStandardMaterial({ color: 0x3d5738 })));
    } else if (modelPath) {
      const gltf = await this.assets.load(modelPath);
      const m = gltf.scene.clone(true);
      m.scale.setScalar(0.26);
      pivot.add(m);
    }

    const ring = new THREE.Mesh(
      new THREE.CylinderGeometry(0.75, 0.82, 0.05, 18),
      new THREE.MeshBasicMaterial({ color: accent, transparent: true, opacity: 0.48 })
    );
    ring.position.y = 0.04;
    g.add(ring);

    g.userData = { type, weaponId, respawnTime, active: true, timer: 0, pivot, ring, spinT: 0 };
    this.root.add(g);
    this.pickups.push(g);
  }

  addTracer(start, end, color = 0xffe472) {
    const dist = start.distanceTo(end);
    if (dist < 0.05) return;
    const mat = new THREE.MeshBasicMaterial({ color, transparent: true, opacity: 0.9 });
    const mesh = new THREE.Mesh(new THREE.BoxGeometry(0.025, 0.025, dist), mat);
    mesh.position.copy(start).add(end).multiplyScalar(0.5);
    mesh.lookAt(end);
    this.root.add(mesh);
    this.tracers.push({ mesh, life: 0.09, age: 0 });
  }

  addImpactSparks(pos, normal, color = 0xffcc55, count = 5, isExplosion = false) {
    const grp = new THREE.Group();
    grp.position.copy(pos).addScaledVector(normal, 0.05);
    const items = [];
    if (isExplosion) {
      const core = new THREE.Mesh(
        new THREE.SphereGeometry(0.6, 12, 8),
        new THREE.MeshBasicMaterial({ color: 0xff8824, transparent: true, opacity: 0.95 })
      );
      grp.add(core);
      items.push({ mesh: core, vel: new THREE.Vector3(0, 1.4, 0), isCore: true });
    }
    for (let i = 0; i < count; i++) {
      const sz = isExplosion ? 0.14 : 0.05;
      const m = new THREE.Mesh(
        new THREE.BoxGeometry(sz, sz, sz),
        new THREE.MeshBasicMaterial({ color: (isExplosion && i % 2 === 1) ? 0x3a3632 : color, transparent: true, opacity: 0.95 })
      );
      const d = normal.clone().add(new THREE.Vector3((Math.random() - 0.5) * 1.8, Math.random() * 1.2, (Math.random() - 0.5) * 1.8)).normalize();
      m.position.set(0, 0, 0);
      grp.add(m);
      items.push({ mesh: m, vel: d.multiplyScalar(isExplosion ? 6 + Math.random() * 9 : 3 + Math.random() * 4.5), isCore: false });
    }
    this.root.add(grp);
    this.fxSystems.push({ grp, items, age: 0, life: isExplosion ? 0.65 : 0.26 });
  }

  update(dt, playerPos, camPos, stateApi) {
    for (const u of this.shaderTimeUniforms) u.value += dt;

    for (let i = this.tracers.length - 1; i >= 0; i--) {
      const tr = this.tracers[i];
      tr.age += dt;
      if (tr.age >= tr.life) {
        this.root.remove(tr.mesh);
        tr.mesh.geometry.dispose(); tr.mesh.material.dispose();
        this.tracers.splice(i, 1);
      } else {
        tr.mesh.material.opacity = 1.0 - tr.age / tr.life;
      }
    }

    for (let i = this.fxSystems.length - 1; i >= 0; i--) {
      const fx = this.fxSystems[i];
      fx.age += dt;
      const k = fx.age / fx.life;
      if (fx.age >= fx.life) {
        this.root.remove(fx.grp);
        this.fxSystems.splice(i, 1);
        continue;
      }
      for (const it of fx.items) {
        if (it.isCore) {
          it.mesh.scale.setScalar(1 + k * 5.2);
          it.mesh.material.opacity = Math.max(0, 1 - k * 1.2);
        } else {
          it.mesh.position.addScaledVector(it.vel, dt);
          it.vel.y -= 14 * dt;
          it.mesh.rotation.x += 5 * dt;
          it.mesh.material.opacity = Math.max(0, 1 - k);
        }
      }
    }

    for (let i = this.pickups.length - 1; i >= 0; i--) {
      const pk = this.pickups[i];
      const ud = pk.userData;
      if (!ud.active) {
        if (ud.respawnTime > 0) {
          ud.timer -= dt;
          if (ud.timer <= 0) { ud.active = true; ud.pivot.visible = true; ud.ring.visible = true; }
        }
        continue;
      }
      ud.spinT += dt;
      ud.pivot.rotation.y += dt * 1.8;
      ud.pivot.position.y = 0.92 + Math.sin(ud.spinT * 2.6) * 0.14;
      if (pk.position.distanceTo(playerPos) < 1.85) {
        const ok = stateApi.collectPickup(ud);
        if (ok) {
          audio.playPickup();
          if (ud.respawnTime > 0) {
            ud.active = false; ud.timer = ud.respawnTime; ud.pivot.visible = false; ud.ring.visible = false;
          } else {
            this.root.remove(pk); this.pickups.splice(i, 1);
          }
        }
      }
    }

    for (const npc of this.npcs) {
      const ud = npc.userData;
      ud.mixer.update(dt);
      if (ud.isQuestGiver) {
        const d = npc.position.distanceTo(playerPos);
        if (d < 9.0) {
          npc.rotation.y = Math.atan2(playerPos.x - npc.position.x, playerPos.z - npc.position.z);
          ud.playAnim(stateApi.allOutpostsCleared ? 'Clapping' : 'Idle', 1.0);
        } else {
          ud.playAnim('Idle', 1.0);
        }
        if (ud.marker) {
          ud.marker.rotation.y += dt * 2.4;
          ud.marker.position.y = 2.22 + Math.sin(performance.now() * 0.004) * 0.07;
        }
      } else {
        this._stepPatrol(npc, 2.2, 14, dt);
      }
    }

    for (let i = this.enemies.length - 1; i >= 0; i--) {
      const en = this.enemies[i];
      const ud = en.userData;
      ud.mixer.update(dt);
      if (ud.dead) {
        ud.deathTimer += dt;
        if (ud.deathTimer >= 3.2) { this.root.remove(en); this.enemies.splice(i, 1); }
        continue;
      }

      ud.fireCooldown = Math.max(0, ud.fireCooldown - dt);
      const dist = en.position.distanceTo(playerPos);
      if (dist <= 35) ud.alerted = true;

      if (ud.alerted && !stateApi.isGameOver && dist < 56) {
        en.rotation.y = Math.atan2(playerPos.x - en.position.x, playerPos.z - en.position.z);
        if (dist > 15) {
          const dir = new THREE.Vector3(playerPos.x - en.position.x, 0, playerPos.z - en.position.z).normalize();
          en.position.x += dir.x * 5.2 * dt;
          en.position.z += dir.z * 5.2 * dt;
          this.resolveHorizontalCollision(en.position, 0.45);
          en.position.y = getTerrainHeight(en.position.x, en.position.z);
          ud.playAnim('Run', 1.05);
        } else {
          ud.playAnim('Idle', 1.0);
        }
        if (dist <= 25 && ud.fireCooldown <= 0) {
          ud.fireCooldown = 0.9 + Math.random() * 0.55;
          const muzzle = en.position.clone().add(new THREE.Vector3(0, 1.38, 0));
          const aimPt = playerPos.clone().add(new THREE.Vector3((Math.random() - 0.5) * 0.8, 1.25 + (Math.random() - 0.5) * 0.4, (Math.random() - 0.5) * 0.8));
          const hitPlayer = Math.random() < 0.55;
          this.addTracer(muzzle, hitPlayer ? aimPt : aimPt.clone().add(new THREE.Vector3(1.2, 0.5, 1.2)), 0xff5540);
          audio.playShot('rifle');
          if (hitPlayer) stateApi.damagePlayer(8);
        }
      } else {
        ud.alerted = false;
        this._stepPatrol(en, 3.0, 12, dt);
      }

      if (ud.hpBg) { ud.hpBg.lookAt(camPos); ud.hpFg.lookAt(camPos); }
    }
  }

  _stepPatrol(ent, speed, radius, dt) {
    const ud = ent.userData;
    const dx = ud.patrolTarget.x - ent.position.x;
    const dz = ud.patrolTarget.z - ent.position.z;
    const flat = Math.hypot(dx, dz);
    if (flat < 1.2) {
      ud.playAnim('Idle', 1.0);
      ud.waitTimer -= dt;
      if (ud.waitTimer <= 0) {
        const ang = Math.random() * Math.PI * 2;
        const rad = 3 + Math.random() * radius;
        ud.patrolTarget.set(ud.patrolOrigin.x + Math.cos(ang) * rad, 0, ud.patrolOrigin.z + Math.sin(ang) * rad);
        ud.waitTimer = 1.2 + Math.random() * 1.8;
      }
    } else {
      ent.position.x += (dx / flat) * speed * dt;
      ent.position.z += (dz / flat) * speed * dt;
      this.resolveHorizontalCollision(ent.position, 0.45);
      ent.position.y = getTerrainHeight(ent.position.x, ent.position.z);
      ent.rotation.y = Math.atan2(dx, dz);
      ud.playAnim('Walk', 0.95);
    }
  }
}
