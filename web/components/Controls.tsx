"use client";

interface Props {
  recognitionEnabled: boolean;
  onToggleRecognition: (v: boolean) => void;
  threshold: number;
  onThreshold: (v: number) => void;
  fps: number;
  faceCount: number;
  backend: string;
  devices: MediaDeviceInfo[];
  deviceId?: string;
  onDevice: (id: string) => void;
  onEnroll: () => void;
  onManage: () => void;
}

export default function Controls(p: Props) {
  return (
    <div className="mx-auto mt-4 flex max-w-3xl flex-wrap items-center gap-3 text-sm">
      <span className="rounded bg-slate-800 px-2 py-1 tabular-nums">FPS {p.fps.toFixed(0)}</span>
      <span className="rounded bg-slate-800 px-2 py-1 tabular-nums">Faces {p.faceCount}</span>
      <span className="rounded bg-slate-800 px-2 py-1">{p.backend}</span>
      <label className="flex items-center gap-2">
        <input
          type="checkbox"
          checked={p.recognitionEnabled}
          onChange={(e) => p.onToggleRecognition(e.target.checked)}
        />
        Recognition
      </label>
      {p.devices.length > 1 && (
        <select
          className="rounded bg-slate-800 px-2 py-1"
          value={p.deviceId}
          onChange={(e) => p.onDevice(e.target.value)}
        >
          {p.devices.map((d) => (
            <option key={d.deviceId} value={d.deviceId}>
              {d.label || "Camera"}
            </option>
          ))}
        </select>
      )}
      <label className="flex min-w-[200px] flex-1 items-center gap-2">
        Threshold {p.threshold.toFixed(2)}
        <input
          className="flex-1"
          type="range"
          min={0.2}
          max={1.5}
          step={0.01}
          value={p.threshold}
          onChange={(e) => p.onThreshold(parseFloat(e.target.value))}
        />
      </label>
      <button className="rounded bg-emerald-600 px-3 py-1 font-medium" onClick={p.onEnroll}>
        Enroll
      </button>
      <button className="rounded bg-slate-700 px-3 py-1" onClick={p.onManage}>
        Enrolled
      </button>
    </div>
  );
}
