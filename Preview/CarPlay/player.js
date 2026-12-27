const catalog = [
  {name: 'Al-Fatihah', number: 1, first: 1, count: 7},
  {name: 'Al-Ikhlas', number: 112, first: 6222, count: 4},
  {name: 'Al-Falaq', number: 113, first: 6226, count: 5},
  {name: 'An-Nas', number: 114, first: 6231, count: 6}
];
const $ = id => document.getElementById(id);
let surah = catalog[1], ayah = 1, mode = 'Practice', page = 'now', chosenMode = 'Practice';
const ctx = new AudioContext(), cache = new Map();
let source = null, buffer = null, playing = false, offset = 0, started = 0, generation = 0, frame = 0;

function icon(name) {
  return `<svg aria-hidden="true"><use href="#i-${name}"></use></svg>`;
}

function position() {
  return source ? Math.min(buffer.duration, ctx.currentTime - started) : offset;
}

async function load(id) {
  if (!cache.has(id)) {
    cache.set(id, fetch(`../Audio/${id}.mp3`).then(response => {
      if (!response.ok) throw Error('Audio unavailable');
      return response.arrayBuffer();
    }).then(data => ctx.decodeAudioData(data)).catch(error => {
      cache.delete(id);
      throw error;
    }));
  }
  return cache.get(id);
}

function asPractice(clip) {
  const result = ctx.createBuffer(clip.numberOfChannels, clip.length * 3, clip.sampleRate);
  for (let channel = 0; channel < clip.numberOfChannels; channel++) {
    const samples = clip.getChannelData(channel);
    result.copyToChannel(samples, channel, 0);
    result.copyToChannel(samples, channel, 2 * clip.length);
  }
  return result;
}

async function cue(play, at = 0) {
  const ticket = ++generation;
  cancelAnimationFrame(frame);
  if (source) {
    source.onended = null;
    source.stop();
    source.disconnect();
    source = null;
  }
  playing = play;
  offset = at;
  buffer = null;
  $('error').hidden = true;
  render();
  paint();
  try {
    const ready = play ? ctx.resume() : Promise.resolve();
    const [clip] = await Promise.all([load(surah.first + ayah - 1), ready]);
    if (ticket !== generation) return;
    buffer = mode === 'Practice' ? asPractice(clip) : clip;
    offset = Math.min(offset, Math.max(0, buffer.duration - .001));
    if (playing) {
      source = ctx.createBufferSource();
      source.buffer = buffer;
      source.connect(ctx.destination);
      source.onended = () => {
        if (ticket !== generation) return;
        source.disconnect();
        source = null;
        if (ayah < surah.count) {
          ayah++;
          cue(true);
        } else {
          ayah = 1;
          cue(false);
        }
      };
      started = ctx.currentTime - offset;
      source.start(0, offset);
    }
    paint();
    if (playing) frame = requestAnimationFrame(tick);
  } catch (error) {
    if (ticket !== generation) return;
    playing = false;
    source = null;
    $('error').textContent = 'Audio unavailable. Press Play to retry.';
    $('error').hidden = false;
    render();
    paint();
  }
}

function tick() {
  paint();
  if (playing && source) frame = requestAnimationFrame(tick);
}

function time(seconds) {
  const whole = Math.max(0, Math.floor(seconds));
  return `${Math.floor(whole / 60)}:${String(whole % 60).padStart(2, '0')}`;
}

function paint() {
  const duration = buffer ? buffer.duration : 0;
  const current = duration ? Math.min(position(), duration) : 0;
  const progress = duration ? current / duration : 0;
  $('fill').style.transform = `scaleX(${progress})`;
  $('elapsed').textContent = time(current);
  $('left').textContent = `-${time(duration - current)}`;
  const phase = Math.min(2, Math.floor(progress * 3));
  [...$('phases').children].forEach((item, index) => {
    item.classList.toggle('active', index === phase);
    item.classList.toggle('done', index < phase);
    if (index === phase && !item.hasAttribute('aria-current')) item.setAttribute('aria-current', 'step');
    else if (index !== phase && item.hasAttribute('aria-current')) item.removeAttribute('aria-current');
  });
}

function row(key, symbol, title, subtitle, end = 'forward') {
  const button = document.createElement('button');
  button.className = 'row';
  button.dataset.key = key;
  button.innerHTML = `<span class="row-icon">${icon(symbol)}</span><span class="row-copy"><span class="row-title"></span><span class="row-subtitle"></span></span><span class="row-end${end === 'check' ? ' row-current' : ''}">${icon(end)}</span>`;
  button.querySelector('.row-title').textContent = title;
  button.querySelector('.row-subtitle').textContent = subtitle;
  if (end === 'check') button.setAttribute('aria-current', 'true');
  return button;
}

function showPage(next, focus) {
  page = next;
  render();
  if (focus) {
    const target = focus.startsWith('row:') ? $('rows').querySelector(`[data-key="${focus.slice(4)}"]`) : $(focus);
    if (target) target.focus();
  }
}

function renderRows() {
  const rows = $('rows');
  const focused = document.activeElement && document.activeElement.dataset.key;
  rows.replaceChildren();
  if (page === 'home') {
    const label = playing ? surah.name : position() > 0 ? `Resume ${surah.name}` : `Play ${surah.name}`;
    const current = row('current', playing ? 'wave' : 'play', label, `${mode} \u00b7 Ayah ${ayah} of ${surah.count}`);
    current.onclick = () => {
      if (!playing) cue(true, position());
      showPage('now', 'play');
    };
    rows.append(current);
    for (const item of [
      ['Practice', 'book', 'Hear each ayah twice with a pause'],
      ['Listen', 'ear', 'Play each ayah once']
    ]) {
      const button = row(item[0], item[1], item[0], item[2]);
      button.onclick = () => {
        chosenMode = item[0];
        showPage('surahs', 'back');
      };
      rows.append(button);
    }
  } else if (page === 'surahs') {
    for (const item of catalog) {
      const button = row(String(item.first), 'book', item.name, `${item.count} ayahs`);
      button.onclick = () => {
        surah = item;
        ayah = 1;
        mode = chosenMode;
        page = 'now';
        cue(true);
        $('play').focus();
      };
      rows.append(button);
    }
  } else if (page === 'queue') {
    for (let number = 1; number <= surah.count; number++) {
      const button = row(String(number), 'book', `Ayah ${number}`, number === ayah ? 'Current ayah' : surah.name, number === ayah ? 'check' : 'forward');
      button.onclick = () => {
        ayah = number;
        page = 'now';
        cue(true);
        $('play').focus();
      };
      rows.append(button);
    }
  }
  if (focused) {
    const replacement = rows.querySelector(`[data-key="${focused}"]`);
    if (replacement) replacement.focus();
  }
}

function render() {
  $('cover').src = `Cover-${surah.number}.jpg`;
  $('title').textContent = `${surah.name} \u00b7 Ayah ${ayah}`;
  $('album').textContent = mode;
  $('play').innerHTML = icon(playing ? 'pause' : 'play');
  $('play').setAttribute('aria-label', playing ? 'Pause' : 'Play');
  $('previous').disabled = ayah === 1;
  $('next').disabled = ayah === surah.count;
  $('now').hidden = page !== 'now';
  $('rows').hidden = page === 'now';
  $('caption').textContent = page === 'home' ? 'Ayah Loop' : page === 'surahs' ? chosenMode : page === 'queue' ? surah.name : '';
  $('back').innerHTML = `${icon('back')}<span>${page === 'now' ? 'Browse' : 'Back'}</span>`;
  $('queue').innerHTML = `${icon(page === 'now' ? 'list' : 'wave')}<span>${page === 'now' ? 'Ayahs' : 'Now Playing'}</span>`;
  $('queue').setAttribute('aria-label', page === 'now' ? 'Ayahs' : 'Now Playing');
  $('practice').setAttribute('aria-pressed', String(mode === 'Practice'));
  $('listen').setAttribute('aria-pressed', String(mode === 'Listen'));
  $('explain').textContent = mode === 'Practice' ? 'Each ayah plays twice, with time to recite in between.' : 'Each ayah plays once, without a pause.';
  $('phases').hidden = mode !== 'Practice';
  $('continuous').hidden = mode !== 'Listen';
  $('count').textContent = `Ayah ${ayah} of ${surah.count}`;
  if (page !== 'now') renderRows();
}

$('play').onclick = () => cue(!playing, position());
$('previous').onclick = () => { if (ayah > 1) { ayah--; cue(playing); } };
$('next').onclick = () => { if (ayah < surah.count) { ayah++; cue(playing); } };
$('replay').onclick = () => cue(true);
$('back').onclick = () => {
  if (page === 'now') showPage('home', 'row:current');
  else if (page === 'surahs') showPage('home', `row:${chosenMode}`);
  else if (page === 'queue') showPage('now', 'queue');
  else showPage('now', 'back');
};
$('queue').onclick = () => {
  if (page === 'now') showPage('queue', 'back');
  else showPage('now', 'play');
};
for (const item of ['Practice', 'Listen']) {
  $(item.toLowerCase()).onclick = () => {
    if (mode === item) return;
    mode = item;
    page = 'now';
    cue(playing);
  };
}
cue(false);
