import type { Person, Match } from "./types";

/** Port of FaceStore.euclideanDistance (Swift): L2 distance, guarded on length. */
export function euclideanDistance(a: number[], b: number[]): number {
  if (a.length === 0 || a.length !== b.length) return Number.MAX_VALUE;
  let sum = 0;
  for (let i = 0; i < a.length; i++) {
    const d = a[i] - b[i];
    sum += d * d;
  }
  return Math.sqrt(sum);
}

/**
 * Port of FaceStore.match: nearest distance across ALL stored samples of ALL
 * people; accept the best only if its distance is <= threshold, else null.
 */
export function match(
  embedding: number[],
  people: Person[],
  threshold: number,
): Match | null {
  let best: Match | null = null;
  for (const person of people) {
    for (const stored of person.embeddings) {
      const d = euclideanDistance(embedding, stored);
      if (d < (best?.distance ?? Number.MAX_VALUE)) {
        best = { name: person.name, distance: d };
      }
    }
  }
  if (!best || best.distance > threshold) return null;
  return best;
}
