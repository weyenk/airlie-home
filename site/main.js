// HomePad website: reveals on scroll, the hero's tilt, the scroll-driven
// sections (faces, distance, day and night), counters and the dot field.
// Everything respects prefers-reduced-motion.

const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
const clamp = (value, low = 0, high = 1) => Math.min(high, Math.max(low, value));
const smooth = (t) => t * t * (3 - 2 * t);

// ---------- Reveal on scroll ----------

const revealObserver = new IntersectionObserver(
  (entries) => {
    for (const entry of entries) {
      if (!entry.isIntersecting) continue;
      entry.target.classList.add("is-visible");
      revealObserver.unobserve(entry.target);
      for (const counter of entry.target.querySelectorAll(".counter")) countUp(counter);
    }
  },
  { rootMargin: "0px 0px -12% 0px" }
);
document.querySelectorAll("[data-reveal]").forEach((element) => revealObserver.observe(element));

// ---------- Counters ----------

function countUp(element) {
  const target = Number(element.dataset.to);
  if (reduceMotion || !target) return;
  const start = performance.now();
  const duration = 1200;
  const step = (now) => {
    const t = clamp((now - start) / duration);
    element.textContent = Math.round(target * (1 - Math.pow(1 - t, 3)));
    if (t < 1) requestAnimationFrame(step);
  };
  element.textContent = "0";
  requestAnimationFrame(step);
}

// ---------- Scroll-driven sections ----------

/** How far a tall section has scrolled past its sticky stage, from 0 to 1. */
function progress(section) {
  const rect = section.getBoundingClientRect();
  const travel = rect.height - window.innerHeight;
  return travel > 0 ? clamp(-rect.top / travel) : 0;
}

const hero = document.querySelector(".hero");

const faces = document.querySelector('[data-scrolly="faces"]');
const faceShots = faces ? [...faces.querySelectorAll(".face-shot")] : [];
const faceCaptions = faces ? [...faces.querySelectorAll(".face-caption")] : [];
const faceDots = faces ? faces.querySelector(".face-dots") : null;
if (faceDots) {
  for (let index = 0; index < faceShots.length; index++) faceDots.append(document.createElement("span"));
}
let activeFace = -1;

const distance = document.querySelector('[data-scrolly="distance"]');
const distanceValue = distance ? distance.querySelector(".distance-value") : null;

const sky = document.querySelector('[data-scrolly="sky"]');

function updateFaces() {
  if (!faces) return;
  const p = progress(faces);
  const index = Math.min(faceShots.length - 1, Math.floor(p * faceShots.length));
  if (index === activeFace) return;
  activeFace = index;
  faceShots.forEach((shot, i) => shot.classList.toggle("is-active", i === index));
  faceCaptions.forEach((caption, i) => caption.classList.toggle("is-active", i === index));
  [...faceDots.children].forEach((dot, i) => dot.classList.toggle("is-active", i === index));
}

function updateDistance() {
  if (!distance) return;
  // Hold the far look for the first quarter, then walk up. The screens swap
  // over a short stretch in the middle, so the two never sit half on half.
  const p = progress(distance);
  const walk = smooth(clamp((p - 0.25) / 0.5));
  const swap = smooth(clamp((p - 0.42) / 0.16));
  distance.style.setProperty("--walk", walk.toFixed(3));
  distance.style.setProperty("--near", swap.toFixed(3));
  if (distanceValue) distanceValue.textContent = (3 - 2.4 * walk).toFixed(1);
}

function updateSky() {
  if (!sky) return;
  const p = progress(sky);
  // The sun sets on the right over the first half, and the moon rises on the
  // left over the second. Both keep to the sides, clear of the words.
  const sun = clamp(p / 0.55);
  const moon = clamp((p - 0.45) / 0.55);
  const at = (angle) => ({ x: 50 + 44 * Math.cos(angle), y: 100 - 62 * Math.sin(angle) });
  const sunAt = at(Math.PI * 0.25 * (1 - sun) - 0.15 * sun);
  const moonAt = at(Math.PI * (1 + 0.05 * (1 - moon)) - Math.PI * 0.25 * moon);
  const night = smooth(clamp((p - 0.3) / 0.4));
  sky.style.setProperty("--sun-x", `${sunAt.x}%`);
  sky.style.setProperty("--sun-y", `${sunAt.y}%`);
  sky.style.setProperty("--moon-x", `${moonAt.x}%`);
  sky.style.setProperty("--moon-y", `${moonAt.y}%`);
  sky.style.setProperty("--night", night.toFixed(3));
  sky.classList.toggle("is-night", night > 0.5);
}

function updateHero() {
  if (!hero || reduceMotion) return;
  const value = clamp(window.scrollY / (window.innerHeight * 0.6));
  hero.style.setProperty("--hero", value.toFixed(3));
}

let scheduled = false;
function onScroll() {
  if (scheduled) return;
  scheduled = true;
  requestAnimationFrame(() => {
    scheduled = false;
    updateHero();
    updateFaces();
    updateDistance();
    updateSky();
  });
}
window.addEventListener("scroll", onScroll, { passive: true });
window.addEventListener("resize", onScroll);
onScroll();

// ---------- Dot field ----------
// Infrared dots, as the Face ID camera projects them, lighting up where a
// head and shoulders stand in front of the iPad.

const canvas = document.querySelector("canvas.dots");
if (canvas) {
  const context = canvas.getContext("2d");
  let width = 0;
  let height = 0;
  let dots = [];
  let running = false;
  let frame = 0;

  const resize = () => {
    const ratio = Math.min(window.devicePixelRatio || 1, 2);
    width = canvas.clientWidth;
    height = canvas.clientHeight;
    canvas.width = Math.round(width * ratio);
    canvas.height = Math.round(height * ratio);
    context.setTransform(ratio, 0, 0, ratio, 0, 0);
    const spacing = width < 700 ? 13 : 16;
    dots = [];
    for (let y = spacing / 2, row = 0; y < height; y += spacing * 0.866, row++) {
      for (let x = (row % 2) * spacing / 2; x < width; x += spacing) dots.push([x, y, Math.random()]);
    }
    draw(performance.now());
  };

  // How close the silhouette is at a point: 0 far away, about 1 on the face.
  const silhouette = (x, y, time) => {
    const centerX = width / 2 + Math.sin(time / 2600) * width * 0.06;
    const headY = height * 0.66;
    const scale = Math.min(width, height);
    const headX = (x - centerX) / (scale * 0.19);
    const headDY = (y - headY) / (scale * 0.25);
    const head = Math.exp(-(headX * headX + headDY * headDY) * 1.6);
    const shoulderY = (y - height * 1.02) / (scale * 0.2);
    const shoulderX = (x - centerX) / (scale * 0.42);
    const shoulders = Math.exp(-(shoulderX * shoulderX * 1.4 + shoulderY * shoulderY));
    return Math.max(head, shoulders * 0.85);
  };

  const draw = (time) => {
    context.clearRect(0, 0, width, height);
    for (const [x, y, seed] of dots) {
      const depth = silhouette(x, y, time);
      const twinkle = 0.5 + 0.5 * Math.sin(time / 700 + seed * 40);
      const alpha = 0.07 + 0.14 * twinkle + 0.9 * depth;
      const radius = 0.8 + 1.8 * depth;
      context.fillStyle = `rgba(${Math.round(150 + 105 * depth)}, ${Math.round(70 + 20 * depth)}, ${Math.round(255 - 60 * depth)}, ${alpha.toFixed(3)})`;
      context.beginPath();
      context.arc(x, y - depth * 6, radius, 0, Math.PI * 2);
      context.fill();
    }
  };

  const loop = (time) => {
    if (!running) return;
    draw(time);
    frame = requestAnimationFrame(loop);
  };

  new IntersectionObserver((entries) => {
    const visible = entries.some((entry) => entry.isIntersecting);
    if (visible && !running && !reduceMotion) {
      running = true;
      frame = requestAnimationFrame(loop);
    } else if (!visible && running) {
      running = false;
      cancelAnimationFrame(frame);
    }
  }).observe(canvas);

  window.addEventListener("resize", resize);
  resize();
}
