class AudioEngine {
  constructor() {
    this.ctx = null;
  }

  _ensure() {
    if (!this.ctx && typeof window !== 'undefined') {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (AC) this.ctx = new AC();
    }
    if (this.ctx && this.ctx.state === 'suspended') {
      this.ctx.resume().catch(() => {});
    }
    return this.ctx;
  }

  playShot(kind) {
    const ctx = this._ensure();
    if (!ctx) return;
    const cfg = {
      pistol: { dur: 0.16, freq: 210, decay: 22, gain: 0.28 },
      revolver: { dur: 0.25, freq: 165, decay: 15, gain: 0.35 },
      smg: { dur: 0.10, freq: 260, decay: 30, gain: 0.22 },
      rifle: { dur: 0.15, freq: 195, decay: 24, gain: 0.28 },
      shotgun: { dur: 0.30, freq: 120, decay: 11, gain: 0.42 },
      sniper: { dur: 0.38, freq: 140, decay: 9, gain: 0.42 },
    }[kind] || { dur: 0.15, freq: 200, decay: 22, gain: 0.25 };

    const now = ctx.currentTime;
    const n = Math.floor(ctx.sampleRate * cfg.dur);
    const buf = ctx.createBuffer(1, n, ctx.sampleRate);
    const ch = buf.getChannelData(0);
    let lp = 0;
    for (let i = 0; i < n; i++) {
      const t = i / ctx.sampleRate;
      const env = Math.exp(-t * cfg.decay);
      const tone = Math.sin(2 * Math.PI * (cfg.freq * Math.exp(-t * 14) + 42) * t);
      lp = lp * 0.65 + (Math.random() * 2 - 1) * 0.35;
      ch[i] = (tone * 0.25 + lp * 0.75) * env;
    }
    const src = ctx.createBufferSource();
    src.buffer = buf;
    const g = ctx.createGain();
    g.gain.setValueAtTime(cfg.gain, now);
    src.connect(g).connect(ctx.destination);
    src.start(now);
  }

  playTone(f0, f1, dur = 0.12, gainVal = 0.16) {
    const ctx = this._ensure();
    if (!ctx) return;
    const now = ctx.currentTime;
    const osc = ctx.createOscillator();
    const g = ctx.createGain();
    osc.frequency.setValueAtTime(f0, now);
    osc.frequency.exponentialRampToValueAtTime(Math.max(40, f1), now + dur);
    g.gain.setValueAtTime(gainVal, now);
    g.gain.exponentialRampToValueAtTime(0.001, now + dur);
    osc.connect(g).connect(ctx.destination);
    osc.start(now);
    osc.stop(now + dur);
  }

  playReload() {
    this.playTone(900, 520, 0.06, 0.14);
    setTimeout(() => this.playTone(1250, 1550, 0.07, 0.14), 160);
  }

  playHit(isKill) {
    if (isKill) this.playTone(880, 1320, 0.18, 0.2);
    else this.playTone(1650, 2150, 0.06, 0.15);
  }

  playPickup() {
    this.playTone(523, 1046, 0.22, 0.18);
  }

  playHurt() {
    this.playTone(150, 65, 0.16, 0.24);
  }

  playFootstep() {
    this.playTone(110 + Math.random() * 25, 55, 0.055, 0.04);
  }
}

export const audio = new AudioEngine();
