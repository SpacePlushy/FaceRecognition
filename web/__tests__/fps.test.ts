import { describe, it, expect } from "vitest";
import { FpsCounter } from "@/lib/fps";

describe("FpsCounter", () => {
  it("is 0 before two samples", () => {
    const f = new FpsCounter(30);
    expect(f.record(0)).toBe(0);
  });

  it("computes fps from a rolling window (ms input)", () => {
    const f = new FpsCounter(30);
    f.record(0);
    let fps = 0;
    // 30 frames spaced 1000/30 ms apart over ~1000ms => ~30 fps
    for (let i = 1; i <= 30; i++) fps = f.record(i * (1000 / 30));
    expect(fps).toBeGreaterThan(28);
    expect(fps).toBeLessThan(32);
  });

  it("never retains more than the window length", () => {
    const f = new FpsCounter(5);
    for (let i = 0; i < 100; i++) f.record(i * 10);
    expect((f as unknown as { timestamps: number[] }).timestamps.length).toBeLessThanOrEqual(5);
  });
});
