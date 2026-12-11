'use strict';

// Everything is drawn in a fixed 400 x 640 space, then scaled to fit the screen.
const W = 400, H = 640;
const GOAL = { left: 45, right: 355, top: 150, bottom: 330 };
const SPOT = { x: 200, y: 535 };
const KEEPER_HOME = { x: 200, y: 275 };
const SHOTS = 5;
const SAVE_CHANCE = 0.25; // lower = easier

const canvas = document.getElementById('game');
const ctx = canvas.getContext('2d');

let state, results, ball, keeper, shot, timer, confetti = [], lastSaved = false;

function resize() {
  const scale = Math.min(innerWidth / W, innerHeight / H);
  const dpr = window.devicePixelRatio || 1;
  canvas.style.width = W * scale + 'px';
  canvas.style.height = H * scale + 'px';
  canvas.width = Math.round(W * scale * dpr);
  canvas.height = Math.round(H * scale * dpr);
  ctx.setTransform(scale * dpr, 0, 0, scale * dpr, 0, 0);
}
addEventListener('resize', resize);

function newGame() {
  results = [];
  confetti = [];
  lastSaved = false;
  nextShot();
}

function nextShot() {
  state = 'aim';
  timer = 0;
  shot = null;
  ball = { x: SPOT.x, y: SPOT.y, r: 28, spin: 0 };
  keeper = { x: KEEPER_HOME.x, y: KEEPER_HOME.y, tilt: 0 };
}

const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
const lerp = (a, b, t) => a + (b - a) * t;

function shoot(x, y) {
  // Near misses are nudged into the goal; only a very wild tap goes wide.
  const wide = x < GOAL.left - 25 || x > GOAL.right + 25 || y < GOAL.top - 55;
  const target = wide
    ? { x: clamp(x, 15, W - 15), y: clamp(y, 90, GOAL.bottom) }
    : { x: clamp(x, GOAL.left + 20, GOAL.right - 20), y: clamp(y, GOAL.top + 20, GOAL.bottom - 18) };

  // Never save twice in a row, so there is always a goal coming soon.
  const saved = !wide && !lastSaved && Math.random() < SAVE_CHANCE;
  lastSaved = saved;

  let dive;
  if (saved) {
    dive = { x: target.x, y: clamp(target.y + 20, 195, 290) };
  } else {
    const side = target.x < 200 ? 1 : -1; // the keeper guesses the wrong way
    dive = { x: 200 + side * (75 + Math.random() * 35), y: 225 + Math.random() * 60 };
  }

  shot = { target, dive, outcome: wide ? 'miss' : saved ? 'save' : 'goal' };
  state = 'flying';
  timer = 0;
  sound('kick');
}

function finishShot() {
  state = 'result';
  timer = 0;
  results.push(shot.outcome);
  sound(shot.outcome);
  if (shot.outcome === 'goal') burst(70);
}

function burst(n) {
  const colours = ['#ffd43b', '#ff6b6b', '#4dabf7', '#ffffff', '#cc5de8', '#69db7c'];
  for (let i = 0; i < n; i++) {
    confetti.push({
      x: 200, y: 240,
      vx: (Math.random() - 0.5) * 420,
      vy: -Math.random() * 420 - 60,
      c: colours[i % colours.length],
      a: Math.random() * 6,
      life: 1.8,
    });
  }
}

// --- Sound (made in code, so there are no audio files) ---
let audio;
function tone(freq, start, length, type = 'triangle', volume = 0.15) {
  const osc = audio.createOscillator();
  const gain = audio.createGain();
  const t = audio.currentTime + start;
  osc.type = type;
  osc.frequency.value = freq;
  gain.gain.setValueAtTime(volume, t);
  gain.gain.exponentialRampToValueAtTime(0.001, t + length);
  osc.connect(gain).connect(audio.destination);
  osc.start(t);
  osc.stop(t + length);
}
function sound(name) {
  try {
    audio = audio || new (window.AudioContext || window.webkitAudioContext)();
    audio.resume();
    if (name === 'kick') tone(110, 0, 0.15, 'sine', 0.4);
    if (name === 'goal') [523, 659, 784, 1047].forEach((f, i) => tone(f, i * 0.11, 0.3));
    if (name === 'save') [330, 262].forEach((f, i) => tone(f, i * 0.18, 0.25));
    if (name === 'miss') [294, 247].forEach((f, i) => tone(f, i * 0.18, 0.25));
  } catch (e) { /* the game works fine without sound */ }
}

// --- Input ---
function press(x, y) {
  if (state === 'aim') {
    if (y < 440) shoot(x, y);
  } else if (state === 'result' && timer > 0.7) {
    if (results.length >= SHOTS) {
      state = 'over';
      timer = 0;
      burst(100);
      sound('goal');
    } else nextShot();
  } else if (state === 'over' && timer > 1) {
    newGame();
  }
}
canvas.addEventListener('pointerdown', (e) => {
  const box = canvas.getBoundingClientRect();
  press((e.clientX - box.left) * W / box.width, (e.clientY - box.top) * H / box.height);
});
// Keyboard: left / up / right to shoot, space to carry on.
addEventListener('keydown', (e) => {
  if (e.repeat) return;
  const aims = { ArrowLeft: [85, 220], ArrowUp: [200, 180], ArrowRight: [315, 220] };
  if (state === 'aim' && aims[e.key]) press(...aims[e.key]);
  else if (state !== 'aim' && (e.key === ' ' || e.key === 'Enter')) press(0, 0);
});

// --- Update ---
function update(dt) {
  timer += dt;
  if (state === 'flying') {
    const t = Math.min(timer / 0.65, 1);
    ball.x = lerp(SPOT.x, shot.target.x, t);
    ball.y = lerp(SPOT.y, shot.target.y, t) - Math.sin(t * Math.PI) * 35;
    ball.r = lerp(28, 15, t);
    ball.spin = t * 10;
    const k = Math.min(timer / 0.5, 1);
    keeper.x = lerp(KEEPER_HOME.x, shot.dive.x, k);
    keeper.y = lerp(KEEPER_HOME.y, shot.dive.y, k);
    keeper.tilt = clamp((shot.dive.x - 200) / 100, -1, 1) * k;
    if (t === 1) finishShot();
  } else if (state === 'aim') {
    keeper.x = 200 + Math.sin(timer * 2) * 35;
  }
  for (const p of confetti) {
    p.x += p.vx * dt;
    p.y += p.vy * dt;
    p.vy += 500 * dt;
    p.a += 8 * dt;
    p.life -= dt;
  }
  confetti = confetti.filter((p) => p.life > 0);
}

// --- Drawing ---
function rect(x, y, w, h, colour) {
  ctx.fillStyle = colour;
  ctx.fillRect(x, y, w, h);
}
function circle(x, y, r, colour) {
  ctx.fillStyle = colour;
  ctx.beginPath();
  ctx.arc(x, y, r, 0, Math.PI * 2);
  ctx.fill();
}
function line(x1, y1, x2, y2, colour, width) {
  ctx.strokeStyle = colour;
  ctx.lineWidth = width;
  ctx.lineCap = 'round';
  ctx.beginPath();
  ctx.moveTo(x1, y1);
  ctx.lineTo(x2, y2);
  ctx.stroke();
}
function words(text, x, y, size, colour = '#fff') {
  ctx.font = `900 ${size}px "Comic Sans MS", "Chalkboard SE", ui-rounded, system-ui, sans-serif`;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.lineJoin = 'round';
  ctx.lineWidth = size / 5;
  ctx.strokeStyle = '#1b3a57';
  ctx.strokeText(text, x, y);
  ctx.fillStyle = colour;
  ctx.fillText(text, x, y);
}
function star(x, y, r, colour) {
  ctx.beginPath();
  for (let i = 0; i < 10; i++) {
    const a = -Math.PI / 2 + i * Math.PI / 5;
    const d = i % 2 ? r * 0.45 : r;
    ctx.lineTo(x + Math.cos(a) * d, y + Math.sin(a) * d);
  }
  ctx.closePath();
  ctx.fillStyle = colour;
  ctx.fill();
  ctx.strokeStyle = '#1b3a57';
  ctx.lineWidth = 2;
  ctx.stroke();
}

function drawPitch() {
  rect(0, 0, W, 300, '#4cb7f5');
  // crowd
  rect(0, 95, W, 205, '#34495e');
  const heads = ['#ffd43b', '#ff8787', '#74c0fc', '#f8f9fa', '#b197fc'];
  const cheering = state === 'result' && shot.outcome === 'goal';
  for (let row = 0; row < 7; row++) {
    for (let col = 0; col < 18; col++) {
      const jump = cheering ? Math.abs(Math.sin(timer * 10 + col + row)) * 7 : 0;
      circle(col * 24 + (row % 2) * 12, 112 + row * 27 - jump, 8, heads[(col * 3 + row) % heads.length]);
    }
  }
  for (let i = 0; i < 8; i++) rect(0, 300 + i * 45, W, 45, i % 2 ? '#37b24d' : '#2f9e44');
  line(0, 330, W, 330, '#fff', 4);
  circle(SPOT.x, SPOT.y + 25, 6, '#fff');
}

function drawGoal() {
  const { left, right, top, bottom } = GOAL;
  rect(left, top, right - left, bottom - top, 'rgba(255,255,255,0.12)');
  for (let x = left; x <= right; x += 22) line(x, top, x, bottom, 'rgba(255,255,255,0.45)', 1);
  for (let y = top; y <= bottom; y += 20) line(left, y, right, y, 'rgba(255,255,255,0.45)', 1);
  line(left, bottom, left, top, '#fff', 9);
  line(left, top, right, top, '#fff', 9);
  line(right, top, right, bottom, '#fff', 9);
}

function drawKeeper() {
  ctx.save();
  ctx.translate(keeper.x, keeper.y);
  ctx.rotate(keeper.tilt);
  line(-12, 20, -18, 52, '#212529', 13); // legs
  line(12, 20, 18, 52, '#212529', 13);
  line(-18, -14, -46, -36, '#ff922b', 12); // arms
  line(18, -14, 46, -36, '#ff922b', 12);
  circle(-49, -40, 11, '#fff'); // gloves
  circle(49, -40, 11, '#fff');
  line(0, -12, 0, 18, '#ff922b', 36); // body
  circle(0, -48, 19, '#f1c27d'); // head
  ctx.fillStyle = '#5c3d2e';
  ctx.beginPath();
  ctx.arc(0, -52, 19, Math.PI, 0);
  ctx.fill();
  circle(-7, -47, 3, '#212529');
  circle(7, -47, 3, '#212529');
  line(-6, -38, 6, -38, '#212529', 3);
  ctx.restore();
}

function drawBall() {
  ctx.fillStyle = 'rgba(0,0,0,0.2)';
  ctx.beginPath();
  ctx.ellipse(ball.x, state === 'aim' ? ball.y + ball.r : ball.y + ball.r + 6, ball.r, ball.r * 0.3, 0, 0, Math.PI * 2);
  ctx.fill();
  ctx.save();
  ctx.translate(ball.x, ball.y);
  ctx.rotate(ball.spin);
  circle(0, 0, ball.r, '#fff');
  circle(0, 0, ball.r * 0.34, '#212529');
  for (let i = 0; i < 5; i++) {
    const a = i * Math.PI * 2 / 5;
    circle(Math.cos(a) * ball.r * 0.74, Math.sin(a) * ball.r * 0.74, ball.r * 0.17, '#212529');
  }
  ctx.strokeStyle = '#212529';
  ctx.lineWidth = 2;
  ctx.beginPath();
  ctx.arc(0, 0, ball.r, 0, Math.PI * 2);
  ctx.stroke();
  ctx.restore();
}

function draw() {
  drawPitch();
  drawGoal();
  drawKeeper();
  drawBall();

  const goals = results.filter((r) => r === 'goal').length;
  // one star slot per shot
  for (let i = 0; i < SHOTS; i++) {
    const r = results[i];
    if (!r) circle(100 + i * 50, 42, 15, 'rgba(255,255,255,0.55)');
    else if (r === 'goal') star(100 + i * 50, 42, 22, '#ffd43b');
    else words('✕', 100 + i * 50, 42, 30, '#ff8787');
  }

  if (state === 'aim') {
    words('Tap the goal!', 200, 435, 34);
    const bounce = Math.sin(timer * 5) * 6;
    words('👆', 200, 478 + bounce, 30);
  }
  if (state === 'result') {
    const message = { goal: 'GOAL!', save: 'Saved!', miss: 'So close!' }[shot.outcome];
    const pop = Math.min(timer * 4, 1);
    words(message, 200, 400, (shot.outcome === 'goal' ? 80 : 56) * pop + 1, shot.outcome === 'goal' ? '#ffd43b' : '#fff');
    if (timer > 0.7) words('Tap to carry on ▶', 200, 600, 28);
  }
  if (state === 'over') {
    rect(0, 0, W, H, 'rgba(20,40,70,0.82)');
    words('🏆', 200, 155, 100);
    words(goals === SHOTS ? 'SUPERSTAR!' : goals >= 3 ? 'Brilliant!' : 'Great try!', 200, 275, 52, '#ffd43b');
    words(`You scored ${goals}`, 200, 345, 36);
    for (let i = 0; i < goals; i++) star(200 + (i - (goals - 1) / 2) * 58, 420, 26, '#ffd43b');
    if (timer > 1) words('Tap to play again ▶', 200, 530, 30);
  }

  for (const p of confetti) {
    ctx.save();
    ctx.translate(p.x, p.y);
    ctx.rotate(p.a);
    rect(-5, -3, 10, 6, p.c);
    ctx.restore();
  }
}

let last = performance.now();
function frame(now) {
  update(Math.min((now - last) / 1000, 0.05));
  last = now;
  draw();
  requestAnimationFrame(frame);
}

resize();
newGame();
requestAnimationFrame(frame);

if ('serviceWorker' in navigator) navigator.serviceWorker.register('sw.js');
