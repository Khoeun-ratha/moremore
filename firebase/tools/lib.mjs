import { readFileSync } from 'node:fs'
import { initializeApp } from 'firebase/app'
import { connectAuthEmulator, getAuth } from 'firebase/auth'
import { Timestamp, connectFirestoreEmulator, getFirestore } from 'firebase/firestore'

/** Web API key: FIREBASE_WEB_API_KEY env, else admin/.env. It is a public identifier, not a secret. */
function apiKey() {
  if (process.env.FIREBASE_WEB_API_KEY) return process.env.FIREBASE_WEB_API_KEY
  const env = readFileSync(new URL('../../admin/.env', import.meta.url), 'utf8')
  return env.match(/^VITE_FIREBASE_API_KEY=(.+)$/m)?.[1]?.trim()
}

export const useEmulators = process.env.FIREBASE_EMULATORS === '1'

export function connect(name = 'tool') {
  const app = initializeApp(
    {
      apiKey: useEmulators ? 'emulator' : apiKey(),
      authDomain: 'more-more-a4ee3.firebaseapp.com',
      projectId: 'more-more-a4ee3',
      appId: '1:322698202485:web:5e77bc482a74acf921573c',
    },
    name,
  )
  const auth = getAuth(app)
  const db = getFirestore(app, 'default')
  if (useEmulators) {
    connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true })
    connectFirestoreEmulator(db, '127.0.0.1', 8085)
  }
  return { app, auth, db }
}

/** Turns {"__ts__": iso} markers from catalog.json back into Firestore Timestamps. */
export function revive(value) {
  if (Array.isArray(value)) return value.map(revive)
  if (value && typeof value === 'object') {
    if ('__ts__' in value) return Timestamp.fromDate(new Date(value.__ts__))
    return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, revive(v)]))
  }
  return value
}

export function need(name) {
  const v = process.env[name]
  if (!v) {
    console.error(`Set ${name} first.`)
    process.exit(2)
  }
  return v
}
