"use client";

import {
  forwardRef,
  useCallback,
  useEffect,
  useImperativeHandle,
  useRef,
  useState,
} from "react";
import { getHuman, currentBackend } from "@/lib/human";
import { match } from "@/lib/matcher";
import { FpsCounter } from "@/lib/fps";
import { listPeople } from "@/lib/api";
import type { DetectedFace, Person } from "@/lib/types";

export interface CameraHandle {
  /** Embedding of the largest current face, or null if none usable this frame. */
  captureEmbedding: () => number[] | null;
  refreshPeople: () => Promise<void>;
}

interface Props {
  recognitionEnabled: boolean;
  threshold: number;
  deviceId?: string;
  onStats: (fps: number, faceCount: number) => void;
  onReady: (backend: string) => void;
  onError: (msg: string) => void;
}

// rVFC isn't in every TS DOM lib version; declare the shape we use.
type RVFCVideo = HTMLVideoElement & {
  requestVideoFrameCallback?: (cb: (now: number, meta: unknown) => void) => number;
  cancelVideoFrameCallback?: (handle: number) => void;
};

const CameraView = forwardRef<CameraHandle, Props>(function CameraView(
  { recognitionEnabled, threshold, deviceId, onStats, onReady, onError },
  ref,
) {
  const videoRef = useRef<HTMLVideoElement>(null);
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const containerRef = useRef<HTMLDivElement>(null);

  const peopleRef = useRef<Person[]>([]);
  const lastFacesRef = useRef<DetectedFace[]>([]);
  const busyRef = useRef(false);
  const runningRef = useRef(true);
  const fpsRef = useRef(new FpsCounter(30));

  // Keep latest props in refs so the long-lived loop reads current values.
  const recogRef = useRef(recognitionEnabled);
  const threshRef = useRef(threshold);
  useEffect(() => {
    recogRef.current = recognitionEnabled;
  }, [recognitionEnabled]);
  useEffect(() => {
    threshRef.current = threshold;
  }, [threshold]);

  const [loadingMsg, setLoadingMsg] = useState("Requesting camera…");

  const refreshPeople = useCallback(async () => {
    try {
      peopleRef.current = await listPeople();
    } catch (e) {
      onError(`Could not load enrolled faces: ${(e as Error).message}`);
    }
  }, [onError]);

  useImperativeHandle(
    ref,
    () => ({
      refreshPeople,
      captureEmbedding: () => {
        const faces = lastFacesRef.current;
        if (faces.length === 0) return null;
        const largest = [...faces].sort(
          (a, b) => b.box[2] * b.box[3] - a.box[2] * a.box[3],
        )[0];
        return largest.embedding ?? null;
      },
    }),
    [refreshPeople],
  );

  useEffect(() => {
    let stream: MediaStream | null = null;
    let handle = 0;
    runningRef.current = true;
    // Capture the element now so the cleanup closure doesn't read a possibly-changed ref.
    const videoEl = videoRef.current;

    function draw(faces: DetectedFace[]) {
      const v = videoRef.current,
        c = canvasRef.current,
        cont = containerRef.current;
      if (!v || !c || !cont) return;
      const vw = v.videoWidth,
        vh = v.videoHeight;
      if (!vw || !vh) return;
      cont.style.aspectRatio = `${vw} / ${vh}`;
      const dpr = window.devicePixelRatio || 1;
      const dispW = c.clientWidth,
        dispH = c.clientHeight;
      if (c.width !== Math.round(dispW * dpr) || c.height !== Math.round(dispH * dpr)) {
        c.width = Math.round(dispW * dpr);
        c.height = Math.round(dispH * dpr);
      }
      const ctx = c.getContext("2d");
      if (!ctx) return;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, dispW, dispH);
      const sx = dispW / vw,
        sy = dispH / vh; // uniform since container aspect matches the video
      ctx.lineWidth = 2;
      ctx.font = "16px ui-sans-serif, system-ui, sans-serif";
      ctx.textBaseline = "bottom";
      for (const f of faces) {
        const [x, y, w, h] = f.box;
        const dx = dispW - (x + w) * sx; // mirror horizontally (video is CSS-mirrored)
        const dy = y * sy,
          dw = w * sx,
          dh = h * sy;
        const known = !!f.name && f.name !== "Unknown";
        const color = known ? "#34d399" : f.name === "Unknown" ? "#fb923c" : "#60a5fa";
        ctx.strokeStyle = color;
        ctx.strokeRect(dx, dy, dw, dh);
        if (f.name) {
          const label = f.distance != null ? `${f.name}  d=${f.distance.toFixed(2)}` : f.name;
          ctx.fillStyle = color;
          const tw = ctx.measureText(label).width + 8;
          ctx.fillRect(dx, dy - 20, tw, 20);
          ctx.fillStyle = "#0b0f17";
          ctx.fillText(label, dx + 4, dy - 3);
        }
      }
    }

    async function start() {
      const video = videoRef.current;
      if (!video) return;
      try {
        stream = await navigator.mediaDevices.getUserMedia({
          video: deviceId
            ? { deviceId: { exact: deviceId }, width: { ideal: 1280 }, height: { ideal: 720 } }
            : { facingMode: "user", width: { ideal: 1280 }, height: { ideal: 720 } },
          audio: false,
        });
      } catch (e) {
        onError(`Camera unavailable: ${(e as Error).message}`);
        return;
      }
      video.srcObject = stream;
      await video.play().catch(() => {});

      setLoadingMsg("Loading face models…");
      let human;
      try {
        human = await getHuman();
      } catch (e) {
        onError(`Model load failed: ${(e as Error).message}`);
        return;
      }
      onReady(currentBackend());
      setLoadingMsg("");

      await refreshPeople();

      const tick = async () => {
        if (!runningRef.current) return;
        const v = videoRef.current;
        if (v && v.readyState >= 2 && !busyRef.current) {
          busyRef.current = true;
          try {
            const result = await human.detect(v);
            const faces: DetectedFace[] = (result.face ?? []).map((f) => {
              const box = (f.box as [number, number, number, number]) ?? [0, 0, 0, 0];
              const embedding = f.embedding;
              let name: string | null = null;
              let distance: number | null = null;
              if (recogRef.current && embedding) {
                const m = match(embedding, peopleRef.current, threshRef.current);
                if (m) {
                  name = m.name;
                  distance = m.distance;
                } else {
                  name = "Unknown";
                }
              }
              return { box, name, distance, score: f.faceScore ?? f.score ?? 0, embedding };
            });
            lastFacesRef.current = faces;
            draw(faces);
            const fps = fpsRef.current.record(performance.now());
            onStats(fps, faces.length);
          } catch {
            /* drop this frame */
          } finally {
            busyRef.current = false;
          }
        }
        scheduleNext();
      };

      const scheduleNext = () => {
        const v = videoRef.current as RVFCVideo | null;
        if (!v || !runningRef.current) return;
        if (typeof v.requestVideoFrameCallback === "function") {
          handle = v.requestVideoFrameCallback(() => void tick());
        } else {
          handle = requestAnimationFrame(() => void tick());
        }
      };
      scheduleNext();
    }

    void start();

    const onVis = () => {
      if (document.visibilityState === "visible") void refreshPeople();
    };
    document.addEventListener("visibilitychange", onVis);

    return () => {
      runningRef.current = false;
      document.removeEventListener("visibilitychange", onVis);
      const v = videoEl as RVFCVideo | null;
      if (v && typeof v.cancelVideoFrameCallback === "function" && handle) {
        v.cancelVideoFrameCallback(handle);
      } else if (handle) {
        cancelAnimationFrame(handle);
      }
      stream?.getTracks().forEach((t) => t.stop());
      if (v) v.srcObject = null;
    };
  }, [deviceId, onError, onReady, onStats, refreshPeople]);

  return (
    <div
      ref={containerRef}
      className="relative mx-auto w-full max-w-3xl overflow-hidden rounded-xl bg-black"
      style={{ aspectRatio: "16 / 9" }}
    >
      <video
        ref={videoRef}
        playsInline
        muted
        autoPlay
        className="absolute inset-0 h-full w-full object-cover [transform:scaleX(-1)]"
      />
      <canvas ref={canvasRef} className="absolute inset-0 h-full w-full" />
      {loadingMsg && (
        <div className="absolute inset-0 flex items-center justify-center bg-black/60 text-sm text-white">
          {loadingMsg}
        </div>
      )}
    </div>
  );
});

export default CameraView;
