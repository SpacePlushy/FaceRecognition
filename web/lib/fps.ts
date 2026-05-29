/**
 * Rolling-window FPS, mirrors VisionPipeline.recordFrameAndComputeFPS.
 * record() takes a timestamp in milliseconds (e.g. performance.now()) and
 * returns frames-per-second computed over the most recent `window` timestamps.
 */
export class FpsCounter {
  private timestamps: number[] = [];

  constructor(private readonly window = 30) {}

  record(tMs: number): number {
    this.timestamps.push(tMs);
    if (this.timestamps.length > this.window) {
      this.timestamps.splice(0, this.timestamps.length - this.window);
    }
    if (this.timestamps.length < 2) return 0;
    const spanSec = (tMs - this.timestamps[0]) / 1000;
    return spanSec > 0 ? (this.timestamps.length - 1) / spanSec : 0;
  }
}
