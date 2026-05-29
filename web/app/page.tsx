"use client";

import dynamic from "next/dynamic";
import { useCallback, useEffect, useRef, useState } from "react";
import Controls from "@/components/Controls";
import EnrollSheet from "@/components/EnrollSheet";
import EnrolledList from "@/components/EnrolledList";
import type { CameraHandle } from "@/components/CameraView";

// Camera + ML are browser-only: load without SSR.
const CameraView = dynamic(() => import("@/components/CameraView"), { ssr: false });

export default function Home() {
  const camRef = useRef<CameraHandle>(null);
  const [recognition, setRecognition] = useState(true);
  const [threshold, setThreshold] = useState(0.6);
  const [fps, setFps] = useState(0);
  const [faceCount, setFaceCount] = useState(0);
  const [backend, setBackend] = useState("loading");
  const [devices, setDevices] = useState<MediaDeviceInfo[]>([]);
  const [deviceId, setDeviceId] = useState<string | undefined>(undefined);
  const [showEnroll, setShowEnroll] = useState(false);
  const [showList, setShowList] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const onStats = useCallback((f: number, c: number) => {
    setFps(f);
    setFaceCount(c);
  }, []);
  const onReady = useCallback((b: string) => setBackend(b), []);
  const onError = useCallback((m: string) => setError(m), []);

  // Populate the camera picker once permission has been granted (labels appear then).
  useEffect(() => {
    navigator.mediaDevices
      ?.enumerateDevices()
      .then((d) => setDevices(d.filter((x) => x.kind === "videoinput")))
      .catch(() => {});
  }, [backend]);

  return (
    <main className="min-h-screen bg-slate-950 p-4 text-slate-100">
      <header className="mx-auto mb-4 max-w-3xl">
        <h1 className="text-xl font-bold">FaceRecognition — Web (Track 3 / JS)</h1>
        <p className="text-sm text-slate-400">
          In-browser face detection &amp; recognition. The JS track of a Swift/Python/JS benchmark.
        </p>
      </header>

      <CameraView
        ref={camRef}
        recognitionEnabled={recognition}
        threshold={threshold}
        deviceId={deviceId}
        onStats={onStats}
        onReady={onReady}
        onError={onError}
      />

      {error && <p className="mx-auto mt-3 max-w-3xl text-sm text-orange-400">{error}</p>}

      <Controls
        recognitionEnabled={recognition}
        onToggleRecognition={setRecognition}
        threshold={threshold}
        onThreshold={setThreshold}
        fps={fps}
        faceCount={faceCount}
        backend={backend}
        devices={devices}
        deviceId={deviceId}
        onDevice={setDeviceId}
        onEnroll={() => setShowEnroll(true)}
        onManage={() => setShowList(true)}
      />

      <p className="mx-auto mt-4 max-w-3xl text-xs text-slate-600">
        Faces are stored as numeric descriptors only (no images), in a shared demo database. Use
        “Enrolled → Clear all” to wipe. Threshold is tuned for this model and differs from the
        native Swift track by design.
      </p>

      {showEnroll && (
        <EnrollSheet
          capture={() => camRef.current?.captureEmbedding() ?? null}
          onClose={() => setShowEnroll(false)}
          onEnrolled={() => camRef.current?.refreshPeople() ?? Promise.resolve()}
        />
      )}
      {showList && (
        <EnrolledList
          onClose={() => setShowList(false)}
          onChanged={() => camRef.current?.refreshPeople() ?? Promise.resolve()}
        />
      )}
    </main>
  );
}
