/**
 * Firebase client for the admin panel. There is no backend server: the panel
 * reads and writes Firestore directly, and firebase/firestore.rules decide what
 * each signed-in account may do (admins manage content, learners only their own data).
 */
import { initializeApp } from 'firebase/app'
import { connectAuthEmulator, getAuth } from 'firebase/auth'
import {
  Timestamp,
  connectFirestoreEmulator,
  doc,
  getFirestore,
  runTransaction,
  type DocumentData,
} from 'firebase/firestore'

const firebaseConfig = {
  apiKey: import.meta.env.VITE_FIREBASE_API_KEY,
  authDomain: 'more-more-a4ee3.firebaseapp.com',
  projectId: 'more-more-a4ee3',
  storageBucket: 'more-more-a4ee3.firebasestorage.app',
  messagingSenderId: '322698202485',
  appId: '1:322698202485:web:5e77bc482a74acf921573c',
}

export const firebaseApp = initializeApp(firebaseConfig)
export const auth = getAuth(firebaseApp)
// This project's Firestore database is named "default" (not the usual "(default)").
export const db = getFirestore(firebaseApp, 'default')

if (import.meta.env.VITE_USE_EMULATORS === 'true') {
  connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true })
  connectFirestoreEmulator(db, '127.0.0.1', 8085)
}

/** An error with a user-facing message (what the backend's AppError used to be). */
export class AppError extends Error {
  status: number

  constructor(status: number, message: string) {
    super(message)
    this.status = status
    this.name = 'AppError'
  }
}

export function notFound(what: string): never {
  throw new AppError(404, `${what} not found`)
}

/** Firestore Timestamp (or Date / ISO string) -> ISO string, as the views expect. */
export function iso(value: unknown): string {
  if (value instanceof Timestamp) return value.toDate().toISOString()
  if (value instanceof Date) return value.toISOString()
  if (typeof value === 'string') return value
  return new Date(0).toISOString()
}

/** Next integer id for a collection (courses, lessons, quizzes keep numeric ids). */
export async function nextId(collectionName: string): Promise<number> {
  const ref = doc(db, '_counters', collectionName)
  return runTransaction(db, async (tx) => {
    const snap = await tx.get(ref)
    const value = ((snap.data()?.value as number | undefined) ?? 0) + 1
    tx.set(ref, { value })
    return value
  })
}

export function paginate<T>(items: T[], page = 1, pageSize = 20) {
  return { items: items.slice((page - 1) * pageSize, page * pageSize), total: items.length, page, page_size: pageSize }
}

export function byNewest<T extends DocumentData>(field: string) {
  return (a: T, b: T) => iso(b[field]).localeCompare(iso(a[field]))
}

export function round2(n: number): number {
  return Math.round(n * 100) / 100
}
