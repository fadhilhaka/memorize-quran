// Plays an ayah: once, or twice with a silence of the same length in between. The clock is the audio's own.
export class Recitation {
  constructor(seconds, folder) { this.seconds = seconds; this.folder = folder; this.sounds = new Map(); this.sources = []; this.on = false; this.base = 0; this.from = 0; this.turn = 0; }
  duration(recording) { return this.sounds.get(recording)?.duration ?? this.seconds[recording] ?? null; }

  /// Has to be called while a finger or key is down, as browsers ask.
  wake() {
    this.context ??= new (window.AudioContext || window.webkitAudioContext)({ latencyHint: 'interactive' });
    if (this.context.state !== 'running') this.context.resume().catch(() => {});
  }
  async sound(recording) {
    if (this.sounds.has(recording)) return this.sounds.get(recording);
    const data = await (await fetch(new URL(recording + '.mp3', this.folder))).arrayBuffer();
    const sound = await this.context.decodeAudioData(data); this.sounds.set(recording, sound); return sound;
  }
  prepare(recording) { if (this.context && this.seconds[recording] != null && !this.sounds.has(recording)) this.sound(recording).catch(() => {}); }

  async play(recording, at, practice) {
    this.wake(); this.quiet(); this.on = false; this.base = at; const turn = ++this.turn;
    let sound = this.sounds.get(recording);
    if (!sound) { try { sound = await this.sound(recording); } catch { if (turn === this.turn) this.onfail?.(); return; } if (turn !== this.turn) return; }
    const d = sound.duration, now = this.context.currentTime + .03, start = begin => {
      const source = this.context.createBufferSource(); source.buffer = sound; source.connect(this.context.destination);
      if (at <= begin) source.start(now + begin - at); else if (at < begin + d) source.start(now, at - begin); else return;
      this.sources.push(source);
    };
    start(0); if (practice) start(2 * d);
    this.from = now; this.on = true; this.prepare(recording + 1);
  }
  quiet() { for (const s of this.sources) { try { s.stop(); } catch {} s.disconnect(); } this.sources = []; }
  pause() { this.base = this.position(); this.on = false; this.turn++; this.quiet(); }
  /// Where the recitation is for the ear: the sound leaves the speaker a little after it is due.
  position() {
    if (!this.on) return this.base;
    const late = this.context.outputLatency || this.context.baseLatency || 0;
    return this.base + Math.max(0, this.context.currentTime - this.from - Math.min(.3, late));
  }
}
