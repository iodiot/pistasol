// Renders the chosen app icon (dial, Eixample octagon, T5) as a full-bleed 1024 SVG.
import { writeFileSync } from "node:fs";
const C = { terra: "#E7A47C", terraDeep: "#C9805A", cream: "#F3E4CB", paper: "#FFFAF0", gold: "#FFC53D", ink: "#2B2D5C", court: "#3F8FC4" };
const P = (a, r) => [512 + Math.sin(a) * r, 512 - Math.cos(a) * r];
const oct = r => [...Array(8)].map((_, i) => P((i * 45 + 22.5) * Math.PI / 180, r).join(",")).join(" ");
function court(cx, cy, w, h, rot, fill, line, lw) {
  const x = cx - w / 2, y = cy - h / 2, s = w * 0.3475;
  return `<g transform="rotate(${rot} ${cx} ${cy})">
  <rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${lw * 1.5}" fill="${fill}" stroke="${line}" stroke-width="${lw}"/>
  <line x1="${cx}" y1="${y - lw}" x2="${cx}" y2="${y + h + lw}" stroke="${line}" stroke-width="${lw * 1.4}"/>
  <line x1="${cx - s}" y1="${y}" x2="${cx - s}" y2="${y + h}" stroke="${line}" stroke-width="${lw * 0.8}"/>
  <line x1="${cx + s}" y1="${y}" x2="${cx + s}" y2="${y + h}" stroke="${line}" stroke-width="${lw * 0.8}"/>
  <line x1="${cx - s}" y1="${cy}" x2="${cx + s}" y2="${cy}" stroke="${line}" stroke-width="${lw * 0.8}"/></g>`;
}
const r = 350;
const ticks = Array.from({ length: 12 }, (_, i) => {
  const a = i * 30 * Math.PI / 180, big = i % 3 === 0;
  const [x1, y1] = P(a, r), [x2, y2] = P(a, big ? 290 : 315);
  return `<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="${C.ink}" stroke-width="${big ? 22 : 12}" stroke-linecap="round" opacity=".9"/>`;
}).join("");
const [ax, ay] = P(-1.2, r), [bx, by] = P(1.05, r);
const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<rect width="1024" height="1024" fill="${C.terra}"/>
<polygon points="${oct(410)}" fill="${C.cream}"/>
<polygon points="${oct(r + 22)}" fill="none" stroke="${C.ink}" stroke-width="14" stroke-linejoin="round" opacity=".25"/>
${ticks}
<path d="M ${ax} ${ay} A ${r} ${r} 0 0 1 ${bx} ${by}" fill="none" stroke="${C.terraDeep}" stroke-width="30" stroke-linecap="round"/>
<circle cx="${bx}" cy="${by}" r="78" fill="${C.gold}" stroke="${C.ink}" stroke-width="20"/>
${court(512, 540, 330, 165, -30, C.court, C.paper, 10)}
</svg>`;
writeFileSync("app-icon.svg", svg);
