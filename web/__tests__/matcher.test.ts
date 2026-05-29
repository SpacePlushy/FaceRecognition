import { describe, it, expect } from "vitest";
import { euclideanDistance, match } from "@/lib/matcher";
import type { Person } from "@/lib/types";

describe("euclideanDistance", () => {
  it("computes L2 distance", () => {
    expect(euclideanDistance([0, 0], [3, 4])).toBeCloseTo(5);
  });
  it("is zero for identical vectors", () => {
    expect(euclideanDistance([1, 2, 3], [1, 2, 3])).toBe(0);
  });
  it("returns MAX_VALUE on length mismatch", () => {
    expect(euclideanDistance([1, 2], [1, 2, 3])).toBe(Number.MAX_VALUE);
  });
  it("returns MAX_VALUE on empty", () => {
    expect(euclideanDistance([], [])).toBe(Number.MAX_VALUE);
  });
});

describe("match", () => {
  const people: Person[] = [
    { id: "1", name: "Frank", embeddings: [[0, 0], [10, 10]] },
    { id: "2", name: "Dana", embeddings: [[5, 5]] },
  ];

  it("returns nearest within threshold", () => {
    const m = match([0.1, 0.1], people, 1.0);
    expect(m?.name).toBe("Frank");
    expect(m?.distance).toBeLessThan(1.0);
  });

  it("takes min distance across a person's samples", () => {
    const m = match([9.9, 9.9], people, 1.0);
    expect(m?.name).toBe("Frank"); // 2nd sample [10,10] is closest
  });

  it("returns null when nearest exceeds threshold", () => {
    expect(match([100, 100], people, 1.0)).toBeNull();
  });

  it("accepts distance exactly equal to threshold", () => {
    // nearest is Dana at distance 0 vs [5,5]; threshold 0 should still accept
    expect(match([5, 5], people, 0)?.name).toBe("Dana");
  });

  it("returns null for empty store", () => {
    expect(match([1, 2], [], 1.0)).toBeNull();
  });
});
