import type { Mark, SpeechSegment, Stroke } from "./types.ts";

const WINDOW_MS = 3000;

type Candidate = { index: number; count: number; distance: number };

export const attachSpeech = (
  marks: Mark[],
  strokes: Stroke[],
  speech: SpeechSegment[],
): { marks: Mark[]; unplacedSpeech: string[] } => {
  const strokeTime = new Map<string, number>();
  for (const s of strokes) {
    const t = s.createdAt === undefined ? Number.NaN : Date.parse(s.createdAt);
    if (Number.isFinite(t)) strokeTime.set(s.id, t);
  }
  const times = marks.map((m) => m.strokeIds.flatMap((id) => strokeTime.get(id) ?? []));
  const spoken: string[][] = marks.map(() => []);
  const unplacedSpeech: string[] = [];

  const ordered = [...speech].sort((a, b) => Date.parse(a.start) - Date.parse(b.start));
  for (const seg of ordered) {
    const start = Date.parse(seg.start);
    const end = Date.parse(seg.end);
    const mid = (start + end) / 2;
    const candidates = times.flatMap((ts, index): Candidate[] => {
      const inWindow = ts.filter((t) => t >= start - WINDOW_MS && t <= end + WINDOW_MS);
      if (inWindow.length === 0) return [];
      return [{ index, count: inWindow.length, distance: Math.min(...inWindow.map((t) => Math.abs(t - mid))) }];
    });
    const best = candidates.sort((a, b) => b.count - a.count || a.distance - b.distance || a.index - b.index)[0];
    if (best) spoken[best.index]?.push(seg.text);
    else unplacedSpeech.push(seg.text);
  }

  return { marks: marks.map((m, i) => ({ ...m, speech: spoken[i] ?? [] })), unplacedSpeech };
};
