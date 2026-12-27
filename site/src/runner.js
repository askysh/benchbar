// The Bench runner of the menu bar, drawn on a canvas: the same numbers as
// BenchRunnerArt.running in macos/BenchBar/Runners/BuiltInRunners.swift
// (a 24 by 18 point canvas, y up, eyes cut out as holes). Only the running
// gait is here; the front page shows a bench that is up.
const W = 24;
const H = 18;
const HIP_Y = 6.6;
const PIVOT = [9, 6.6];
const EYES = [[10.9, 12.6], [13.6, 12.6]];
export const FRAMES = 6;

const run = (i, n, offset) => {
  const phase = 2 * Math.PI * (i / n + offset);
  return [38 * Math.sin(phase), 55 * Math.max(0, Math.cos(phase))];
};
const bob = (i, n, amount) => amount * Math.abs(Math.sin((2 * Math.PI * i) / n));

function roundRect(g, x, y, w, h, r) {
  g.beginPath();
  g.roundRect(x, y, w, h, r);
  g.fill();
}

function line(g, points, width) {
  g.lineWidth = width;
  g.beginPath();
  g.moveTo(...points[0]);
  for (const p of points.slice(1)) g.lineTo(...p);
  g.stroke();
}

function leg(g, hip, thigh, shin, swing, knee) {
  const a = (swing * Math.PI) / 180;
  const k = [hip[0] + thigh * Math.sin(a), hip[1] - thigh * Math.cos(a)];
  const b = ((swing - knee) * Math.PI) / 180;
  const foot = [k[0] + shin * Math.sin(b), k[1] - shin * Math.cos(b)];
  line(g, [hip, k, foot], 1.5);
}

/** Draws frame `i` of the running bench in `color`, filling the canvas height. */
export function drawRunner(canvas, i, color) {
  const g = canvas.getContext('2d');
  const scale = canvas.height / H;
  g.setTransform(1, 0, 0, 1, 0, 0);
  g.clearRect(0, 0, canvas.width, canvas.height);
  // points, y up
  g.setTransform(scale, 0, 0, -scale, 0, canvas.height);
  g.fillStyle = color;
  g.strokeStyle = color;
  g.lineCap = 'round';
  g.lineJoin = 'round';

  g.save();
  g.translate(PIVOT[0] + 1, PIVOT[1] + bob(i, FRAMES, 0.9));
  g.rotate((-10 * Math.PI) / 180);
  g.translate(-PIVOT[0], -PIVOT[1]);
  const back = run(i, FRAMES, 0.5);
  const front = run(i, FRAMES, 0);
  leg(g, [7.2, HIP_Y], 3.1, 3.4, ...back);
  leg(g, [10.8, HIP_Y], 3.1, 3.4, ...front);
  roundRect(g, 2.2, 6.4, 13.6, 2.2, 0.8);
  roundRect(g, 3.4, 8.4, 1.5, 1.8, 0.3);
  roundRect(g, 13.1, 8.4, 1.5, 1.8, 0.3);
  roundRect(g, 2.6, 9.9, 12.8, 5.4, 1.6);
  g.globalCompositeOperation = 'destination-out';
  for (const [x, y] of EYES) {
    g.beginPath();
    g.arc(x, y, 0.8, 0, 2 * Math.PI);
    g.fill();
  }
  g.globalCompositeOperation = 'source-over';
  g.restore();

  // speed lines behind the bench
  const drift = (i % 3) * 0.6;
  line(g, [[0.4 + drift, 13], [1.6 + drift, 13]], 0.8);
  line(g, [[0.2 + drift, 10.4], [1.2 + drift, 10.4]], 0.8);
}

export const RUNNER_ASPECT = W / H;
