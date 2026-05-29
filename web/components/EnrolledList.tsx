"use client";

import { useEffect, useState } from "react";
import { listPeople, removePerson, clearPeople } from "@/lib/api";
import type { Person } from "@/lib/types";

interface Props {
  onClose: () => void;
  onChanged: () => Promise<void>;
}

export default function EnrolledList({ onClose, onChanged }: Props) {
  const [people, setPeople] = useState<Person[]>([]);
  const [err, setErr] = useState<string | null>(null);

  const reload = async () => {
    try {
      const data = await listPeople();
      setPeople(data);
    } catch (e) {
      setErr((e as Error).message);
    }
  };

  useEffect(() => {
    let active = true;
    (async () => {
      try {
        const data = await listPeople();
        if (active) setPeople(data);
      } catch (e) {
        if (active) setErr((e as Error).message);
      }
    })();
    return () => {
      active = false;
    };
  }, []);

  return (
    <div className="fixed inset-0 z-10 flex items-center justify-center bg-black/70 p-4">
      <div className="w-full max-w-md rounded-xl bg-slate-900 p-6">
        <div className="flex items-center justify-between">
          <h2 className="text-lg font-semibold">Enrolled people</h2>
          <button className="text-slate-400" onClick={onClose} aria-label="Close">
            ✕
          </button>
        </div>
        {err && <p className="mt-2 text-sm text-orange-400">{err}</p>}
        <ul className="mt-3 max-h-64 divide-y divide-slate-800 overflow-auto">
          {people.length === 0 && (
            <li className="py-3 text-sm text-slate-500">No one enrolled yet.</li>
          )}
          {people.map((p) => (
            <li key={p.id} className="flex items-center justify-between py-2">
              <span>
                {p.name}
                <span className="ml-2 text-xs text-slate-500">{p.embeddings.length} samples</span>
              </span>
              <button
                className="text-sm text-orange-400"
                onClick={async () => {
                  await removePerson(p.id);
                  await reload();
                  await onChanged();
                }}
              >
                Remove
              </button>
            </li>
          ))}
        </ul>
        {people.length > 0 && (
          <button
            className="mt-4 w-full rounded bg-red-700/80 px-3 py-1 text-sm"
            onClick={async () => {
              await clearPeople();
              await reload();
              await onChanged();
            }}
          >
            Clear all
          </button>
        )}
      </div>
    </div>
  );
}
