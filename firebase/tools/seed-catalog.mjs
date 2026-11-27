/**
 * Uploads catalog.json (made by export_catalog.py) as the course catalog, signed
 * in as an admin. Replaces existing courses, lessons and quizzes.
 *
 *   ADMIN_EMAIL=... ADMIN_PASSWORD=... node seed-catalog.mjs
 */
import { readFileSync } from 'node:fs'
import { signInWithEmailAndPassword } from 'firebase/auth'
import { collection, doc, getDocs, writeBatch } from 'firebase/firestore'
import { connect, need, revive } from './lib.mjs'

const { auth, db } = connect()
const { user } = await signInWithEmailAndPassword(auth, need('ADMIN_EMAIL').trim(), need('ADMIN_PASSWORD'))
const catalog = JSON.parse(readFileSync(new URL('./catalog.json', import.meta.url), 'utf8'))

// A batch may make at most 20 distinct document lookups in the security rules
// (each lesson checks its course exists), so child writes go in small batches.
async function commitInChunks(ops, size = 400) {
  for (let i = 0; i < ops.length; i += size) {
    const batch = writeBatch(db)
    for (const op of ops.slice(i, i + size)) op(batch)
    await batch.commit()
  }
}

// Clear the old catalog (quizzes, then lessons, then courses).
for (const coll of ['quizzes', 'lessons', 'courses']) {
  const snap = await getDocs(collection(db, coll))
  await commitInChunks(snap.docs.map((d) => (b) => b.delete(d.ref)))
  console.log(`cleared ${coll}: ${snap.size}`)
}

// Parents before children: the rules check a lesson's course (and a quiz's lesson) exists.
const courses = catalog.courses.map((c) => ({ ...revive(c), created_by: user.uid }))
await commitInChunks(courses.map((c) => (b) => b.set(doc(db, 'courses', String(c.id)), c)))
await commitInChunks(catalog.lessons.map((l) => (b) => b.set(doc(db, 'lessons', String(l.id)), revive(l))), 10)
await commitInChunks(catalog.quizzes.map((q) => (b) => b.set(doc(db, 'quizzes', String(q.id)), revive(q))), 10)
await commitInChunks(
  Object.entries(catalog.counters).map(([coll, value]) => (b) => b.set(doc(db, '_counters', coll), { value })),
)
console.log(`seeded ${courses.length} courses, ${catalog.lessons.length} lessons, ${catalog.quizzes.length} quizzes`)
process.exit(0)
