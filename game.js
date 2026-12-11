'use strict';

const SHOTS = 5;
// Difficulty: lower numbers are easier.
const AIM_SPEED = 1.7;      // how fast the target moves
const SPEED_UP = 0.2;       // extra speed after each goal
const SAVE_MIDDLE = 0.9;    // chance of a save if you shoot straight down the middle
const SAVE_CORNER = 0.2;    // chance of a save if you shoot right into a corner

const GOAL = { half: 3.5, height: 3, z: 10 };
const BALL_START = { x: 0, y: 0.38, z: 0 };

const canvas = document.getElementById('game');
const ui = Object.fromEntries(
  ['stars', 'message', 'hint', 'over', 'verdict', 'score', 'again'].map((id) => [id, document.getElementById(id)])
);

if (!window.BABYLON) {
  ui.hint.textContent = 'Connect to the internet and try again';
  throw new Error('Babylon.js did not load');
}

const B = BABYLON;
const engine = new B.Engine(canvas, true, { adaptToDeviceRatio: true });
const scene = new B.Scene(engine);
scene.clearColor = B.Color4.FromHexString('#4cb7f5ff');

const camera = new B.FreeCamera('camera', new B.Vector3(0, 3.4, -6.5), scene);
camera.setTarget(new B.Vector3(0, 0.9, 7));

const sky = new B.HemisphericLight('sky', new B.Vector3(0, 1, 0), scene);
sky.intensity = 0.75;
sky.groundColor = new B.Color3(0.35, 0.4, 0.35);
const sun = new B.DirectionalLight('sun', new B.Vector3(-0.4, -1, 0.6), scene);
sun.intensity = 0.55;

const materials = {};
function paint(hex) {
  if (!materials[hex]) {
    const m = new B.StandardMaterial(hex, scene);
    m.diffuseColor = B.Color3.FromHexString(hex);
    m.specularColor = B.Color3.Black();
    materials[hex] = m;
  }
  return materials[hex];
}

function place(mesh, x, y, z, hex, parent) {
  mesh.position.set(x, y, z);
  if (hex) mesh.material = paint(hex);
  if (parent) mesh.parent = parent;
  return mesh;
}
const box = (w, h, d, x, y, z, hex) =>
  place(B.MeshBuilder.CreateBox('box', { width: w, height: h, depth: d }, scene), x, y, z, hex);
const sphere = (size, x, y, z, hex, parent) =>
  place(B.MeshBuilder.CreateSphere('sphere', { diameter: size, segments: 16 }, scene), x, y, z, hex, parent);
function limb(from, to, radius, hex, parent) {
  const mesh = B.MeshBuilder.CreateCapsule('limb', {
    radius,
    height: B.Vector3.Distance(from, to) + radius * 2,
  }, scene);
  const dir = to.subtract(from).normalize();
  mesh.rotationQuaternion = B.Quaternion.FromUnitVectorsToRef(B.Vector3.Up(), dir, new B.Quaternion());
  const mid = from.add(to).scale(0.5);
  return place(mesh, mid.x, mid.y, mid.z, hex, parent);
}

// --- Pitch ---
for (let i = 0; i < 16; i++) box(60, 0.1, 3, 0, -0.05, -15 + i * 3, i % 2 ? '#37b24d' : '#2f9e44');
box(60, 0.02, 0.12, 0, 0.01, GOAL.z, '#ffffff');
place(B.MeshBuilder.CreateDisc('spot', { radius: 0.18 }, scene), 0, 0.02, 0, '#ffffff').rotation.x = Math.PI / 2;

// --- Goal and net ---
function post(from, to) { limb(from, to, 0.11, '#ffffff'); }
const { half, height, z } = GOAL;
post(new B.Vector3(-half, 0, z), new B.Vector3(-half, height, z));
post(new B.Vector3(half, 0, z), new B.Vector3(half, height, z));
post(new B.Vector3(-half, height, z), new B.Vector3(half, height, z));

const net = [];
const back = z + 1.4;
for (let x = -half; x <= half + 0.01; x += 0.35) {
  net.push([new B.Vector3(x, 0, back), new B.Vector3(x, height, back), new B.Vector3(x, height, z)]);
}
for (let y = 0; y <= height + 0.01; y += 0.3) {
  net.push([new B.Vector3(-half, y, z), new B.Vector3(-half, y, back), new B.Vector3(half, y, back), new B.Vector3(half, y, z)]);
}
const netMesh = B.MeshBuilder.CreateLineSystem('net', { lines: net }, scene);
netMesh.color = B.Color3.White();
netMesh.alpha = 0.55;

// --- Crowd ---
const shirts = ['#ffd43b', '#ff8787', '#74c0fc', '#f8f9fa', '#b197fc'];
const fans = [];
const heads = shirts.map((hex) => {
  const head = sphere(0.7, 0, -10, 0, hex);
  head.isVisible = false;
  return head;
});
for (let row = 0; row < 6; row++) {
  box(40, 0.75, 1, 0, 0.35 + row * 0.7, 15 + row, '#34495e');
  for (let col = 0; col < 44; col++) {
    const fan = heads[(col * 3 + row) % heads.length].createInstance('fan');
    fan.position.set(-19 + col * 0.9 + (row % 2) * 0.45, 1.05 + row * 0.7, 15 + row);
    fans.push({ mesh: fan, y: fan.position.y, offset: col + row });
  }
}

// --- Keeper ---
const keeper = new B.TransformNode('keeper', scene);
const v = (x, y) => new B.Vector3(x, y, 0);
limb(v(-0.22, -0.3), v(-0.35, -1.05), 0.16, '#212529', keeper);
limb(v(0.22, -0.3), v(0.35, -1.05), 0.16, '#212529', keeper);
limb(v(0, -0.2), v(0, 0.35), 0.38, '#ff922b', keeper);
limb(v(-0.3, 0.3), v(-0.85, 0.75), 0.13, '#ff922b', keeper);
limb(v(0.3, 0.3), v(0.85, 0.75), 0.13, '#ff922b', keeper);
sphere(0.34, -0.92, 0.82, 0, '#ffffff', keeper);
sphere(0.34, 0.92, 0.82, 0, '#ffffff', keeper);
sphere(0.62, 0, 0.98, 0, '#f1c27d', keeper);
sphere(0.6, 0, 1.12, 0.06, '#5c3d2e', keeper);
sphere(0.09, -0.12, 1.0, -0.3, '#212529', keeper);
sphere(0.09, 0.12, 1.0, -0.3, '#212529', keeper);
limb(new B.Vector3(-0.09, 0.82, -0.3), new B.Vector3(0.09, 0.82, -0.3), 0.025, '#212529', keeper);
const KEEPER_HOME = { x: 0, y: 1.2, z: GOAL.z - 0.3 };

// --- Ball ---
const ball = sphere(0.76, 0, 0, 0);
const skin = new B.DynamicTexture('skin', { width: 512, height: 256 }, scene);
const pen = skin.getContext();
pen.fillStyle = '#ffffff';
pen.fillRect(0, 0, 512, 256);
pen.fillStyle = '#212529';
for (const [row, y] of [45, 128, 211].entries()) {
  for (let i = 0; i < 5; i++) {
    pen.beginPath();
    pen.ellipse(i * 102.4 + (row % 2) * 51 + 26, y, 24, 22, 0, 0, Math.PI * 2);
    pen.fill();
  }
}
skin.update();
const leather = new B.StandardMaterial('leather', scene);
leather.diffuseTexture = skin;
leather.emissiveColor = new B.Color3(0.2, 0.2, 0.2);
leather.specularColor = B.Color3.Black();
ball.material = leather;

// --- Aiming target ---
const aim = new B.TransformNode('aim', scene);
const ringPaint = new B.StandardMaterial('ringPaint', scene);
ringPaint.emissiveColor = B.Color3.FromHexString('#ffe033');
ringPaint.disableLighting = true;
const ring = B.MeshBuilder.CreateTorus('ring', { diameter: 0.8, thickness: 0.13, tessellation: 40 }, scene);
ring.rotation.x = Math.PI / 2;
const dot = B.MeshBuilder.CreateSphere('dot', { diameter: 0.2 }, scene);
for (const part of [ring, dot]) {
  part.material = ringPaint;
  part.parent = aim;
  part.renderingGroupId = 1; // always drawn in front of the keeper
}

// Goes steadily from -1 to 1 and back again.
const zigzag = (p) => Math.asin(Math.sin(p)) * 2 / Math.PI;

// --- Game state ---
let state, results, shot, timer, savesInARow, sweep;
const confetti = [];
const clamp = (n, lo, hi) => Math.max(lo, Math.min(hi, n));
const lerp = (a, b, t) => a + (b - a) * t;

function newGame() {
  results = [];
  savesInARow = 0;
  ui.over.hidden = true;
  nextShot();
}

function nextShot() {
  state = 'aim';
  timer = 0;
  shot = null;
  sweep = { x: Math.random() * 6, y: Math.random() * 6 }; // start somewhere new each time
  aim.setEnabled(true);
  moveAim();
  ball.position.set(BALL_START.x, BALL_START.y, BALL_START.z);
  ball.rotation.set(0, 0, 0);
  keeper.position.set(KEEPER_HOME.x, KEEPER_HOME.y, KEEPER_HOME.z);
  keeper.rotation.z = 0;
  ui.message.textContent = '';
  ui.hint.textContent = '👆 Tap to shoot!';
  showStars();
}

function showStars() {
  ui.stars.innerHTML = Array.from({ length: SHOTS }, (_, i) =>
    `<span>${results[i] === 'goal' ? '⭐' : results[i] ? '❌' : '⚪'}</span>`).join('');
}

function moveAim() {
  const goals = results.filter((r) => r === 'goal').length;
  const speed = AIM_SPEED + goals * SPEED_UP;
  // The target strays a little past the posts and bar, so it is possible to miss.
  aim.position.set(
    zigzag(sweep.x + timer * speed) * (GOAL.half + 0.4),
    1.75 + zigzag(sweep.y + timer * speed * 1.37) * 1.45,
    GOAL.z - 0.7
  );
  // Point the target at the spot on the goal line that the camera sees behind it.
  const depth = (GOAL.z - camera.position.z) / (aim.position.z - camera.position.z);
  return {
    x: camera.position.x + (aim.position.x - camera.position.x) * depth,
    y: camera.position.y + (aim.position.y - camera.position.y) * depth,
  };
}

// x and y are where the ball is heading, on the face of the goal.
function shoot(x, y) {
  const wide = Math.abs(x) > GOAL.half || y > GOAL.height;
  const target = wide
    ? { x: clamp(x * 1.1, -6, 6), y: clamp(y + 0.2, 0.4, 6), z: GOAL.z + 1 }
    : { x, y: Math.max(y, 0.4), z: GOAL.z };

  // The closer to a corner, the harder it is to save.
  const side = Math.min(Math.abs(x) / GOAL.half, 1);
  const high = clamp((y - 1) / (GOAL.height - 1), 0, 1);
  const corner = clamp(side * 0.85 + high * 0.35, 0, 1);
  // Never three saves in a row, so nobody gets too fed up.
  const saved = !wide && savesInARow < 2 && Math.random() < lerp(SAVE_MIDDLE, SAVE_CORNER, corner);
  savesInARow = saved ? savesInARow + 1 : 0;

  let dive;
  if (saved) {
    target.z = KEEPER_HOME.z - 0.5;
    dive = { x: target.x * 0.8, y: clamp(target.y, 0.9, 2.2) };
  } else {
    // A central shot sneaks past as the keeper dives away; otherwise they go the wrong way.
    const away = target.x < 0 ? 1 : -1;
    dive = { x: away * (1.8 + Math.random() * 0.8), y: 0.9 + Math.random() * 0.8 };
  }

  shot = { target, dive, from: { x: keeper.position.x }, outcome: wide ? 'miss' : saved ? 'save' : 'goal' };
  state = 'flying';
  timer = 0;
  aim.setEnabled(false);
  ui.hint.textContent = '';
  sound('kick');
}

// Shoot at wherever the target is right now.
function kick() {
  if (state !== 'aim' || timer < 0.35) return; // ignore accidental double taps
  const { x, y } = moveAim();
  shoot(x, y);
}

function finishShot() {
  state = 'result';
  timer = 0;
  results.push(shot.outcome);
  showStars();
  ui.message.textContent = { goal: 'GOAL!', save: 'Saved!', miss: 'So close!' }[shot.outcome];
  ui.message.className = shot.outcome;
  sound(shot.outcome);
  if (shot.outcome === 'goal') burst(80);
}

function gameOver() {
  state = 'over';
  timer = 0;
  const goals = results.filter((r) => r === 'goal').length;
  ui.verdict.textContent = goals === SHOTS ? 'SUPERSTAR!' : goals >= 3 ? 'Brilliant!' : 'Great try!';
  ui.score.textContent = `You scored ${goals} ${'⭐'.repeat(goals)}`;
  ui.message.textContent = '';
  ui.hint.textContent = '';
  ui.over.hidden = false;
  sound('goal');
}

function burst(n) {
  for (let i = 0; i < n; i++) {
    const bit = box(0.2, 0.12, 0.02, 0, 2.2, GOAL.z - 1.5, ['#ffd43b', '#ff6b6b', '#4dabf7', '#ffffff', '#cc5de8'][i % 5]);
    confetti.push({
      mesh: bit,
      vx: (Math.random() - 0.5) * 8,
      vy: Math.random() * 7 + 1,
      vz: (Math.random() - 0.7) * 4,
      life: 2,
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
function proceed() {
  if (state === 'result' && timer > 0.7) {
    if (results.length >= SHOTS) gameOver();
    else nextShot();
  } else if (state === 'over' && timer > 1) {
    newGame();
  }
}

canvas.addEventListener('pointerdown', () => (state === 'aim' ? kick() : proceed()));

addEventListener('keydown', (e) => {
  if (e.repeat || (e.key !== ' ' && e.key !== 'Enter')) return;
  if (state === 'aim') kick();
  else proceed();
});

// --- Update ---
function update(dt) {
  timer += dt;
  if (state === 'aim') {
    keeper.position.x = Math.sin(timer * 2) * 0.8;
    moveAim();
  } else if (state === 'flying') {
    const t = Math.min(timer / 0.75, 1);
    ball.position.set(
      lerp(BALL_START.x, shot.target.x, t),
      lerp(BALL_START.y, shot.target.y, t) + Math.sin(t * Math.PI) * 0.7,
      lerp(BALL_START.z, shot.target.z, t)
    );
    ball.rotation.x = t * 12;
    const k = Math.min(timer / 0.6, 1);
    keeper.position.x = lerp(shot.from.x, shot.dive.x, k);
    keeper.position.y = lerp(KEEPER_HOME.y, shot.dive.y, k);
    // Negative z rotation leans the keeper towards +x.
    keeper.rotation.z = -clamp(shot.dive.x / 2, -1, 1) * 1.1 * k;
    if (t === 1) finishShot();
  } else if (state === 'result') {
    // The ball drops to the ground (or bounces back off the keeper).
    ball.position.y = Math.max(0.38, ball.position.y - timer * 6 * dt);
    if (shot.outcome === 'save' && timer < 0.6) ball.position.z -= 4 * dt;
  }

  const cheering = state === 'result' && shot.outcome === 'goal';
  for (const fan of fans) {
    fan.mesh.position.y = fan.y + (cheering ? Math.abs(Math.sin(timer * 10 + fan.offset)) * 0.35 : 0);
  }

  for (let i = confetti.length - 1; i >= 0; i--) {
    const c = confetti[i];
    c.mesh.position.x += c.vx * dt;
    c.mesh.position.y += c.vy * dt;
    c.mesh.position.z += c.vz * dt;
    c.mesh.rotation.x += 7 * dt;
    c.mesh.rotation.z += 5 * dt;
    c.vy -= 9 * dt;
    c.life -= dt;
    if (c.life <= 0) {
      c.mesh.dispose();
      confetti.splice(i, 1);
    }
  }
}

// Keep the whole goal on screen whether the device is upright or sideways.
function resize() {
  engine.resize();
  const aspect = canvas.clientWidth / canvas.clientHeight;
  const upright = aspect < 1;
  camera.fovMode = upright ? B.Camera.FOVMODE_HORIZONTAL_FIXED : B.Camera.FOVMODE_VERTICAL_FIXED;
  camera.fov = upright ? 0.55 : 0.65;
}
addEventListener('resize', resize);

resize();
newGame();
engine.runRenderLoop(() => {
  update(Math.min(engine.getDeltaTime() / 1000, 0.05));
  scene.render();
});

if ('serviceWorker' in navigator) navigator.serviceWorker.register('sw.js');
