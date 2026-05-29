import type { Person } from "./types";

// Optional enroll passphrase (only needed if ENROLL_SECRET is set on the server).
// Stored client-side so the user types it once.
function secretHeader(): Record<string, string> {
  const s = typeof window !== "undefined" ? window.localStorage.getItem("enrollSecret") : null;
  return s ? { "x-enroll-secret": s } : {};
}

export async function listPeople(): Promise<Person[]> {
  const r = await fetch("/api/people", { cache: "no-store" });
  if (!r.ok) throw new Error(`list failed: ${r.status}`);
  return r.json();
}

export async function enrollPerson(name: string, embeddings: number[][]): Promise<void> {
  const r = await fetch("/api/people", {
    method: "POST",
    headers: { "content-type": "application/json", ...secretHeader() },
    body: JSON.stringify({ name, embeddings }),
  });
  if (!r.ok) throw new Error(`enroll failed: ${r.status}`);
}

export async function removePerson(id: string): Promise<void> {
  const r = await fetch(`/api/people/${id}`, { method: "DELETE", headers: secretHeader() });
  if (!r.ok) throw new Error(`remove failed: ${r.status}`);
}

export async function clearPeople(): Promise<void> {
  const r = await fetch("/api/people/clear", { method: "DELETE", headers: secretHeader() });
  if (!r.ok) throw new Error(`clear failed: ${r.status}`);
}
