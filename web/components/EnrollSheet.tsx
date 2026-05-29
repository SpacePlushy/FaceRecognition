"use client";

import { useEffect, useRef, useState } from "react";
import { enrollPerson } from "@/lib/api";

interface Props {
  capture: () => number[] | null;
  onClose: () => void;
  onEnrolled: () => Promise<void>;
}

const SAMPLES = 5;

export default function EnrollSheet({ capture, onClose, onEnrolled }: Props) {
  const [samples, setSamples] = useState<number[][]>([]);
  const [name, setName] = useState("");
  const [consent, setConsent] = useState(false);
  const [saving, setSaving] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const timer = useRef<number | null>(null);

  // Capture a sample roughly every 600ms until we have SAMPLES usable ones.
  useEffect(() => {
    timer.current = window.setInterval(() => {
      setSamples((prev) => {
        if (prev.length >= SAMPLES) return prev;
        const e = capture();
        return e ? [...prev, e] : prev;
      });
    }, 600);
    return () => {
      if (timer.current) clearInterval(timer.current);
    };
  }, [capture]);

  const ready = samples.length >= SAMPLES;

  async function save() {
    setErr(null);
    if (!name.trim()) return setErr("Enter a name.");
    if (!consent) return setErr("Please consent to storing a face descriptor.");
    if (!ready) return setErr("Still capturing samples…");
    setSaving(true);
    try {
      await enrollPerson(name.trim(), samples);
      await onEnrolled();
      onClose();
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="fixed inset-0 z-10 flex items-center justify-center bg-black/70 p-4">
      <div className="w-full max-w-md rounded-xl bg-slate-900 p-6">
        <h2 className="text-lg font-semibold">Enroll a face</h2>
        <p className="mt-1 text-sm text-slate-400">
          Look at the camera, vary your angle slightly. Capturing {samples.length}/{SAMPLES}.
        </p>
        <div className="mt-3 h-2 w-full rounded bg-slate-700">
          <div
            className="h-2 rounded bg-emerald-500 transition-all"
            style={{ width: `${(samples.length / SAMPLES) * 100}%` }}
          />
        </div>
        <input
          className="mt-4 w-full rounded bg-slate-800 px-3 py-2"
          placeholder="Name"
          value={name}
          onChange={(e) => setName(e.target.value)}
        />
        <label className="mt-3 flex items-start gap-2 text-xs text-slate-400">
          <input
            type="checkbox"
            checked={consent}
            onChange={(e) => setConsent(e.target.checked)}
          />
          I consent to storing a face descriptor for this demo. Anyone visiting can view or delete
          it.
        </label>
        {err && <p className="mt-2 text-sm text-orange-400">{err}</p>}
        <div className="mt-4 flex justify-end gap-2">
          <button className="rounded bg-slate-700 px-3 py-1" onClick={onClose}>
            Cancel
          </button>
          <button
            className="rounded bg-emerald-600 px-3 py-1 disabled:opacity-50"
            disabled={!ready || saving}
            onClick={save}
          >
            {saving ? "Saving…" : "Save"}
          </button>
        </div>
      </div>
    </div>
  );
}
