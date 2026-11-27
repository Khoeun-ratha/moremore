/**
 * Security-rules test: runs real client-SDK calls as an admin, a learner and an
 * attacker, and checks each is allowed or denied as the rules intend.
 *
 * Emulator:  FIREBASE_EMULATORS=1 ADMIN_EMAIL=... ADMIN_PASSWORD=... node rules-test.mjs
 * Real:      ADMIN_EMAIL=... ADMIN_PASSWORD=... node rules-test.mjs   (creates and removes 2 test learners)
 */
import { createUserWithEmailAndPassword, deleteUser, signInWithEmailAndPassword } from 'firebase/auth'
import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore'
import { connect, need } from './lib.mjs'

const results = []
async function expect(name, shouldPass, fn) {
  let ok
  let detail = ''
  try {
    await fn()
    ok = shouldPass
    if (!ok) detail = 'was ALLOWED but should be denied'
  } catch (err) {
    ok = !shouldPass && (err.code === 'permission-denied' || err.code === 'auth/email-already-in-use')
    if (!ok) detail = `${err.code ?? ''} ${err.message}`.slice(0, 160)
  }
  results.push(ok)
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${shouldPass ? 'allow' : 'deny '}  ${name}${detail ? '  -> ' + detail : ''}`)
}

const stamp = Date.now().toString().slice(-7)
const admin = connect('admin')
await signInWithEmailAndPassword(admin.auth, need('ADMIN_EMAIL').trim(), need('ADMIN_PASSWORD'))
const adminUid = admin.auth.currentUser.uid

async function register(conn, label) {
  const email = `rules.${label}.${stamp}@example.com`
  const phone = `+8559${stamp}${label === 'a' ? 1 : 2}`
  const cred = await createUserWithEmailAndPassword(conn.auth, email, 'RulesTest123!')
  const uid = cred.user.uid
  const batch = writeBatch(conn.db)
  batch.set(doc(conn.db, 'phones', phone), { uid, email })
  batch.set(doc(conn.db, 'users', uid), {
    id: uid, email, phone, full_name: `Learner ${label.toUpperCase()}`, role: 'user', is_active: true,
    gender: null, avatar_url: null, created_at: serverTimestamp(),
  })
  await batch.commit()
  return { uid, email, phone }
}

// ---------------- admin: catalog management ----------------
const courseId = 900000 + Number(stamp.slice(-3))
const lessonId = courseId
const quizId = courseId
await expect('admin creates course', true, () =>
  setDoc(doc(admin.db, 'courses', String(courseId)), {
    id: courseId, title: 'Rules Test Course', description: 'x', category: 'Test', level: 'beginner',
    cover_image_url: null, created_by: adminUid, created_at: serverTimestamp(), updated_at: serverTimestamp(),
  }))
await expect('admin creates lesson', true, () =>
  setDoc(doc(admin.db, 'lessons', String(lessonId)), {
    id: lessonId, course_id: courseId, title: 'L1', order_index: 0, content: 'c', video_url: null, file_url: null,
    quiz_id: null, created_at: serverTimestamp(),
  }))
await expect('admin creates quiz', true, async () => {
  await setDoc(doc(admin.db, 'quizzes', String(quizId)), {
    id: quizId, lesson_id: lessonId, course_id: courseId, title: 'Q', passing_score: 50,
    questions: [{ id: quizId * 1000 + 1, text: '2+2', order_index: 0, choices: [
      { id: 1, text: '4', is_correct: true }, { id: 2, text: '5', is_correct: false }] }],
  })
  await updateDoc(doc(admin.db, 'lessons', String(lessonId)), { quiz_id: quizId })
})
await expect('admin lesson for missing course', false, () =>
  setDoc(doc(admin.db, 'lessons', '1'), { id: 1, course_id: 123456789, title: 'x' }))
await expect('admin reads counters', true, () => getDoc(doc(admin.db, '_counters', 'courses')))
await expect('admin lists all users', true, () => getDocs(collection(admin.db, 'users')))

// ---------------- learner A: normal use ----------------
const a = connect('learnerA')
const A = await register(a, 'a')
await expect('learner registered (profile + phone claimed)', true, () => getDoc(doc(a.db, 'users', A.uid)))
await expect('learner reads catalog', true, () => getDocs(collection(a.db, 'courses')))
await expect('learner reads quiz', true, () => getDoc(doc(a.db, 'quizzes', String(quizId))))
await expect('learner saves quiz attempt', true, () =>
  setDoc(doc(collection(a.db, 'quiz_attempts')), {
    user_id: A.uid, quiz_id: quizId, score: 1, total: 1, passed: true, submitted_at: serverTimestamp(), answers: [] }))
await expect('learner completes lesson', true, () =>
  setDoc(doc(a.db, 'lesson_progress', `${A.uid}_${lessonId}`), {
    user_id: A.uid, lesson_id: lessonId, course_id: courseId, completed: true, completed_at: serverTimestamp() }))
await expect('learner earns certificate', true, () =>
  setDoc(doc(a.db, 'certificates', `${A.uid}_${courseId}`), {
    user_id: A.uid, course_id: courseId, certificate_number: 'CERT-TEST', issued_at: serverTimestamp() }))
await expect('learner reads own progress', true, () =>
  getDocs(query(collection(a.db, 'lesson_progress'), where('user_id', '==', A.uid))))
await expect('learner writes review', true, () =>
  setDoc(doc(a.db, 'reviews', `${courseId}_${A.uid}`), {
    user_id: A.uid, course_id: courseId, rating: 5, comment: 'great', reviewer_name: 'Learner A',
    created_at: serverTimestamp(), updated_at: serverTimestamp() }))
await expect('learner plays game', true, () =>
  setDoc(doc(collection(a.db, 'game_attempts')), {
    user_id: A.uid, full_name: 'Learner A', course_id: null, score: 3, total: 5, submitted_at: serverTimestamp() }))
await expect('learner sends feedback', true, () =>
  setDoc(doc(collection(a.db, 'feedback')), {
    user_id: A.uid, type: 'feedback', subject: 'Hi', message: 'Nice app', status: 'new', created_at: serverTimestamp() }))
await expect('learner edits own name', true, () => updateDoc(doc(a.db, 'users', A.uid), { full_name: 'Learner A' }))
await expect('anyone can look up a phone (phone login)', true, () => getDoc(doc(a.db, 'phones', A.phone)))

// ---------------- attacks a learner must not manage ----------------
await expect('learner makes self admin', false, () => updateDoc(doc(a.db, 'users', A.uid), { role: 'admin' }))
await expect('learner re-activates / changes is_active', false, () => updateDoc(doc(a.db, 'users', A.uid), { is_active: false }))
await expect('learner edits a course', false, () => updateDoc(doc(a.db, 'courses', String(courseId)), { title: 'hacked' }))
await expect('learner creates a course', false, () => setDoc(doc(a.db, 'courses', '999999999'), { id: 999999999, title: 'x' }))
await expect('learner deletes a lesson', false, () => deleteDoc(doc(a.db, 'lessons', String(lessonId))))
await expect('learner lists all users', false, () => getDocs(collection(a.db, 'users')))
await expect('learner reads admin profile', false, () => getDoc(doc(a.db, 'users', adminUid)))
await expect('learner writes counters', false, () => setDoc(doc(a.db, '_counters', 'courses'), { value: 1 }))
await expect('learner bootstraps super admin', false, () => setDoc(doc(a.db, 'config', 'bootstrap'), { uid: A.uid }))
await expect('learner marks feedback reviewed', false, async () => {
  const mine = await getDocs(query(collection(a.db, 'feedback'), where('user_id', '==', A.uid)))
  await updateDoc(mine.docs[0].ref, { status: 'reviewed' })
})
await expect('learner forges game with fake name', false, () =>
  setDoc(doc(collection(a.db, 'game_attempts')), {
    user_id: A.uid, full_name: 'Someone Else', course_id: null, score: 5, total: 5, submitted_at: serverTimestamp() }))
await expect('learner game score above total', false, () =>
  setDoc(doc(collection(a.db, 'game_attempts')), {
    user_id: A.uid, full_name: 'Learner A', course_id: null, score: 9, total: 5, submitted_at: serverTimestamp() }))
await expect('learner review rating 9', false, () =>
  setDoc(doc(a.db, 'reviews', `${courseId}_${A.uid}`), {
    user_id: A.uid, course_id: courseId, rating: 9, comment: '', reviewer_name: 'Learner A' }))

// ---------------- learner B: can't touch A ----------------
const b = connect('learnerB')
const B = await register(b, 'b')
await expect('B reads A profile', false, () => getDoc(doc(b.db, 'users', A.uid)))
await expect('B reads A progress', false, () =>
  getDocs(query(collection(b.db, 'lesson_progress'), where('user_id', '==', A.uid))))
await expect('B writes progress as A', false, () =>
  setDoc(doc(b.db, 'lesson_progress', `${A.uid}_${lessonId}`), {
    user_id: A.uid, lesson_id: lessonId, course_id: courseId, completed: true }))
await expect('B issues certificate for A', false, () =>
  setDoc(doc(b.db, 'certificates', `${A.uid}_${courseId}`), { user_id: A.uid, course_id: courseId, certificate_number: 'X' }))
await expect('B deletes A review', false, () => deleteDoc(doc(b.db, 'reviews', `${courseId}_${A.uid}`)))
await expect('B claims A phone number', false, () => setDoc(doc(b.db, 'phones', A.phone), { uid: B.uid, email: B.email }))
await expect('B reads leaderboard (game attempts)', true, () => getDocs(collection(b.db, 'game_attempts')))
await expect('B reads course reviews', true, () =>
  getDocs(query(collection(b.db, 'reviews'), where('course_id', '==', courseId))))

// ---------------- admin manages users ----------------
await expect('admin reads A progress', true, () =>
  getDocs(query(collection(admin.db, 'lesson_progress'), where('user_id', '==', A.uid))))
await expect('admin deactivates B', true, () => updateDoc(doc(admin.db, 'users', B.uid), { is_active: false }))
await expect('deactivated B can no longer read courses', false, () => getDocs(collection(b.db, 'courses')))
await expect('admin reactivates B', true, () => updateDoc(doc(admin.db, 'users', B.uid), { is_active: true }))
await expect('B can read courses again', true, () => getDocs(collection(b.db, 'courses')))
await expect('admin marks feedback reviewed', true, async () => {
  const fb = await getDocs(query(collection(admin.db, 'feedback'), where('user_id', '==', A.uid)))
  await updateDoc(fb.docs[0].ref, { status: 'reviewed' })
})
await expect('admin sets is_active on self', false, () => updateDoc(doc(admin.db, 'users', adminUid), { is_active: false }))

// ---------------- cleanup (as admin) ----------------
async function wipe(conn, uid, phone) {
  for (const coll of ['quiz_attempts', 'lesson_progress', 'certificates', 'reviews', 'feedback', 'game_attempts']) {
    const snap = await getDocs(query(collection(admin.db, coll), where('user_id', '==', uid)))
    for (const d of snap.docs) await deleteDoc(d.ref)
  }
  await deleteDoc(doc(admin.db, 'phones', phone))
  await deleteDoc(doc(admin.db, 'users', uid))
  await deleteUser(conn.auth.currentUser)
}
await expect('admin deletes learner A data', true, () => wipe(a, A.uid, A.phone))
await expect('admin deletes learner B data', true, () => wipe(b, B.uid, B.phone))
await expect('admin deletes test quiz/lesson/course', true, async () => {
  await deleteDoc(doc(admin.db, 'quizzes', String(quizId)))
  await deleteDoc(doc(admin.db, 'lessons', String(lessonId)))
  await deleteDoc(doc(admin.db, 'courses', String(courseId)))
})

const passed = results.filter(Boolean).length
console.log(`\n${passed}/${results.length} passed`)
process.exit(passed === results.length ? 0 : 1)
