import * as THREE from 'three';
import { RoomEnvironment } from 'three/examples/jsm/environments/RoomEnvironment.js';
import * as SkeletonUtils from 'three/examples/jsm/utils/SkeletonUtils.js';
import { AssetBank, OpenWorld } from './world.js';
import { audio } from './audio.js';

const CHARACTER_OPTIONS = [
  { name: 'Casual Guy', path: './assets/models/characters_men/Male_Casual.glb' },
  { name: 'Long Sleeve', path: './assets/models/characters_men/Male_LongSleeve.glb' },
  { name: 'Office Shirt', path: './assets/models/characters_men/Male_Shirt.glb' },
  { name: 'Agent Suit', path: './assets/models/characters_men/Male_Suit.glb' },
  { name: 'Casual Girl', path: './assets/models/characters_women/Female_Casual.glb' },
  { name: 'Alternative', path: './assets/models/characters_women/Female_Alternative.glb' },
  { name: 'Summer Dress', path: './assets/models/characters_women/Female_Dress.glb' },
  { name: 'Runner Tank', path: './assets/models/characters_women/Female_TankTop.glb' },
];

const WEAPON_DEFS = [
  { id: 'pistol', name: 'Tactical Pistol', dmg: 26, rate: 0.22, range: 95, spread: 0.008, pellets: 1, magSize: 15, mag: 15, reserve: 75, maxRes: 120, rld: 1.15, auto: false, adsFov: 62, recoil: 0.028, unlocked: true, fps: './assets/models/fps_guns/Pistol.glb', tps: './assets/models/guns_pack/Pistol_1.glb', snd: 'pistol' },
  { id: 'revolver', name: 'Heavy Revolver', dmg: 52, rate: 0.45, range: 120, spread: 0.005, pellets: 1, magSize: 6, mag: 6, reserve: 36, maxRes: 60, rld: 1.45, auto: false, adsFov: 58, recoil: 0.055, unlocked: false, fps: './assets/models/fps_guns/Revolver.glb', tps: './assets/models/guns_pack/Revolver_1.glb', snd: 'revolver' },
  { id: 'p90', name: 'P90 SMG', dmg: 17, rate: 0.085, range: 85, spread: 0.024, pellets: 1, magSize: 45, mag: 45, reserve: 180, maxRes: 300, rld: 1.4, auto: true, adsFov: 60, recoil: 0.016, unlocked: false, fps: './assets/models/fps_guns/P90.glb', tps: './assets/models/guns_pack/SubmachineGun_1.glb', snd: 'smg' },
  { id: 'rifle', name: 'Assault Rifle', dmg: 28, rate: 0.115, range: 140, spread: 0.014, pellets: 1, magSize: 30, mag: 30, reserve: 120, maxRes: 240, rld: 1.5, auto: true, adsFov: 54, recoil: 0.022, unlocked: true, fps: './assets/models/fps_guns/Rifle.glb', tps: './assets/models/guns_pack/AssaultRifle_1.glb', snd: 'rifle' },
  { id: 'shotgun', name: 'Combat Shotgun', dmg: 18, rate: 0.72, range: 48, spread: 0.068, pellets: 7, magSize: 8, mag: 8, reserve: 32, maxRes: 64, rld: 1.65, auto: false, adsFov: 64, recoil: 0.075, unlocked: false, fps: './assets/models/fps_guns/Shotgun.glb', tps: './assets/models/guns_pack/Shotgun_1.glb', snd: 'shotgun' },
  { id: 'sniper', name: 'Marksman Sniper', dmg: 110, rate: 0.95, range: 280, spread: 0.0015, pellets: 1, magSize: 5, mag: 5, reserve: 20, maxRes: 45, rld: 1.85, auto: false, adsFov: 32, recoil: 0.085, unlocked: false, fps: './assets/models/fps_guns/SniperRifle.glb', tps: './assets/models/guns_pack/SniperRifle_1.glb', snd: 'sniper' },
];

const TIER_NAMES = ['PERF', 'BALANCED', 'HIGH', 'ULTRA'];

class HorizonGame {
  constructor() {
    this.canvas = document.getElementById('game-canvas');
    this.renderer = new THREE.WebGLRenderer({ canvas: this.canvas, antialias: true, powerPreference: 'high-performance' });
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 0.94;
    this.renderer.shadowMap.enabled = true;
    this.renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    this.renderer.setSize(window.innerWidth, window.innerHeight);

    this.scene = new THREE.Scene();
    this.scene.background = new THREE.Color(0x6e94ba);
    this.scene.fog = new THREE.FogExp2(0x7c9cb8, 0.0032);

    const pmrem = new THREE.PMREMGenerator(this.renderer);
    this.scene.environment = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
    this.scene.environmentIntensity = 0.55;
    pmrem.dispose();

    this.camera = new THREE.PerspectiveCamera(75, window.innerWidth / window.innerHeight, 0.08, 420);
    this.scene.add(this.camera);

    // Lighting
    this.hemiLight = new THREE.HemisphereLight(0xbcd8f6, 0x3b482e, 0.52);
    this.scene.add(this.hemiLight);
    this.sunLight = new THREE.DirectionalLight(0xfff1dc, 1.55);
    this.sunLight.position.set(60, 85, 45);
    this.sunLight.castShadow = true;
    this.sunLight.shadow.mapSize.set(2048, 2048);
    this.sunLight.shadow.camera.near = 10;
    this.sunLight.shadow.camera.far = 240;
    const d = 75;
    this.sunLight.shadow.camera.left = -d;
    this.sunLight.shadow.camera.right = d;
    this.sunLight.shadow.camera.top = d;
    this.sunLight.shadow.camera.bottom = -d;
    this.sunLight.shadow.bias = -0.0005;
    this.scene.add(this.sunLight);

    // Sky Dome
    this.skyMat = new THREE.ShaderMaterial({
      side: THREE.BackSide,
      depthWrite: false,
      uniforms: {
        uTop: { value: new THREE.Color(0x285ea8) },
        uHor: { value: new THREE.Color(0x95b4cf) },
      },
      vertexShader: `varying vec3 vPos; void main(){ vPos = position; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }`,
      fragmentShader: `
        uniform vec3 uTop;
        uniform vec3 uHor;
        varying vec3 vPos;
        void main() {
          float h = clamp(normalize(vPos).y, 0.0, 1.0);
          gl_FragColor = vec4(mix(uHor, uTop, pow(h, 0.6)), 1.0);
        }
      `,
    });
    this.skyDome = new THREE.Mesh(new THREE.SphereGeometry(360, 24, 16), this.skyMat);
    this.scene.add(this.skyDome);

    this.assetBank = new AssetBank();
    this.world = new OpenWorld(this.scene, this.assetBank);

    // Player state
    this.playerPos = new THREE.Vector3(0, 0.1, 12);
    this.playerVel = new THREE.Vector3();
    this.yaw = 0;
    this.pitch = 0;
    this.onGround = true;
    this.crouching = false;
    this.eyeHeight = 1.62;
    this.bobTime = 0;
    this.footstepTimer = 0;

    // Player FPS + TPS visuals
    this.fpsPivot = new THREE.Group();
    this.fpsPivot.position.set(0.22, -0.18, -0.38);
    this.camera.add(this.fpsPivot);

    this.muzzleLight = new THREE.PointLight(0xffbe55, 0, 8);
    this.muzzleLight.position.set(0, 0.05, -0.55);
    this.fpsPivot.add(this.muzzleLight);
    this.muzzleTimer = 0;

    this.tpsGroup = new THREE.Group();
    this.scene.add(this.tpsGroup);
    this.tpsVisual = new THREE.Group();
    this.tpsVisual.rotation.y = Math.PI;
    this.tpsVisual.scale.setScalar(0.375);
    this.tpsGroup.add(this.tpsVisual);
    this.tpsWeaponPivot = new THREE.Group();
    this.tpsWeaponPivot.position.set(-0.78, 2.55, 0.85);
    this.tpsWeaponPivot.rotation.y = -Math.PI / 2;
    this.tpsWeaponPivot.scale.setScalar(0.48);
    this.tpsVisual.add(this.tpsWeaponPivot);

    this.fpsGunMixer = null;
    this.fpsGunActions = {};
    this.tpsCharMixer = null;
    this.tpsCharActions = {};
    this.curTpsAnim = '';

    // Gameplay State
    this.isStarted = false;
    this.isPaused = false;
    this.isGameOver = false;
    this.isThirdPerson = false;
    this.selectedCharIdx = 0;
    this.weapons = WEAPON_DEFS.map((w) => ({ ...w }));
    this.weaponSlot = 0;
    this.fireTimer = 0;
    this.reloading = false;
    this.reloadTimer = 0;
    this.recoilOffset = new THREE.Vector3();

    this.health = 100;
    this.maxHealth = 100;
    this.stamina = 100;
    this.maxStamina = 100;
    this.score = 0;
    this.kills = 0;
    this.allOutpostsCleared = false;
    this.timeOfDay = 0.295;
    this.sensitivity = 0.0022;

    // Input State
    this.keys = new Set();
    this.mouseFireHeld = false;
    this.mouseAimHeld = false;
    this.touchEnabled = ('ontouchstart' in window) || navigator.maxTouchPoints > 0;
    this.touchMove = new THREE.Vector2();
    this.touchSprint = false;
    this.touchFireHeld = false;
    this.touchAimHeld = false;
    this.touchCrouch = false;
    this.touchJumpQueued = false;
    this.touchLookDelta = new THREE.Vector2();

    // AutoGraphics State
    this.gfxMode = 0; // 0 Auto, 1 Perf, 2 Bal, 3 High, 4 Ultra
    this.gfxTier = this.touchEnabled ? 1 : 2;
    this.fps = 60;
    this._fpsFrames = 0;
    this._fpsTime = 0;
    this._highTime = 0;
    this._gfxCooldown = 0;
    this._noticeTimer = 0;
    this._hitTimer = 0;

    this._raycaster = new THREE.Raycaster();
    this._minimapCtx = document.getElementById('minimap').getContext('2d');

    this._bindUI();
    this._bindInputs();
    this._applyGfxTier(this.gfxTier);
  }

  async init() {
    await this.world.build();
    await this._loadCharacterModel(this.selectedCharIdx);
    await this._loadWeaponModels(this.weaponSlot);
    this._applyCameraMode();
    this._refreshHUD();

    window.__GAME_DEBUG__ = this;
    if (new URLSearchParams(window.location.search).has('autotest')) {
      this.startGame();
    }

    let last = performance.now();
    const tick = (now) => {
      const dt = Math.min(0.05, (now - last) / 1000);
      last = now;
      this._update(dt);
      this.renderer.render(this.scene, this.camera);
      requestAnimationFrame(tick);
    };
    requestAnimationFrame(tick);
  }

  _bindUI() {
    const sc = document.getElementById('start-char');
    const pc = document.getElementById('pause-char');
    CHARACTER_OPTIONS.forEach((opt, i) => {
      sc.add(new Option(opt.name, String(i)));
      pc.add(new Option(opt.name, String(i)));
    });
    sc.value = String(this.selectedCharIdx);
    pc.value = String(this.selectedCharIdx);
    const onCharChange = (val) => {
      this.selectedCharIdx = Number(val);
      sc.value = val; pc.value = val;
      this._loadCharacterModel(this.selectedCharIdx);
    };
    sc.onchange = (e) => onCharChange(e.target.value);
    pc.onchange = (e) => onCharChange(e.target.value);

    const scam = document.getElementById('start-cam');
    scam.onchange = (e) => {
      this.isThirdPerson = e.target.value === 'tps';
      this._applyCameraMode();
    };

    const sgfx = document.getElementById('start-gfx');
    const pgfx = document.getElementById('pause-gfx');
    sgfx.value = String(this.gfxMode);
    pgfx.value = String(this.gfxMode);
    const onGfx = (val) => {
      this.gfxMode = Number(val);
      sgfx.value = val; pgfx.value = val;
      if (this.gfxMode > 0) this._applyGfxTier(this.gfxMode - 1);
    };
    sgfx.onchange = (e) => onGfx(e.target.value);
    pgfx.onchange = (e) => onGfx(e.target.value);

    const ptouch = document.getElementById('pause-touch');
    ptouch.checked = this.touchEnabled;
    ptouch.onchange = (e) => {
      this.touchEnabled = e.target.checked;
      document.getElementById('touch-layer').classList.toggle('active', this.touchEnabled && this.isStarted && !this.isPaused);
    };

    document.getElementById('pause-sens').oninput = (e) => { this.sensitivity = Number(e.target.value); };
    document.getElementById('btn-deploy').onclick = () => this.startGame();
    document.getElementById('btn-pause').onclick = () => this.togglePause();
    document.getElementById('btn-resume').onclick = () => this.togglePause();
    document.getElementById('btn-restart').onclick = () => window.location.reload();
    document.getElementById('btn-respawn').onclick = () => window.location.reload();
    document.getElementById('btn-cam').onclick = () => {
      this.isThirdPerson = !this.isThirdPerson;
      this._applyCameraMode();
      this.pushNotice(this.isThirdPerson ? 'Third-Person Mode (TPS)' : 'First-Person Mode (FPS)', '#74d6ff');
    };

    const slotsRow = document.getElementById('slots-row');
    this.weapons.forEach((w, i) => {
      const b = document.createElement('button');
      b.className = 'slot-btn';
      b.textContent = `[${i + 1}]`;
      b.onclick = () => this.selectWeapon(i);
      slotsRow.appendChild(b);
    });
  }

  _bindInputs() {
    window.addEventListener('resize', () => {
      this.camera.aspect = window.innerWidth / window.innerHeight;
      this.camera.updateProjectionMatrix();
      this.renderer.setSize(window.innerWidth, window.innerHeight);
    });

    window.addEventListener('keydown', (e) => {
      this.keys.add(e.code);
      if (e.repeat) return;
      if (e.code === 'Escape' && this.isStarted && !this.isGameOver) {
        this.togglePause();
        return;
      }
      if (!this.isStarted || this.isPaused || this.isGameOver) return;
      if (e.code >= 'Digit1' && e.code <= 'Digit6') this.selectWeapon(Number(e.code.slice(-1)) - 1);
      else if (e.code === 'KeyR') this._startReload();
      else if (e.code === 'KeyV') {
        this.isThirdPerson = !this.isThirdPerson;
        this._applyCameraMode();
        this.pushNotice(this.isThirdPerson ? 'Third-Person Mode (TPS)' : 'First-Person Mode (FPS)', '#74d6ff');
      } else if (e.code === 'KeyE') {
        this._tryInteract();
      }
    });
    window.addEventListener('keyup', (e) => this.keys.delete(e.code));

    this.canvas.addEventListener('mousedown', (e) => {
      if (!this.isStarted || this.isPaused || this.isGameOver || this.touchEnabled) return;
      if (document.pointerLockElement !== this.canvas) {
        this.canvas.requestPointerLock?.();
        return;
      }
      if (e.button === 0) { this.mouseFireHeld = true; this._tryFire(); }
      if (e.button === 2) this.mouseAimHeld = true;
    });
    window.addEventListener('mouseup', (e) => {
      if (e.button === 0) this.mouseFireHeld = false;
      if (e.button === 2) this.mouseAimHeld = false;
    });
    this.canvas.addEventListener('contextmenu', (e) => e.preventDefault());

    window.addEventListener('mousemove', (e) => {
      if (document.pointerLockElement !== this.canvas || this.isPaused || this.isGameOver) return;
      const s = this.sensitivity * (this.mouseAimHeld ? 0.6 : 1.0);
      this.yaw -= e.movementX * s;
      this.pitch = THREE.MathUtils.clamp(this.pitch - e.movementY * s, -1.42, 1.42);
    });

    window.addEventListener('wheel', (e) => {
      if (!this.isStarted || this.isPaused || this.isGameOver) return;
      this.cycleWeapon(e.deltaY > 0 ? 1 : -1);
    });

    // Multi-touch mobile controls
    const joyZone = document.getElementById('joy-zone');
    const joyRing = document.getElementById('joy-ring');
    const joyKnob = document.getElementById('joy-knob');
    let joyId = null;
    let joyCenter = { x: 100, y: window.innerHeight - 130 };
    const updateJoy = (cx, cy) => {
      const dx = cx - joyCenter.x;
      const dy = cy - joyCenter.y;
      const R = 58;
      const d = Math.hypot(dx, dy);
      const scale = d > R ? R / d : 1;
      const kx = dx * scale;
      const ky = dy * scale;
      joyKnob.style.transform = `translate(${kx}px, ${ky}px)`;
      this.touchMove.set(kx / R, ky / R);
      this.touchSprint = d >= R * 0.82;
    };
    joyZone.addEventListener('touchstart', (e) => {
      e.preventDefault();
      if (joyId !== null) return;
      const t = e.changedTouches[0];
      joyId = t.identifier;
      const rect = joyRing.getBoundingClientRect();
      joyCenter = { x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 };
      updateJoy(t.clientX, t.clientY);
    });
    joyZone.addEventListener('touchmove', (e) => {
      e.preventDefault();
      for (const t of e.changedTouches) {
        if (t.identifier === joyId) updateJoy(t.clientX, t.clientY);
      }
    });
    const endJoy = (e) => {
      for (const t of e.changedTouches) {
        if (t.identifier === joyId) {
          joyId = null;
          joyKnob.style.transform = 'translate(0px, 0px)';
          this.touchMove.set(0, 0);
          this.touchSprint = false;
        }
      }
    };
    joyZone.addEventListener('touchend', endJoy);
    joyZone.addEventListener('touchcancel', endJoy);

    const lookZone = document.getElementById('look-zone');
    let lookId = null;
    let lastLook = { x: 0, y: 0 };
    lookZone.addEventListener('touchstart', (e) => {
      e.preventDefault();
      if (lookId !== null) return;
      const t = e.changedTouches[0];
      lookId = t.identifier;
      lastLook = { x: t.clientX, y: t.clientY };
    });
    lookZone.addEventListener('touchmove', (e) => {
      e.preventDefault();
      for (const t of e.changedTouches) {
        if (t.identifier === lookId) {
          this.touchLookDelta.x += t.clientX - lastLook.x;
          this.touchLookDelta.y += t.clientY - lastLook.y;
          lastLook = { x: t.clientX, y: t.clientY };
        }
      }
    });
    const endLook = (e) => {
      for (const t of e.changedTouches) {
        if (t.identifier === lookId) lookId = null;
      }
    };
    lookZone.addEventListener('touchend', endLook);
    lookZone.addEventListener('touchcancel', endLook);

    const tFire = document.getElementById('t-fire');
    tFire.addEventListener('touchstart', (e) => { e.preventDefault(); this.touchFireHeld = true; this._tryFire(); });
    tFire.addEventListener('touchend', () => { this.touchFireHeld = false; });
    tFire.addEventListener('mousedown', () => { this.touchFireHeld = true; this._tryFire(); });
    window.addEventListener('mouseup', () => { this.touchFireHeld = false; });

    const tAim = document.getElementById('t-aim');
    tAim.onclick = () => {
      this.touchAimHeld = !this.touchAimHeld;
      tAim.style.outline = this.touchAimHeld ? '2px solid #ffd44d' : 'none';
    };
    document.getElementById('t-jump').onclick = () => { this.touchJumpQueued = true; };
    document.getElementById('t-reload').onclick = () => this._startReload();
    const tCrch = document.getElementById('t-crouch');
    tCrch.onclick = () => {
      this.touchCrouch = !this.touchCrouch;
      tCrch.style.outline = this.touchCrouch ? '2px solid #ffd44d' : 'none';
    };
    document.getElementById('t-gun').onclick = () => this.cycleWeapon(1);
    document.getElementById('t-talk').onclick = () => this._tryInteract();
  }

  async _loadCharacterModel(idx) {
    for (let i = this.tpsVisual.children.length - 1; i >= 0; i--) {
      const c = this.tpsVisual.children[i];
      if (c !== this.tpsWeaponPivot) this.tpsVisual.remove(c);
    }
    const gltf = await this.assetBank.load(CHARACTER_OPTIONS[idx].path);
    const model = SkeletonUtils.clone(gltf.scene);
    model.traverse((o) => { if (o.isMesh) { o.castShadow = true; o.receiveShadow = true; } });
    this.tpsVisual.add(model);

    this.tpsCharMixer = new THREE.AnimationMixer(model);
    this.tpsCharActions = {};
    for (const clip of gltf.animations) {
      const short = clip.name.replace(/^.*_(?=[A-Za-z]+$)/, '');
      const act = this.tpsCharMixer.clipAction(clip);
      if (['Idle', 'Walk', 'Run'].includes(short)) act.setLoop(THREE.LoopRepeat);
      else { act.setLoop(THREE.LoopOnce); act.clampWhenFinished = true; }
      this.tpsCharActions[short] = act;
    }
    this.curTpsAnim = '';
    this._playTpsAnim('Idle');
  }

  _playTpsAnim(name) {
    const next = this.tpsCharActions[name] || this.tpsCharActions.Idle;
    if (!next || this.curTpsAnim === name) return;
    const prev = this.tpsCharActions[this.curTpsAnim];
    if (prev && prev !== next) prev.fadeOut(0.14);
    next.reset().fadeIn(0.14).play();
    this.curTpsAnim = name;
  }

  async _loadWeaponModels(slotIdx) {
    for (let i = this.fpsPivot.children.length - 1; i >= 0; i--) {
      const c = this.fpsPivot.children[i];
      if (c !== this.muzzleLight) this.fpsPivot.remove(c);
    }
    for (let i = this.tpsWeaponPivot.children.length - 1; i >= 0; i--) {
      this.tpsWeaponPivot.remove(this.tpsWeaponPivot.children[i]);
    }
    this.fpsGunMixer = null;
    this.fpsGunActions = {};

    const w = this.weapons[slotIdx];
    const [fpsGltf, tpsGltf] = await Promise.all([
      this.assetBank.load(w.fps),
      this.assetBank.load(w.tps),
    ]);

    const tpsGun = tpsGltf.scene.clone(true);
    this.tpsWeaponPivot.add(tpsGun);

    const fpsGun = SkeletonUtils.clone(fpsGltf.scene);
    for (const child of fpsGun.children) {
      child.position.set(0, 0, 0);
      if (w.id === 'pistol') child.rotation.set(0, Math.PI / 2, 0);
      else child.rotation.set(-Math.PI / 2, 0, 0);
    }
    const sc = w.id === 'pistol' ? 0.032 : w.id === 'revolver' ? 0.034 : w.id === 'p90' ? 0.044 : 0.052;
    fpsGun.scale.setScalar(sc);
    this.fpsPivot.add(fpsGun);

    this.fpsGunMixer = new THREE.AnimationMixer(fpsGun);
    for (const clip of fpsGltf.animations) {
      const act = this.fpsGunMixer.clipAction(clip);
      act.setLoop(THREE.LoopOnce);
      act.clampWhenFinished = true;
      this.fpsGunActions[clip.name] = act;
    }
  }

  _applyCameraMode() {
    this.fpsPivot.visible = !this.isThirdPerson;
    this.tpsGroup.visible = this.isThirdPerson;
    document.getElementById('btn-cam').textContent = this.isThirdPerson ? 'MODE: TPS' : 'MODE: FPS';
  }

  startGame() {
    this.isStarted = true;
    this.isPaused = false;
    document.getElementById('start-modal').classList.add('hidden');
    document.getElementById('hud').classList.add('active');
    document.getElementById('touch-layer').classList.toggle('active', this.touchEnabled);
    if (!this.touchEnabled && !new URLSearchParams(window.location.search).has('autotest')) {
      this.canvas.requestPointerLock?.();
    }
    this.pushNotice('Explore Horizon District! Liberate 3 Outposts or visit the East Lagoon!', '#7ce0ff');
  }

  togglePause() {
    this.isPaused = !this.isPaused;
    document.getElementById('pause-modal').classList.toggle('hidden', !this.isPaused);
    document.getElementById('touch-layer').classList.toggle('active', this.touchEnabled && !this.isPaused);
    if (this.isPaused) document.exitPointerLock?.();
    else if (!this.touchEnabled) this.canvas.requestPointerLock?.();
  }

  selectWeapon(idx) {
    if (idx < 0 || idx >= this.weapons.length || !this.weapons[idx].unlocked || idx === this.weaponSlot) return;
    this.weaponSlot = idx;
    this.reloading = false;
    this._loadWeaponModels(idx);
    this._refreshHUD();
  }

  cycleWeapon(dir) {
    const n = this.weapons.length;
    for (let step = 1; step <= n; step++) {
      const idx = ((this.weaponSlot + dir * step) % n + n) % n;
      if (this.weapons[idx].unlocked) { this.selectWeapon(idx); return; }
    }
  }

  _tryFire() {
    if (this.fireTimer > 0 || this.reloading || !this.isStarted || this.isPaused || this.isGameOver) return;
    const w = this.weapons[this.weaponSlot];
    if (w.mag <= 0) {
      audio.playTone(1400, 900, 0.05, 0.12);
      this.fireTimer = 0.25;
      if (w.reserve > 0) this._startReload();
      return;
    }

    w.mag -= 1;
    this.fireTimer = w.rate;
    audio.playShot(w.snd);
    this._refreshHUD();

    for (const key of ['Fire', 'FireWBullet', 'FireWOBullet']) {
      if (this.fpsGunActions[key]) {
        this.fpsGunActions[key].stop().reset().play();
        break;
      }
    }

    this.muzzleLight.intensity = 4.5;
    this.muzzleTimer = 0.055;
    this.recoilOffset.z += w.recoil * 1.4;
    this.recoilOffset.y += w.recoil * 0.45;
    this.pitch = THREE.MathUtils.clamp(this.pitch + w.recoil * 0.35, -1.42, 1.42);

    const aiming = this.mouseAimHeld || this.touchAimHeld;
    const spread = w.spread * (aiming ? 0.35 : 1.0);
    const camPos = this.camera.position.clone();
    const forward = new THREE.Vector3(0, 0, -1).applyQuaternion(this.camera.quaternion);
    const right = new THREE.Vector3(1, 0, 0).applyQuaternion(this.camera.quaternion);
    const up = new THREE.Vector3(0, 1, 0).applyQuaternion(this.camera.quaternion);
    const muzzleWorld = this.isThirdPerson
      ? this.playerPos.clone().add(new THREE.Vector3(0, 1.4, 0)).addScaledVector(forward, 0.7)
      : this.muzzleLight.getWorldPosition(new THREE.Vector3());

    const targets = this.world.enemies.filter((e) => !e.userData.dead).map((e) => e.userData.hitbox);
    for (let i = 0; i < w.pellets; i++) {
      const dir = forward.clone()
        .addScaledVector(right, (Math.random() * 2 - 1) * spread)
        .addScaledVector(up, (Math.random() * 2 - 1) * spread)
        .normalize();
      this._raycaster.set(camPos, dir);
      this._raycaster.far = w.range;
      const hits = this._raycaster.intersectObjects(targets, false);
      let endPt = camPos.clone().addScaledVector(dir, w.range);
      if (hits.length > 0) {
        endPt = hits[0].point;
        const ent = hits[0].object.userData.entity;
        this._damageEnemy(ent, w.dmg);
      }
      this.world.addTracer(muzzleWorld, endPt, 0xffe670);
    }
  }

  _damageEnemy(ent, dmg) {
    const ud = ent.userData;
    if (ud.dead) return;
    ud.alerted = true;
    ud.hp = Math.max(0, ud.hp - dmg);
    if (ud.hpFg) ud.hpFg.scale.x = Math.max(0.01, ud.hp / ud.maxHp);
    if (ud.hp <= 0) {
      ud.dead = true;
      ud.playAnim('Death');
      if (ud.hpBg) ud.hpBg.visible = false;
      if (ud.hpFg) ud.hpFg.visible = false;
      this.kills += 1;
      this.score += 100;
      audio.playHit(true);
      this._showHitmarker(true);
      if (ud.outpostIdx >= 0) {
        const op = this.world.outposts[ud.outpostIdx];
        op.remaining = Math.max(0, op.remaining - 1);
        if (op.remaining === 0 && !op.cleared) {
          op.cleared = true;
          this.score += 350;
          this.pushNotice(`Outpost Secured: ${op.name} (+350 pts)`, '#59f28c');
        }
        if (this.world.outposts.every((o) => o.cleared) && !this.allOutpostsCleared) {
          this.allOutpostsCleared = true;
          this.score += 1000;
          this.pushNotice('ALL OUTPOSTS SECURED! Horizon District is yours! (+1000)', '#ffd940');
        }
      }
      if (Math.random() < 0.55) {
        this.world.spawnPickup(Math.random() < 0.45 ? 'health' : 'ammo', '', '', ent.position.x, ent.position.z, 0);
      }
      this._refreshHUD();
    } else {
      audio.playHit(false);
      this._showHitmarker(false);
    }
  }

  _startReload() {
    if (this.reloading) return;
    const w = this.weapons[this.weaponSlot];
    if (w.mag >= w.magSize || w.reserve <= 0) return;
    this.reloading = true;
    this.reloadTimer = w.rld;
    audio.playReload();
    if (this.fpsGunActions.Reload) this.fpsGunActions.Reload.stop().reset().play();
    this.pushNotice(`Reloading ${w.name}...`, '#d8e4f8');
  }

  _tryInteract() {
    for (const npc of this.world.npcs) {
      if (npc.position.distanceTo(this.playerPos) < 4.5) {
        if (npc.userData.isQuestGiver) {
          if (!this.allOutpostsCleared) {
            const rem = this.world.outposts.reduce((a, b) => a + b.remaining, 0);
            this.health = Math.min(this.maxHealth, this.health + 30);
            this.pushNotice(`Commander: ${rem} raiders left across 3 outposts. Patched wounds (+30 HP)!`, '#ffea80');
          } else {
            this.health = this.maxHealth;
            this.weapons.forEach((w) => { if (w.unlocked) w.reserve = Math.min(w.maxRes, w.reserve + w.magSize * 2); });
            this.pushNotice('Commander: Outstanding! Full health & ammo restored.', '#59f28c');
          }
        } else {
          this.pushNotice('Citizen: Stay sharp! Check out the East Lagoon bridge and watch for raiders.', '#d8ebff');
        }
        this._refreshHUD();
        return;
      }
    }
  }

  collectPickup(ud) {
    if (ud.type === 'health') {
      if (this.health >= this.maxHealth) return false;
      this.health = Math.min(this.maxHealth, this.health + 45);
      this.pushNotice('Picked up Medkit (+45 HP)', '#59f28c');
    } else if (ud.type === 'ammo') {
      this.weapons.forEach((w) => { if (w.unlocked) w.reserve = Math.min(w.maxRes, w.reserve + w.magSize * 2); });
      this.pushNotice('Picked up Ammo Crate (All Weapons Refilled)', '#ffd44d');
    } else {
      const idx = this.weapons.findIndex((w) => w.id === ud.weaponId);
      if (idx >= 0) {
        const w = this.weapons[idx];
        const first = !w.unlocked;
        w.unlocked = true;
        w.reserve = Math.min(w.maxRes, w.reserve + 45);
        this.score += 75;
        if (first) { w.mag = w.magSize; this.selectWeapon(idx); this.pushNotice(`Unlocked ${w.name}!`, '#5ce2ff'); }
        else this.pushNotice(`+45 ${w.name} Ammo`, '#5ce2ff');
      }
    }
    this._refreshHUD();
    return true;
  }

  damagePlayer(amount) {
    if (this.isGameOver || !this.isStarted) return;
    this.health = Math.max(0, this.health - amount);
    audio.playHurt();
    this._refreshHUD();
    if (this.health <= 0) {
      this.isGameOver = true;
      document.exitPointerLock?.();
      document.getElementById('gameover-stats').textContent = `Final Score: ${this.score} | Raiders Defeated: ${this.kills}`;
      document.getElementById('gameover-modal').classList.remove('hidden');
      document.getElementById('touch-layer').classList.remove('active');
    }
  }

  pushNotice(text, color = '#eef4ff') {
    const el = document.getElementById('notice-banner');
    el.textContent = text;
    el.style.color = color;
    this._noticeTimer = 3.5;
  }

  _showHitmarker(isKill) {
    const el = document.getElementById('hitmarker');
    el.style.color = isKill ? '#ff3838' : '#ffffff';
    el.style.opacity = '1';
    this._hitTimer = isKill ? 0.14 : 0.08;
  }

  _applyGfxTier(tier) {
    this.gfxTier = THREE.MathUtils.clamp(tier, 0, 3);
    const scales = [0.65, 0.78, 0.90, 1.0];
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2) * scales[this.gfxTier]);
    this.sunLight.castShadow = true;
    const shadowSizes = [512, 1024, 1536, 2048];
    const sz = shadowSizes[this.gfxTier];
    if (this.sunLight.shadow.mapSize.x !== sz) {
      this.sunLight.shadow.mapSize.set(sz, sz);
      if (this.sunLight.shadow.map) {
        this.sunLight.shadow.map.dispose();
        this.sunLight.shadow.map = null;
      }
    }
    const grassRatios = [0.35, 0.60, 0.85, 1.0];
    for (const g of this.world.grassInstanced) {
      g.mesh.count = Math.floor(g.fullCount * grassRatios[this.gfxTier]);
    }
  }

  _update(dt) {
    // Rolling FPS & AutoGraphics
    this._fpsFrames++;
    this._fpsTime += dt;
    this._gfxCooldown = Math.max(0, this._gfxCooldown - dt);
    if (this._fpsTime >= 1.2) {
      this.fps = Math.round(this._fpsFrames / this._fpsTime);
      if (this.gfxMode === 0 && this.isStarted && !this.isPaused) {
        if (this.fps < 42 && this.gfxTier > 0) {
          this._highTime = 0; this._gfxCooldown = 4;
          this._applyGfxTier(this.gfxTier - 1);
        } else if (this.fps >= 55 && this._gfxCooldown <= 0 && this.gfxTier < 3) {
          this._highTime += 1.2;
          if (this._highTime >= 4.0) { this._highTime = 0; this._gfxCooldown = 3; this._applyGfxTier(this.gfxTier + 1); }
        } else {
          this._highTime = 0;
        }
      }
      this._fpsFrames = 0; this._fpsTime = 0;
    }

    if (this._noticeTimer > 0) {
      this._noticeTimer -= dt;
      if (this._noticeTimer <= 0) document.getElementById('notice-banner').textContent = '';
    }
    if (this._hitTimer > 0) {
      this._hitTimer -= dt;
      if (this._hitTimer <= 0) document.getElementById('hitmarker').style.opacity = '0';
    }

    // Day-Night Cycle
    if (this.isStarted && !this.isPaused) {
      this.timeOfDay = (this.timeOfDay + 0.0045 * dt) % 1.0;
    }
    const angle = (this.timeOfDay - 0.25) * Math.PI * 2;
    const elev = Math.sin(angle);
    this.sunLight.position.set(Math.cos(angle) * 95, Math.max(12, Math.sin(angle) * 110), 48);
    const dayK = THREE.MathUtils.clamp((elev + 0.1) / 0.5, 0, 1);
    const sunsetK = THREE.MathUtils.clamp(1 - Math.abs(elev) * 4.0, 0, 1);
    this.sunLight.intensity = elev > -0.05 ? THREE.MathUtils.lerp(0.3, 1.55, Math.max(0, elev / 0.6)) : 0.25;
    this.sunLight.color.setRGB(1.0, THREE.MathUtils.lerp(0.68, 0.96, dayK), THREE.MathUtils.lerp(0.45, 0.88, dayK));
    const skyTop = new THREE.Color(0x091124).lerp(new THREE.Color(0x285ea8), dayK);
    const skyHor = new THREE.Color(0x162238).lerp(new THREE.Color(0x8bb0cf), dayK).lerp(new THREE.Color(0xd87a4a), sunsetK * 0.65);
    this.skyMat.uniforms.uTop.value.copy(skyTop);
    this.skyMat.uniforms.uHor.value.copy(skyHor);
    this.scene.fog.color.copy(skyHor);
    for (const pt of this.world.streetLights) pt.visible = elev < 0.18;

    if (!this.isStarted || this.isPaused || this.isGameOver) {
      this.world.update(dt * 0.2, this.playerPos, this.camera.position, this);
      return;
    }

    // Consume touch look
    if (this.touchLookDelta.lengthSq() > 0) {
      const s = this.sensitivity * 1.45 * (this.touchAimHeld ? 0.55 : 1.0);
      this.yaw -= this.touchLookDelta.x * s;
      this.pitch = THREE.MathUtils.clamp(this.pitch - this.touchLookDelta.y * s, -1.42, 1.42);
      this.touchLookDelta.set(0, 0);
    }

    this.fireTimer = Math.max(0, this.fireTimer - dt);
    if (this.muzzleTimer > 0) {
      this.muzzleTimer -= dt;
      if (this.muzzleTimer <= 0) this.muzzleLight.intensity = 0;
    }
    if (this.reloading) {
      this.reloadTimer -= dt;
      if (this.reloadTimer <= 0) {
        this.reloading = false;
        const w = this.weapons[this.weaponSlot];
        const take = Math.min(w.magSize - w.mag, w.reserve);
        w.mag += take; w.reserve -= take;
        this._refreshHUD();
      }
    }

    const w = this.weapons[this.weaponSlot];
    if (w.auto && (this.mouseFireHeld || this.touchFireHeld)) this._tryFire();

    // Movement
    let ix = (this.keys.has('KeyD') || this.keys.has('ArrowRight') ? 1 : 0) - (this.keys.has('KeyA') || this.keys.has('ArrowLeft') ? 1 : 0);
    let iz = (this.keys.has('KeyS') || this.keys.has('ArrowDown') ? 1 : 0) - (this.keys.has('KeyW') || this.keys.has('ArrowUp') ? 1 : 0);
    if (this.touchMove.lengthSq() > 0.01) { ix = this.touchMove.x; iz = this.touchMove.y; }
    const fwd = new THREE.Vector3(-Math.sin(this.yaw), 0, -Math.cos(this.yaw));
    const right = new THREE.Vector3(Math.cos(this.yaw), 0, -Math.sin(this.yaw));
    const moveDir = new THREE.Vector3().addScaledVector(right, ix).addScaledVector(fwd, -iz);
    if (moveDir.lengthSq() > 1) moveDir.normalize();

    this.crouching = this.keys.has('KeyC') || this.keys.has('ControlLeft') || this.touchCrouch;
    const aiming = (this.mouseAimHeld || this.touchAimHeld) && !this.reloading;
    const sprinting = (this.keys.has('ShiftLeft') || this.touchSprint) && moveDir.length() > 0.1 && !this.crouching && !aiming && this.stamina > 3;
    this.stamina = sprinting ? Math.max(0, this.stamina - 22 * dt) : Math.min(this.maxStamina, this.stamina + 16 * dt);

    const spd = this.crouching ? 3.6 : (sprinting ? 10.4 : 6.2);
    this.playerVel.x = THREE.MathUtils.lerp(this.playerVel.x, moveDir.x * spd, Math.min(1, dt * 14));
    this.playerVel.z = THREE.MathUtils.lerp(this.playerVel.z, moveDir.z * spd, Math.min(1, dt * 14));

    if (this.onGround && (this.keys.has('Space') || this.touchJumpQueued)) {
      this.playerVel.y = 7.6;
      this.onGround = false;
      this.touchJumpQueued = false;
    }
    this.touchJumpQueued = false;
    this.playerVel.y -= 22 * dt;

    this.playerPos.addScaledVector(this.playerVel, dt);
    this.world.resolveHorizontalCollision(this.playerPos, 0.48);
    const floorY = this.world.getFloorHeight(this.playerPos.x, this.playerPos.z);
    if (this.playerPos.y <= floorY) {
      this.playerPos.y = floorY;
      this.playerVel.y = 0;
      this.onGround = true;
    } else {
      this.onGround = false;
    }

    // TPS Body & Animations
    this.tpsGroup.position.copy(this.playerPos);
    this.tpsGroup.rotation.y = this.yaw;
    if (this.tpsCharMixer) this.tpsCharMixer.update(dt);
    if (this.fpsGunMixer) this.fpsGunMixer.update(dt);

    const hSpeed = Math.hypot(this.playerVel.x, this.playerVel.z);
    if (!this.onGround) this._playTpsAnim('Jump');
    else if (hSpeed > 7.2) this._playTpsAnim('Run');
    else if (hSpeed > 0.8) this._playTpsAnim('Walk');
    else this._playTpsAnim('Idle');

    if (this.onGround && hSpeed > 1.2) {
      this.bobTime += dt * hSpeed * 1.45;
      this.footstepTimer -= dt;
      if (this.footstepTimer <= 0) {
        audio.playFootstep();
        this.footstepTimer = sprinting ? 0.34 : 0.48;
      }
    } else {
      this.bobTime += dt * 1.5;
    }

    // Camera & ADS Framing
    this.eyeHeight = THREE.MathUtils.lerp(this.eyeHeight, this.crouching ? 1.08 : 1.62, Math.min(1, dt * 12));
    const targetFov = aiming ? w.adsFov : (75 + (sprinting ? 6 : 0));
    if (Math.abs(this.camera.fov - targetFov) > 0.05) {
      this.camera.fov = THREE.MathUtils.lerp(this.camera.fov, targetFov, Math.min(1, dt * 12));
      this.camera.updateProjectionMatrix();
    }

    const q = new THREE.Quaternion().setFromEuler(new THREE.Euler(this.pitch, this.yaw, 0, 'YXZ'));
    this.camera.quaternion.copy(q);
    const headPos = this.playerPos.clone().add(new THREE.Vector3(0, this.eyeHeight, 0));
    if (this.isThirdPerson) {
      const camBack = new THREE.Vector3(0.62, 0.22, aiming ? 1.95 : 3.25).applyQuaternion(q);
      const tpsCamPos = headPos.add(camBack);
      const minCamY = this.world.getFloorHeight(tpsCamPos.x, tpsCamPos.z) + 0.35;
      tpsCamPos.y = Math.max(tpsCamPos.y, minCamY);
      this.camera.position.copy(tpsCamPos);
    } else {
      this.camera.position.copy(headPos);
    }

    const bobAmp = (this.onGround && hSpeed > 1.2) ? (aiming ? 0.004 : 0.015) : 0.003;
    const baseTarget = aiming ? new THREE.Vector3(0, -0.13, -0.30) : new THREE.Vector3(0.22, -0.18, -0.38);
    this.recoilOffset.lerp(new THREE.Vector3(), Math.min(1, dt * 14));
    const bobVec = new THREE.Vector3(Math.cos(this.bobTime * 0.5) * bobAmp, Math.abs(Math.sin(this.bobTime)) * bobAmp, 0);
    this.fpsPivot.position.lerp(baseTarget.add(bobVec).add(this.recoilOffset), Math.min(1, dt * 16));

    this.world.update(dt, this.playerPos, this.camera.position, this);
    this._updateLiveHUD();
    this._drawMinimap();
  }

  _refreshHUD() {
    const w = this.weapons[this.weaponSlot];
    document.getElementById('hp-label').textContent = `HP: ${Math.ceil(this.health)} / ${this.maxHealth}`;
    const hpFill = document.getElementById('hp-fill');
    hpFill.style.width = `${(this.health / this.maxHealth) * 100}%`;
    hpFill.style.background = this.health < 35 ? '#f24141' : '#38e572';
    document.getElementById('weapon-name').textContent = w.name;
    document.getElementById('ammo-text').textContent = `${w.mag} / ${w.reserve}`;
    document.getElementById('score-line').textContent = `Score: ${this.score} | Eliminations: ${this.kills}`;

    const lines = ['ACTIVE OBJECTIVES:'];
    for (const op of this.world.outposts) {
      lines.push(op.cleared ? `✓ ${op.name} [SECURED]` : `• ${op.name} (${op.remaining}/${op.total} left)`);
    }
    lines.push('• Talk to Commander Vance [E]');
    document.getElementById('mission-lines').textContent = lines.join('\n');

    const btns = document.getElementById('slots-row').children;
    for (let i = 0; i < btns.length; i++) {
      btns[i].classList.toggle('active', i === this.weaponSlot);
      btns[i].classList.toggle('locked', !this.weapons[i].unlocked);
    }
  }

  _updateLiveHUD() {
    document.getElementById('stam-fill').style.width = `${(this.stamina / this.maxStamina) * 100}%`;
    const deg = (((-THREE.MathUtils.radToDeg(this.yaw)) % 360) + 360) % 360;
    const dirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    const dirName = dirs[Math.round(deg / 45) % 8];
    const hrs = Math.floor(this.timeOfDay * 24) % 24;
    const mins = Math.floor(((this.timeOfDay * 24) % 1) * 60);
    const hh = String(hrs).padStart(2, '0');
    const mm = String(mins).padStart(2, '0');
    document.getElementById('compass-line').textContent = `Facing: ${dirName} (${Math.round(deg)}°) | ${hh}:${mm} | ${this.isThirdPerson ? '3rd Person' : '1st Person'}`;
    const pct = [65, 78, 90, 100][this.gfxTier];
    document.getElementById('fps-line').textContent = `${this.fps} FPS | ${this.gfxMode === 0 ? 'AUTO' : 'GFX'}: ${TIER_NAMES[this.gfxTier]} (${pct}%)`;

    let nearNpc = null;
    for (const npc of this.world.npcs) {
      if (npc.position.distanceTo(this.playerPos) < 4.5) { nearNpc = npc; break; }
    }
    document.getElementById('interact-prompt').textContent = nearNpc ? `[E] Talk to ${nearNpc.userData.displayName}` : '';
    document.getElementById('t-talk').style.display = (nearNpc && this.touchEnabled) ? 'block' : 'none';
  }

  _drawMinimap() {
    const ctx = this._minimapCtx;
    const sz = 132;
    const c = sz / 2;
    const R = 60;
    const sc = R / 95;
    ctx.clearRect(0, 0, sz, sz);
    ctx.save();
    ctx.beginPath(); ctx.arc(c, c, R + 3, 0, Math.PI * 2); ctx.clip();

    const cosY = Math.cos(this.yaw);
    const sinY = Math.sin(this.yaw);
    const project = (wx, wz) => {
      const dx = wx - this.playerPos.x;
      const dz = wz - this.playerPos.z;
      return [c + (dx * cosY - dz * sinY) * sc, c + (dx * sinY + dz * cosY) * sc];
    };

    ctx.fillStyle = 'rgba(100, 120, 145, 0.45)';
    for (const fp of this.world.buildingFootprints) {
      const [px, py] = project(fp.x, fp.z);
      ctx.fillRect(px - (fp.w * sc) / 2, py - (fp.h * sc) / 2, fp.w * sc, fp.h * sc);
    }

    ctx.strokeStyle = '#ffb82e'; ctx.lineWidth = 2;
    for (const op of this.world.outposts) {
      if (op.cleared) continue;
      const [px, py] = project(op.center.x, op.center.z);
      ctx.beginPath(); ctx.arc(px, py, 5, 0, Math.PI * 2); ctx.stroke();
    }

    ctx.fillStyle = '#47ebff';
    for (const pk of this.world.pickups) {
      if (!pk.userData.active) continue;
      const [px, py] = project(pk.position.x, pk.position.z);
      ctx.beginPath(); ctx.arc(px, py, 2.5, 0, Math.PI * 2); ctx.fill();
    }

    ctx.fillStyle = '#4be07a';
    for (const npc of this.world.npcs) {
      const [px, py] = project(npc.position.x, npc.position.z);
      ctx.beginPath(); ctx.arc(px, py, 2.5, 0, Math.PI * 2); ctx.fill();
    }

    ctx.fillStyle = '#ff3d3d';
    for (const en of this.world.enemies) {
      if (en.userData.dead) continue;
      const [px, py] = project(en.position.x, en.position.z);
      ctx.beginPath(); ctx.arc(px, py, 3.2, 0, Math.PI * 2); ctx.fill();
    }

    ctx.restore();
    // Player center triangle
    ctx.fillStyle = '#ffffff';
    ctx.beginPath();
    ctx.moveTo(c, c - 6);
    ctx.lineTo(c - 4.5, c + 4.5);
    ctx.lineTo(c + 4.5, c + 4.5);
    ctx.closePath();
    ctx.fill();
  }
}

const game = new HorizonGame();
game.init().catch((err) => console.error('Game init failed:', err));
