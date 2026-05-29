// Mirrors Swift FaceStore.Person / FaceStore.Match / DetectedFace.

export interface Person {
  id: string;
  name: string;
  embeddings: number[][];
}

export interface Match {
  name: string;
  distance: number;
}

export interface DetectedFace {
  /** [x, y, w, h] in source-video pixel space (unmirrored). */
  box: [number, number, number, number];
  name: string | null;
  distance: number | null;
  score: number;
  /** Face descriptor for this detection, if Human produced one this frame. */
  embedding?: number[];
}
