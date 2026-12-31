import * as THREE from 'three';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import * as SkeletonUtils from 'three/examples/jsm/utils/SkeletonUtils.js';
import { createWorldTextures } from './textures.js';
import { audio } from './audio.js';

export const WORLD_HALF = 210;
export const LAKE_CENTER = new THREE.Vector2(126, 34);
export const LAKE_RADIUS = 28;
export const WATER_LEVEL = -0.45;

export function getTerrainHeight(x, z) {
  const maxAbs = Math.max(Math.abs(x), Math.abs(z));
  let baseH = 0;
  if (maxAbs > 88) {
    const campD = Math.hypot(x + 104, z + 98);
    const hill = Math.sin(x * 0.032) * Math.cos(z * 0.029) * 4.2 + Math.sin((x + z) * 0.018) * 2.8;
    const radialRise = Math.min(1, Math.max(0, (maxAbs - 88) / 68));
    const edgeWall = Math.pow(Math.min(1, Math.max(0, (maxAbs - 148) / 56)), 1.65) * 24;
    baseH = (hill + 3.4) * radialRise + edgeWall;
    if (campD < 24) {
      const k = Math.min(1, Math.max(0, (campD - 14) / 10));
      baseH = 4.6 + (baseH - 4.6) * k;
    }
  }
  const lakeD = Math.hypot(x - LAKE_CENTER.x, z - LAKE_CENTER.y);
  if (lakeD < LAKE_RADIUS + 10) {
    const t = Math.min(1, Math.max(0, 1 - lakeD / (LAKE_RADIUS + 4)));
    const s = t * t * (3 - 2 * t);
    baseH = baseH + (-3.4 - baseH) * s;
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

    this.colliders = []; // { minX, maxX, minZ, maxZ, maxY }
    this.buildingFootprints = []; // for minimap
    this.streetLights = [];
    this.shaderTimeUniforms = [];
    this.grassInstanced = []; // { mesh, fullCount }
    this.tracers = [];
    this.npcs = [];
    this.enemies = [];
    this.pickups = [];
    this.outposts = [];
  }

  async build() {
    this._buildTerrain();
    this._buildRoadsAndPlaza();
    this._buildLagoonAndBridge();
    this._buildStreetlamps();
    this._buildNatureAndFoliage();
    await Promise.all([
      this._buildBuildings(),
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
          // Inside box: push out shortest axis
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
    // Suspension bridge deck height
    if (x >= LAKE_CENTER.x - 30 && x <= LAKE_CENTER.x - 12 && Math.abs(z - LAKE_CENTER.y) <= 1.7) {
      h = Math.max(h, 0.36);
    }
    // Central Plaza slab
    if (Math.abs(x) <= 15 && Math.abs(z) <= 15) {
      h = Math.max(h, 0.05);
    }
    return h;
  }

  _buildTerrain() {
    const geo = new THREE.PlaneGeometry(WORLD_HALF * 2, WORLD_HALF * 2, 72, 72);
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
      normalScale: new THREE.Vector2(0.8, 0.8),
      roughness: 0.9,
      metalness: 0.04,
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
          vec2 wuv = vWorldPos.xz * 0.14;
          vec2 wuvFine = vWorldPos.xz * 0.52;
          vec3 gCol = texture2D(map, wuv).rgb * (0.82 + 0.36 * texture2D(map, wuvFine).g);
          vec3 rCol = texture2D(uRockAlb, vWorldPos.xz * 0.08).rgb * (0.85 + 0.30 * texture2D(uRockAlb, vWorldPos.xz * 0.33).r);
          vec3 sCol = texture2D(uSnowAlb, vWorldPos.xz * 0.10).rgb;
          float slope = 1.0 - clamp(vWorldNrm.y, 0.0, 1.0);
          float rockMix = smoothstep(0.14, 0.38, slope);
          float shoreMix = 1.0 - smoothstep(-0.35, 0.45, vWorldPos.y);
          float snowMix = smoothstep(15.5, 22.0, vWorldPos.y) * (1.0 - smoothstep(0.32, 0.58, slope));
          vec3 finalCol = mix(gCol, rCol, max(rockMix, shoreMix * 0.78));
          finalCol = mix(finalCol, sCol, snowMix);
          diffuseColor.rgb *= finalCol * 3.0;
        `);
    };

    const terrain = new THREE.Mesh(geo, mat);
    terrain.receiveShadow = true;
    terrain.name = 'Terrain';
    this.root.add(terrain);
  }

  _buildRoadsAndPlaza() {
    const roadMat = new THREE.MeshStandardMaterial({
      map: this.tex.asphalt.albedo,
      normalMap: this.tex.asphalt.normal,
      normalScale: new THREE.Vector2(0.7, 0.7),
      roughness: 0.92,
      metalness: 0.05,
    });
    const addSlab = (w, h, d, x, y, z, mat) => {
      const m = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), mat);
      m.position.set(x, y, z);
      m.receiveShadow = true;
      this.root.add(m);
      return m;
    };

    // Plaza stone tiles
    const stoneAlb = this.tex.stone.albedo.clone();
    stoneAlb.repeat.set(6, 6);
    stoneAlb.needsUpdate = true;
    const stoneNrm = this.tex.stone.normal.clone();
    stoneNrm.repeat.set(6, 6);
    stoneNrm.needsUpdate = true;
    const plazaMat = new THREE.MeshStandardMaterial({
      map: stoneAlb,
      normalMap: stoneNrm,
      normalScale: new THREE.Vector2(0.85, 0.85),
      roughness: 0.88,
      metalness: 0.06,
    });
    const trimMat = new THREE.MeshStandardMaterial({
      map: stoneAlb,
      normalMap: stoneNrm,
      color: 0xbac0c8,
      roughness: 0.9,
    });
    addSlab(30, 0.04, 30, 0, 0.02, 0, trimMat);
    addSlab(26, 0.05, 26, 0, 0.028, 0, plazaMat);
    addSlab(11, 0.055, 11, 0, 0.034, 0, trimMat);

    // Asphalt roads
    const roadMatNS = roadMat.clone();
    roadMatNS.map = this.tex.asphalt.albedo.clone();
    roadMatNS.map.repeat.set(2, 24);
    roadMatNS.map.needsUpdate = true;
    addSlab(11, 0.03, 180, 0, 0.015, 0, roadMatNS);
    addSlab(180, 0.03, 11, 0, 0.017, 0, roadMatNS);
    addSlab(156, 0.03, 9, 0, 0.015, -54, roadMat);
    addSlab(156, 0.03, 9, 0, 0.015, 54, roadMat);
    addSlab(9, 0.03, 156, -54, 0.015, 0, roadMat);
    addSlab(9, 0.03, 156, 54, 0.015, 0, roadMat);

    // Road center stripes
    const stripeMat = new THREE.MeshStandardMaterial({ color: 0xd4b038, roughness: 0.82 });
    for (let o = -80; o <= 80; o += 10) {
      if (Math.abs(o) > 16) {
        addSlab(0.28, 0.01, 4.2, 0, 0.036, o, stripeMat);
        addSlab(4.2, 0.01, 0.28, o, 0.036, 0, stripeMat);
      }
    }

    // Central Monument
    const base = addSlab(4.2, 0.8, 4.2, 0, 0.4, 0, trimMat);
    base.castShadow = true;
    const obeliskMat = new THREE.MeshStandardMaterial({ color: 0x2a5a8e, metalness: 0.48, roughness: 0.32 });
    const obelisk = addSlab(1.2, 3.6, 1.2, 0, 2.4, 0, obeliskMat);
    obelisk.castShadow = true;
    this._addBoxCollider(0, 0, 4.3, 4.3, 5.0);
  }

  _buildLagoonAndBridge() {
    // Animated Fresnel Water Shader
    const tUni = { value: 0 };
    this.shaderTimeUniforms.push(tUni);
    const waterMat = new THREE.ShaderMaterial({
      transparent: true,
      uniforms: {
        uTime: tUni,
        uNormal: { value: this.tex.water.normal },
      },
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
          vec2 uv1 = vUv * 5.5 + vec2(uTime * 0.025, uTime * 0.018);
          vec2 uv2 = vUv * 7.2 + vec2(-uTime * 0.020, uTime * 0.030);
          vec3 n1 = texture2D(uNormal, uv1).rgb * 2.0 - 1.0;
          vec3 n2 = texture2D(uNormal, uv2).rgb * 2.0 - 1.0;
          vec3 nrm = normalize(vec3((n1.xy + n2.xy) * 0.45, 1.0));
          vec3 viewDir = normalize(cameraPosition - vWorldPos);
          float fresnel = pow(1.0 - clamp(dot(nrm, viewDir), 0.0, 1.0), 2.5);
          vec3 deep = vec3(0.03, 0.16, 0.22);
          vec3 sky = vec3(0.45, 0.62, 0.78);
          float edge = smoothstep(0.36, 0.49, length(vUv - 0.5));
          vec3 col = mix(deep, sky, clamp(fresnel * 0.85 + 0.15, 0.0, 0.94));
          col = mix(col, vec3(0.75, 0.83, 0.88), edge * 0.45);
          gl_FragColor = vec4(col, mix(0.88, 0.66, edge));
        }
      `,
    });
    const water = new THREE.Mesh(new THREE.PlaneGeometry(LAKE_RADIUS * 2.15, LAKE_RADIUS * 2.15, 16, 16), waterMat);
    water.rotation.x = -Math.PI / 2;
    water.position.set(LAKE_CENTER.x, WATER_LEVEL, LAKE_CENTER.y);
    this.root.add(water);

    // Weathered Plank & Rope Bridge
    const plankMat = new THREE.MeshStandardMaterial({
      map: this.tex.planks.albedo,
      normalMap: this.tex.planks.normal,
      roughness: 0.88,
    });
    const postMat = new THREE.MeshStandardMaterial({
      map: this.tex.bark.albedo,
      normalMap: this.tex.bark.normal,
      color: 0x9b8672,
      roughness: 0.88,
    });
    const ropeMat = new THREE.MeshStandardMaterial({ color: 0x8b7350, roughness: 0.95 });

    for (let i = 0; i < 22; i++) {
      const t = i / 21;
      const px = -29.5 + t * 17.0;
      const sag = -Math.sin(t * Math.PI) * 0.14;
      const m = new THREE.Mesh(new THREE.BoxGeometry(0.62, 0.14, 3.1), plankMat);
      m.position.set(LAKE_CENTER.x + px, 0.34 + sag, LAKE_CENTER.y);
      m.rotation.x = Math.sin(i * 1.7) * 0.025;
      m.castShadow = true;
      m.receiveShadow = true;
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

    // Glowing Bridge Lanterns
    const lantMat = new THREE.MeshStandardMaterial({
      color: 0xffd973,
      emissive: 0xffb84d,
      emissiveIntensity: 2.2,
    });
    for (const pz of [-1.45, 1.45]) {
      const l = new THREE.Mesh(new THREE.BoxGeometry(0.30, 0.34, 0.30), lantMat);
      l.position.set(LAKE_CENTER.x - 12.6, 1.54, LAKE_CENTER.y + pz);
      this.root.add(l);
      const pt = new THREE.PointLight(0xffb858, 2.8, 13);
      pt.position.set(LAKE_CENTER.x - 12.6, 1.75, LAKE_CENTER.y + pz);
      this.root.add(pt);
      this.streetLights.push(pt);
    }

    // Cliff & Multi-Stream Animated Waterfall
    const cliffMat = new THREE.MeshStandardMaterial({
      map: this.tex.rock.albedo,
      normalMap: this.tex.rock.normal,
      roughness: 0.92,
    });
    const addCliff = (cx, cz, sx, sy, sz) => {
      const m = new THREE.Mesh(new THREE.BoxGeometry(sx, sy, sz), cliffMat);
      m.position.set(cx, sy * 0.5 - 2, cz);
      m.castShadow = true; m.receiveShadow = true;
      this.root.add(m);
      this._addBoxCollider(cx, cz, sx, sz, sy);
    };
    addCliff(LAKE_CENTER.x + 28, LAKE_CENTER.y - 6.8, 10, 16, 8.5);
    addCliff(LAKE_CENTER.x + 28, LAKE_CENTER.y + 6.8, 10, 16, 8.5);
    addCliff(LAKE_CENTER.x + 31.5, LAKE_CENTER.y, 6, 16, 16);

    const wfMat = new THREE.ShaderMaterial({
      transparent: true,
      depthWrite: false,
      side: THREE.DoubleSide,
      uniforms: { uTime: tUni, uNoise: { value: this.tex.water.albedo } },
      vertexShader: `varying vec2 vUv; void main(){ vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }`,
      fragmentShader: `
        uniform float uTime;
        uniform sampler2D uNoise;
        varying vec2 vUv;
        void main() {
          float edgeX = smoothstep(0.0, 0.16, vUv.x) * (1.0 - smoothstep(0.84, 1.0, vUv.x));
          float streamSplit = 0.52 + 0.48 * sin(vUv.x * 26.0 + sin(vUv.y * 5.0 + uTime * 2.0) * 0.8);
          float n1 = texture2D(uNoise, vUv * vec2(2.5, 4.5) + vec2(0.0, uTime * 1.65)).r;
          float n2 = texture2D(uNoise, vUv * vec2(4.5, 6.5) + vec2(0.0, uTime * 2.25)).g;
          float foam = smoothstep(0.25, 0.80, n1 * 0.6 + n2 * 0.4);
          float splash = smoothstep(0.75, 1.0, 1.0 - vUv.y);
          vec3 col = mix(vec3(0.45, 0.72, 0.86), vec3(0.95, 0.98, 1.0), clamp(foam * 0.85 + splash * 0.55, 0.0, 1.0));
          gl_FragColor = vec4(col, clamp(edgeX * (0.45 + streamSplit * 0.45 + splash * 0.35), 0.0, 0.9));
        }
      `,
    });
    const wf = new THREE.Mesh(new THREE.PlaneGeometry(5.6, 13.5), wfMat);
    wf.position.set(LAKE_CENTER.x + 25.5, 6.0, LAKE_CENTER.y);
    wf.rotation.y = -Math.PI / 2;
    this.root.add(wf);

    // Sunbeam Rays
    const rayMat = new THREE.ShaderMaterial({
      transparent: true,
      depthWrite: false,
      blending: THREE.AdditiveBlending,
      side: THREE.DoubleSide,
      uniforms: { uTime: tUni },
      vertexShader: `varying vec2 vUv; void main(){ vUv=uv; gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.0); }`,
      fragmentShader: `
        uniform float uTime;
        varying vec2 vUv;
        void main() {
          float hx = smoothstep(0.0, 0.35, vUv.x) * (1.0 - smoothstep(0.65, 1.0, vUv.x));
          float vy = smoothstep(0.0, 0.25, vUv.y) * (1.0 - smoothstep(0.55, 1.0, vUv.y));
          float shimmer = 0.85 + 0.15 * sin(uTime * 0.8 + vUv.x * 6.0);
          gl_FragColor = vec4(vec3(1.0, 0.91, 0.72) * shimmer, hx * vy * 0.11);
        }
      `,
    });
    for (let i = 0; i < 3; i++) {
      const r = new THREE.Mesh(new THREE.PlaneGeometry(7, 22), rayMat);
      r.position.set(LAKE_CENTER.x - 12 + i * 11, 8.5, LAKE_CENTER.y + (i - 1) * 7);
      r.rotation.set(0.2, -0.6, -0.38);
      this.root.add(r);
    }
  }

  _buildStreetlamps() {
    const poleMat = new THREE.MeshStandardMaterial({ color: 0x242830, metalness: 0.7, roughness: 0.4 });
    const bulbMat = new THREE.MeshStandardMaterial({ color: 0xffe4a0, emissive: 0xffc668, emissiveIntensity: 2.2 });
    const positions = [
      [7.5, 18], [-7.5, -18], [18, 7.5], [-18, -7.5],
      [7.5, 44], [-7.5, -44], [44, 7.5], [-44, -7.5],
    ];
    for (const [lx, lz] of positions) {
      const pole = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.12, 4.6, 8), poleMat);
      pole.position.set(lx, 2.3, lz);
      pole.castShadow = true;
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

  _buildNatureAndFoliage() {
    const rand = seededRand(42077);
    const trunkMat = new THREE.MeshStandardMaterial({ map: this.tex.bark.albedo, normalMap: this.tex.bark.normal, roughness: 0.94 });
    const pineMat = new THREE.MeshStandardMaterial({
      map: this.tex.pineBranch,
      alphaTest: 0.42,
      side: THREE.DoubleSide,
      roughness: 0.85,
    });
    const rockMat = new THREE.MeshStandardMaterial({ map: this.tex.rock.albedo, normalMap: this.tex.rock.normal, roughness: 0.92 });

    let placed = 0;
    let attempts = 0;
    while (placed < 92 && attempts < 500) {
      attempts++;
      const rx = (rand() * 2 - 1) * 168;
      const rz = (rand() * 2 - 1) * 168;
      if (Math.abs(rx) < 14 || Math.abs(rz) < 14) continue;
      if (Math.abs(Math.abs(rx) - 54) < 11 || Math.abs(Math.abs(rz) - 54) < 11) continue;
      if (Math.hypot(rx - LAKE_CENTER.x, rz - LAKE_CENTER.y) < LAKE_RADIUS + 2) continue;
      if (Math.abs(rx) < 82 && Math.abs(rz) < 82 && rand() < 0.65) continue;
      const ry = getTerrainHeight(rx, rz);
      if (rand() < 0.78) {
        const s = 0.9 + rand() * 0.75;
        const g = new THREE.Group();
        g.position.set(rx, ry, rz);
        const trunk = new THREE.Mesh(new THREE.CylinderGeometry(0.14 * s, 0.28 * s, 3.6 * s, 7), trunkMat);
        trunk.position.y = 1.8 * s;
        trunk.castShadow = true;
        g.add(trunk);
        for (let tier = 0; tier < 3; tier++) {
          const tw = (2.8 - tier * 0.62) * s;
          const th = (2.2 - tier * 0.25) * s;
          const ty = (2.3 + tier * 1.15) * s;
          for (const deg of [0, 60, 120]) {
            const card = new THREE.Mesh(new THREE.PlaneGeometry(tw, th), pineMat);
            card.position.y = ty;
            card.rotation.y = THREE.MathUtils.degToRad(deg);
            g.add(card);
          }
        }
        this.root.add(g);
        this._addBoxCollider(rx, rz, 0.7 * s, 0.7 * s, ry + 4 * s);
      } else {
        const s = 0.9 + rand() * 1.3;
        const rock = new THREE.Mesh(new THREE.DodecahedronGeometry(0.85 * s, 1), rockMat);
        rock.position.set(rx, ry + 0.45 * s, rz);
        rock.scale.set(1.1, 0.75, 1.0);
        rock.castShadow = true; rock.receiveShadow = true;
        this.root.add(rock);
        this._addBoxCollider(rx, rz, 1.5 * s, 1.5 * s, ry + 1.4 * s);
      }
      placed++;
    }

    // Crossed tuft geometry helper
    const makeCrossedTuftGeo = (w, h) => {
      const g1 = new THREE.PlaneGeometry(w, h);
      const g2 = new THREE.PlaneGeometry(w, h);
      g2.rotateY(Math.PI / 2);
      const pos1 = g1.attributes.position.array;
      const pos2 = g2.attributes.position.array;
      const uv1 = g1.attributes.uv.array;
      const uv2 = g2.attributes.uv.array;
      const idx1 = g1.index.array;
      const idx2 = g2.index.array;

      const geo = new THREE.BufferGeometry();
      const pos = new Float32Array(pos1.length + pos2.length);
      pos.set(pos1, 0); pos.set(pos2, pos1.length);
      const uvs = new Float32Array(uv1.length + uv2.length);
      uvs.set(uv1, 0); uvs.set(uv2, uv1.length);
      const nrm = new Float32Array(pos.length);
      for (let i = 0; i < nrm.length; i += 3) { nrm[i] = 0; nrm[i + 1] = 1; nrm[i + 2] = 0; }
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
      const mat = new THREE.MeshStandardMaterial({
        map: tex, alphaTest: 0.42, side: THREE.DoubleSide, roughness: 0.85,
      });
      const im = new THREE.InstancedMesh(geo, mat, transforms.length);
      transforms.forEach((m, i) => im.setMatrixAt(i, m));
      im.instanceMatrix.needsUpdate = true;
      this.root.add(im);
      this.grassInstanced.push({ mesh: im, fullCount: transforms.length });
    };

    const grassXfs = [];
    const flowerXfs = [];
    const dummy = new THREE.Object3D();
    let gAttempts = 0;
    while (grassXfs.length < 1500 && gAttempts < 6000) {
      gAttempts++;
      const x = (rand() * 2 - 1) * 160;
      const z = (rand() * 2 - 1) * 160;
      if (Math.abs(x) < 11 || Math.abs(z) < 11) continue;
      if (Math.abs(Math.abs(x) - 54) < 7 || Math.abs(Math.abs(z) - 54) < 7) continue;
      const y = getTerrainHeight(x, z);
      if (y < WATER_LEVEL + 0.12 || y > 8.5) continue;
      const sc = 0.75 + rand() * 0.6;
      dummy.position.set(x, y + 0.34 * sc, z);
      dummy.rotation.set(0, rand() * Math.PI * 2, 0);
      dummy.scale.setScalar(sc);
      dummy.updateMatrix();
      if (rand() < 0.18) flowerXfs.push(dummy.matrix.clone());
      else grassXfs.push(dummy.matrix.clone());
    }
    spawnInstanced(makeCrossedTuftGeo(0.85, 0.72), this.tex.grassTuft, grassXfs);
    spawnInstanced(makeCrossedTuftGeo(0.72, 0.88), this.tex.flowerTuft, flowerXfs);

    // Tropical Broadleaf Ferns & Heliconia Flowers around Lagoon
    const fernXfs = [];
    const heliXfs = [];
    for (let k = 0; k < 85; k++) {
      const ang = rand() * Math.PI * 2;
      const rad = LAKE_RADIUS - 3.5 + rand() * 12.0;
      const lx = LAKE_CENTER.x + Math.cos(ang) * rad;
      const lz = LAKE_CENTER.y + Math.sin(ang) * rad;
      const ly = getTerrainHeight(lx, lz);
      if (ly < WATER_LEVEL + 0.05) continue;
      const sc = 0.85 + rand() * 0.6;
      dummy.position.set(lx, ly + 0.65 * sc, lz);
      dummy.rotation.set(0, rand() * Math.PI * 2, 0);
      dummy.scale.setScalar(sc);
      dummy.updateMatrix();
      if (k % 4 === 0) heliXfs.push(dummy.matrix.clone());
      else fernXfs.push(dummy.matrix.clone());
    }
    spawnInstanced(makeCrossedTuftGeo(1.45, 1.35), this.tex.broadleaf, fernXfs);
    spawnInstanced(makeCrossedTuftGeo(0.95, 1.50), this.tex.heliconia, heliXfs);

    // Animated Butterflies
    const tUni = this.shaderTimeUniforms[0];
    const bfMat = new THREE.ShaderMaterial({
      side: THREE.DoubleSide,
      uniforms: { uTime: tUni },
      vertexShader: `
        attribute float aSeed;
        varying vec2 vUv;
        varying float vSeed;
        uniform float uTime;
        void main() {
          vUv = uv;
          vSeed = aSeed;
          vec3 p = position;
          float phase = aSeed * 19.0;
          float flap = sin(uTime * 14.0 + phase) * 0.85;
          p.y += abs(p.x) * flap;
          p.y += sin(uTime * 2.4 + phase) * 0.25;
          p.x += sin(uTime * 1.1 + phase) * 0.35;
          p.z += cos(uTime * 0.9 + phase) * 0.35;
          vec4 mv = modelViewMatrix * instanceMatrix * vec4(p, 1.0);
          gl_Position = projectionMatrix * mv;
        }
      `,
      fragmentShader: `
        varying vec2 vUv;
        varying float vSeed;
        void main() {
          float wing = smoothstep(0.02, 0.14, abs(vUv.x - 0.5)) * (1.0 - smoothstep(0.32, 0.50, length(vUv - 0.5)));
          if (wing < 0.22) discard;
          vec3 morpho = vec3(0.18, 0.62, 0.96);
          vec3 monarch = vec3(0.95, 0.65, 0.16);
          gl_FragColor = vec4(mix(morpho, monarch, step(0.5, fract(vSeed * 3.7))), 1.0);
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

    const porchMat = new THREE.MeshStandardMaterial({
      color: 0xffd985, emissive: 0xffbe54, emissiveIntensity: 2.0,
    });

    await Promise.all(specs.map(async (spec) => {
      const gltf = await this.assets.load(spec.path);
      const model = gltf.scene.clone(true);
      model.position.set(spec.pos[0], spec.pos[1], spec.pos[2]);
      model.rotation.y = THREE.MathUtils.degToRad(spec.rot);
      model.scale.setScalar(spec.scale);
      model.traverse((obj) => {
        if (obj.isMesh) {
          obj.castShadow = true;
          obj.receiveShadow = true;
        }
      });
      this.root.add(model);

      const box = new THREE.Box3().setFromObject(model);
      const sz = new THREE.Vector3();
      const ct = new THREE.Vector3();
      box.getSize(sz);
      box.getCenter(ct);
      this._addBoxCollider(ct.x, ct.z, sz.x * 0.94, sz.z * 0.94, box.max.y);
      this.buildingFootprints.push({ x: spec.pos[0], z: spec.pos[2], w: spec.foot[0], h: spec.foot[1] });

      if (spec.path.includes('House')) {
        const off = new THREE.Vector3(0, 3.1, 3.9).applyAxisAngle(new THREE.Vector3(0, 1, 0), THREE.MathUtils.degToRad(spec.rot));
        const lamp = new THREE.Mesh(new THREE.BoxGeometry(0.45, 0.45, 0.45), porchMat);
        lamp.position.set(spec.pos[0] + off.x, off.y, spec.pos[2] + off.z);
        this.root.add(lamp);
      }
    }));
  }

  async _spawnCharacterEntity(modelPath, pos, isHostile, displayName, outpostIdx = -1, isQuestGiver = false) {
    const gltf = await this.assets.load(modelPath);
    const root = new THREE.Group();
    root.position.copy(pos);

    const visual = SkeletonUtils.clone(gltf.scene);
    visual.scale.setScalar(0.375);
    visual.traverse((o) => {
      if (o.isMesh) {
        o.castShadow = true;
        o.receiveShadow = true;
      }
    });
    root.add(visual);

    const mixer = new THREE.AnimationMixer(visual);
    const actions = {};
    for (const clip of gltf.animations) {
      const short = clip.name.replace(/^.*_(?=[A-Za-z]+$)/, '');
      const act = mixer.clipAction(clip);
      if (['Idle', 'Walk', 'Run', 'Clapping', 'Standing'].includes(short)) {
        act.setLoop(THREE.LoopRepeat);
      } else {
        act.setLoop(THREE.LoopOnce);
        act.clampWhenFinished = true;
      }
      actions[short] = act;
    }

    const playAnim = (name) => {
      const next = actions[name] || actions.Idle;
      if (!next) return;
      if (root.userData.curAnim === name) return;
      const prev = actions[root.userData.curAnim];
      if (prev && prev !== next) prev.fadeOut(0.15);
      next.reset().fadeIn(0.15).play();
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
      gun.position.set(-0.75, 2.55, 0.7);
      gun.rotation.y = -Math.PI / 2;
      gun.scale.setScalar(0.45);
      visual.add(gun);

      // Floating HP bar
      const bg = new THREE.Mesh(new THREE.PlaneGeometry(0.92, 0.09), new THREE.MeshBasicMaterial({ color: 0x16181e, side: THREE.DoubleSide }));
      bg.position.y = 2.15;
      root.add(bg);
      const fg = new THREE.Mesh(new THREE.PlaneGeometry(0.88, 0.06), new THREE.MeshBasicMaterial({ color: 0xf23838, side: THREE.DoubleSide }));
      fg.position.y = 2.15;
      fg.position.z = 0.01;
      root.add(fg);
      root.userData.hpBg = bg;
      root.userData.hpFg = fg;
    } else if (isQuestGiver) {
      const marker = new THREE.Mesh(
        new THREE.ConeGeometry(0.22, 0.45, 4),
        new THREE.MeshBasicMaterial({ color: 0xffd738 })
      );
      marker.rotation.x = Math.PI;
      marker.position.y = 2.38;
      root.add(marker);
      root.userData.marker = marker;
    }

    // Hitbox invisible collider mesh for fast raycasting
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
    playAnim('Idle');
    this.root.add(root);
    if (isHostile) this.enemies.push(root);
    else this.npcs.push(root);
    return root;
  }

  async _buildCharactersAndOutposts() {
    const crateMat = new THREE.MeshStandardMaterial({ color: 0x5c4024, roughness: 0.88 });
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

    const tasks = [];
    for (let idx = 0; idx < outpostDefs.length; idx++) {
      const od = outpostDefs[idx];
      this.outposts.push({ name: od.name, center: od.center, total: od.count, remaining: od.count, cleared: false });
      for (let k = 0; k < 4; k++) {
        const ang = k * (Math.PI * 0.5) + 0.4;
        const cx = od.center.x + Math.cos(ang) * 6.5;
        const cz = od.center.z + Math.sin(ang) * 6.5;
        const cy = getTerrainHeight(cx, cz) + 0.65;
        const crate = new THREE.Mesh(new THREE.BoxGeometry(2.2, 1.3, 1.3), crateMat);
        crate.position.set(cx, cy, cz);
        crate.castShadow = true; crate.receiveShadow = true;
        this.root.add(crate);
        this._addBoxCollider(cx, cz, 2.2, 1.3, cy + 0.8);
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

    // Commander Vance + Citizens
    tasks.push(this._spawnCharacterEntity('./assets/models/characters_men/Male_Suit.glb', new THREE.Vector3(4.5, 0.05, -7.5), false, 'Commander Vance', -1, true));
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
      { type: 'weapon', id: 'rifle', model: './assets/models/guns_pack/Bullpup_1.glb', x: -84, z: 68, respawn: 0 },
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
      const box = new THREE.Mesh(new THREE.BoxGeometry(0.55, 0.38, 0.38), new THREE.MeshStandardMaterial({ color: 0xeaf0f0 }));
      pivot.add(box);
      const cmat = new THREE.MeshStandardMaterial({ color: 0x2bd655, emissive: 0x2bd655 });
      pivot.add(new THREE.Mesh(new THREE.BoxGeometry(0.28, 0.09, 0.41), cmat));
      pivot.add(new THREE.Mesh(new THREE.BoxGeometry(0.09, 0.28, 0.41), cmat));
    } else if (type === 'ammo') {
      accent = 0xffc832;
      const box = new THREE.Mesh(new THREE.BoxGeometry(0.58, 0.36, 0.36), new THREE.MeshStandardMaterial({ color: 0x3d5738 }));
      pivot.add(box);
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
    const mesh = new THREE.Mesh(new THREE.BoxGeometry(0.03, 0.03, dist), mat);
    mesh.position.copy(start).add(end).multiplyScalar(0.5);
    mesh.lookAt(end);
    this.root.add(mesh);
    this.tracers.push({ mesh, life: 0.09, age: 0 });
  }

  update(dt, playerPos, camPos, stateApi) {
    for (const u of this.shaderTimeUniforms) u.value += dt;

    // Tracers
    for (let i = this.tracers.length - 1; i >= 0; i--) {
      const tr = this.tracers[i];
      tr.age += dt;
      if (tr.age >= tr.life) {
        this.root.remove(tr.mesh);
        tr.mesh.geometry.dispose();
        tr.mesh.material.dispose();
        this.tracers.splice(i, 1);
      } else {
        tr.mesh.material.opacity = 1.0 - tr.age / tr.life;
      }
    }

    // Pickups
    for (let i = this.pickups.length - 1; i >= 0; i--) {
      const pk = this.pickups[i];
      const ud = pk.userData;
      if (!ud.active) {
        if (ud.respawnTime > 0) {
          ud.timer -= dt;
          if (ud.timer <= 0) {
            ud.active = true;
            ud.pivot.visible = true;
            ud.ring.visible = true;
          }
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
            ud.active = false;
            ud.timer = ud.respawnTime;
            ud.pivot.visible = false;
            ud.ring.visible = false;
          } else {
            this.root.remove(pk);
            this.pickups.splice(i, 1);
          }
        }
      }
    }

    // Friendly NPCs
    for (const npc of this.npcs) {
      const ud = npc.userData;
      ud.mixer.update(dt);
      if (ud.isQuestGiver) {
        const d = npc.position.distanceTo(playerPos);
        if (d < 9.0) {
          const ang = Math.atan2(playerPos.x - npc.position.x, playerPos.z - npc.position.z);
          npc.rotation.y = ang;
          ud.playAnim(stateApi.allOutpostsCleared ? 'Clapping' : 'Idle');
        } else {
          ud.playAnim('Idle');
        }
        if (ud.marker) {
          ud.marker.rotation.y += dt * 2.2;
          ud.marker.position.y = 2.38 + Math.sin(performance.now() * 0.004) * 0.08;
        }
      } else {
        this._stepPatrol(npc, 2.2, 14, dt);
      }
    }

    // Hostile Enemies
    for (let i = this.enemies.length - 1; i >= 0; i--) {
      const en = this.enemies[i];
      const ud = en.userData;
      ud.mixer.update(dt);
      if (ud.dead) {
        ud.deathTimer += dt;
        if (ud.deathTimer >= 3.2) {
          this.root.remove(en);
          this.enemies.splice(i, 1);
        }
        continue;
      }

      ud.fireCooldown = Math.max(0, ud.fireCooldown - dt);
      const dist = en.position.distanceTo(playerPos);
      if (dist <= 34) ud.alerted = true;

      if (ud.alerted && !stateApi.isGameOver && dist < 52) {
        const targetYaw = Math.atan2(playerPos.x - en.position.x, playerPos.z - en.position.z);
        en.rotation.y = targetYaw;
        if (dist > 15) {
          const dir = new THREE.Vector3(playerPos.x - en.position.x, 0, playerPos.z - en.position.z).normalize();
          en.position.x += dir.x * 5.2 * dt;
          en.position.z += dir.z * 5.2 * dt;
          this.resolveHorizontalCollision(en.position, 0.45);
          en.position.y = getTerrainHeight(en.position.x, en.position.z);
          ud.playAnim('Run');
        } else {
          ud.playAnim('Idle');
        }
        if (dist <= 24 && ud.fireCooldown <= 0) {
          ud.fireCooldown = 0.9 + Math.random() * 0.55;
          const muzzle = en.position.clone().add(new THREE.Vector3(0, 1.35, 0));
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

      if (ud.hpBg) {
        ud.hpBg.lookAt(camPos);
        ud.hpFg.lookAt(camPos);
      }
    }
  }

  _stepPatrol(ent, speed, radius, dt) {
    const ud = ent.userData;
    const dx = ud.patrolTarget.x - ent.position.x;
    const dz = ud.patrolTarget.z - ent.position.z;
    const flat = Math.hypot(dx, dz);
    if (flat < 1.2) {
      ud.playAnim('Idle');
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
      ud.playAnim('Walk');
    }
  }
}
