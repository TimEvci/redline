type Point = [number, number];
export type Variant = "default" | "dark" | "tinted";

export const controlPoints: Point[] = [
  [128, 748],
  [278, 726],
  [438, 672],
  [594, 592],
  [718, 506],
  [792, 432],
  [826, 350],
  [788, 274],
  [704, 272],
  [672, 344],
  [720, 418],
  [814, 434],
  [892, 398],
];

const catmullRom = (p0: Point, p1: Point, p2: Point, p3: Point, t: number): Point => {
  const t2 = t * t;
  const t3 = t2 * t;
  const f = (a: number, b: number, c: number, d: number) =>
    0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3);
  return [f(p0[0], p1[0], p2[0], p3[0]), f(p0[1], p1[1], p2[1], p3[1])];
};

const at = (points: Point[], i: number): Point => points[Math.max(0, Math.min(points.length - 1, i))] ?? [0, 0];

const centerline = (steps = 60): Point[] => {
  const out: Point[] = [];
  for (let i = 0; i < controlPoints.length - 1; i++) {
    for (let s = 0; s < steps; s++) {
      out.push(
        catmullRom(
          at(controlPoints, i - 1),
          at(controlPoints, i),
          at(controlPoints, i + 1),
          at(controlPoints, i + 2),
          s / steps,
        ),
      );
    }
  }
  out.push(at(controlPoints, controlPoints.length - 1));
  return out;
};

const width = (u: number) => {
  const ease = Math.min(1, u / 0.09, (1 - u) / 0.12);
  const body = 66 - 34 * u;
  return 3 + (body - 3) * Math.sin((ease * Math.PI) / 2);
};

export const strokePath = () => {
  const line = centerline();
  const left: Point[] = [];
  const right: Point[] = [];
  line.forEach(([x, y], i) => {
    const [ax, ay] = at(line, i - 1);
    const [bx, by] = at(line, i + 1);
    const len = Math.hypot(bx - ax, by - ay) || 1;
    const half = width(i / (line.length - 1)) / 2;
    const nx = (-(by - ay) / len) * half;
    const ny = ((bx - ax) / len) * half;
    left.push([x + nx, y + ny]);
    right.push([x - nx, y - ny]);
  });
  const fmt = ([x, y]: Point) => `${x.toFixed(1)} ${y.toFixed(1)}`;
  const [first, ...rest] = left;
  return `M${fmt(first ?? [0, 0])} ${[...rest, ...right.reverse()].map((p) => `L${fmt(p)}`).join(" ")} Z`;
};

export const iconSvg = (variant: Variant) => {
  const d = strokePath();
  const background =
    variant === "default"
      ? `<rect width="1024" height="1024" fill="url(#bg)"/><rect width="1024" height="1024" fill="url(#sheen)"/><path d="${d}" fill="#000" opacity="0.35" filter="url(#blur)" transform="translate(0 10)"/>`
      : "";
  const ink = variant === "tinted" ? "#FFFFFF" : "url(#ink)";
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024" role="img" aria-label="Redline">
<defs>
<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#2E3034"/><stop offset="1" stop-color="#141518"/></linearGradient>
<radialGradient id="sheen" cx="0.3" cy="0.05" r="0.9"><stop offset="0" stop-color="#FFFFFF" stop-opacity="0.08"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></radialGradient>
<linearGradient id="ink" x1="0" y1="1" x2="1" y2="0"><stop offset="0" stop-color="#E0352B"/><stop offset="1" stop-color="#FF5A43"/></linearGradient>
<filter id="blur" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="14"/></filter>
</defs>
${background}
<path d="${d}" fill="${ink}"/>
</svg>
`;
};
