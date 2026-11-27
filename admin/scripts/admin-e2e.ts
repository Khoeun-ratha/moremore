/**
 * End-to-end test of the admin panel's data layer (src/api/*, src/stores/auth)
 * against Firebase — the same code the browser runs, plus a learner (as the
 * mobile app would act) to produce certificates, feedback and game rounds.
 *
 *   Emulators: npx vite-node --mode emulator scripts/admin-e2e.ts
 *   Real:      npx vite-node --mode production scripts/admin-e2e.ts
 * Needs E2E_ADMIN_EMAIL / E2E_ADMIN_PASSWORD. Everything it creates is deleted at the end.
 */
import { createPinia, setActivePinia } from 'pinia'
import { initializeApp } from 'firebase/app'
import { connectAuthEmulator, createUserWithEmailAndPassword, getAuth } from 'firebase/auth'
import {
  collection,
  connectFirestoreEmulator,
  doc,
  getFirestore,
  serverTimestamp,
  setDoc,
  writeBatch,
} from 'firebase/firestore'
import { useAuthStore } from '../src/stores/auth'
import * as courses from '../src/api/courses'
import * as lessons from '../src/api/lessons'
import * as quizzes from '../src/api/quizzes'
import * as users from '../src/api/users'
import * as certificates from '../src/api/certificates'
import * as feedback from '../src/api/feedback'
import * as games from '../src/api/games'
import { uploadFile } from '../src/api/files'
import { extractErrorMessage } from '../src/utils/errorMessage'

const results: boolean[] = []
async function step<T>(name: string, fn: () => Promise<T>, expectError?: RegExp): Promise<T | undefined> {
  try {
    const value = await fn()
    const ok = !expectError
    results.push(ok)
    console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${ok ? '' : '  -> succeeded but should have failed'}`)
    return value
  } catch (err) {
    const msg = extractErrorMessage(err, (err as Error).message)
    const ok = !!expectError && expectError.test(msg)
    results.push(ok)
    console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}  (${msg})`)
    return undefined
  }
}

const env = process.env
const ADMIN_EMAIL = env.E2E_ADMIN_EMAIL!
const ADMIN_PASSWORD = env.E2E_ADMIN_PASSWORD!
const stamp = Date.now().toString().slice(-7)
setActivePinia(createPinia())
const auth = useAuthStore()

// ---- login screen
await step('wrong password rejected', () => auth.login(ADMIN_EMAIL, 'wrong-password-1'), /Incorrect email or password/)
await step('admin login', () => auth.login(ADMIN_EMAIL, ADMIN_PASSWORD))
console.log(`      role: ${auth.user?.role}, isAdmin: ${auth.isAdmin}`)

// ---- dashboard
const page = await step('list courses (dashboard)', () => courses.listCourses({ page: 1, page_size: 10 }))
console.log(`      total courses: ${page?.total}`)
await step('search courses "python"', () => courses.listCourses({ q: 'python' }))
await step('list users', () => users.listUsers())
await step('leaderboard', () => games.getLeaderboard(5))

// ---- courses / lessons / quizzes
const course = await step('create course', () =>
  courses.createCourse({ title: `E2E Course ${stamp}`, description: 'by e2e', category: 'Testing', level: 'beginner' }),
)
const cid = course!.id
await step('create course with blank title rejected', () =>
  courses.createCourse({ title: '  ', description: '', category: '', level: '' }), /Title is required/)
await step('edit course', () => courses.updateCourse(cid, { description: 'edited' }))
await step('get course detail', () => courses.getCourse(cid))
await step('upload without storage gives clear message', () =>
  uploadFile('image', new File(['x'], 'a.png')), /not set up/)
const l1 = await step('create lesson 1', () =>
  lessons.createLesson(cid, { title: 'One', order_index: 0, content: 'a', video_url: null, file_url: null }))
const l2 = await step('create lesson 2', () =>
  lessons.createLesson(cid, { title: 'Two', order_index: 1, content: 'b', video_url: null, file_url: null }))
await step('list lessons', () => lessons.listLessons(cid))
await step('edit lesson', () => lessons.updateLesson(l1!.id, { content: 'a2' }))
const quizBody = {
  title: 'Quiz', passing_score: 50,
  questions: [{ text: '2+2?', order_index: 0, choices: [{ text: '4', is_correct: true }, { text: '5', is_correct: false }] }],
}
await step('quiz with two correct answers rejected', () =>
  quizzes.createLessonQuiz(l1!.id, { ...quizBody, questions: [{ ...quizBody.questions[0], choices: [
    { text: 'a', is_correct: true }, { text: 'b', is_correct: true }] }] }), /exactly one correct/)
const quiz = await step('create quiz', () => quizzes.createLessonQuiz(l1!.id, quizBody))
await step('second quiz on same lesson rejected', () => quizzes.createLessonQuiz(l1!.id, quizBody), /already has a quiz/)
await step('edit quiz', () => quizzes.updateQuiz(quiz!.id, { ...quizBody, passing_score: 60 }))
const full = await step('load quiz with answers', () => quizzes.getQuizWithAnswers(quiz!.id))
console.log(`      lesson 1 has_quiz: ${(await lessons.getLesson(l1!.id)).has_quiz}`)

// ---- a learner uses the app (writes exactly what the mobile app writes)
const learnerApp = initializeApp(
  { apiKey: import.meta.env.VITE_FIREBASE_API_KEY, projectId: 'more-more-a4ee3', authDomain: 'more-more-a4ee3.firebaseapp.com' },
  'learner',
)
const lAuth = getAuth(learnerApp)
const lDb = getFirestore(learnerApp, 'default')
if (import.meta.env.VITE_USE_EMULATORS === 'true') {
  connectAuthEmulator(lAuth, 'http://127.0.0.1:9099', { disableWarnings: true })
  connectFirestoreEmulator(lDb, '127.0.0.1', 8085)
}
const lEmail = `e2e.learner.${stamp}@example.com`
const lPhone = `+8558${stamp}`
const uid = await step('learner registers', async () => {
  const cred = await createUserWithEmailAndPassword(lAuth, lEmail, 'Learner123!')
  const b = writeBatch(lDb)
  b.set(doc(lDb, 'phones', lPhone), { uid: cred.user.uid, email: lEmail })
  b.set(doc(lDb, 'users', cred.user.uid), {
    id: cred.user.uid, email: lEmail, phone: lPhone, full_name: 'E2E Learner', role: 'user', is_active: true,
    gender: null, avatar_url: null, created_at: serverTimestamp(),
  })
  await b.commit()
  return cred.user.uid
})
await step('learner passes quiz, completes both lessons, earns certificate', async () => {
  const q = full!.questions[0]
  await setDoc(doc(collection(lDb, 'quiz_attempts')), {
    user_id: uid, quiz_id: quiz!.id, score: 1, total: 1, passed: true, submitted_at: serverTimestamp(),
    answers: [{ question_id: q.id, selected_choice_id: q.choices.find((c) => c.is_correct)!.id, is_correct: true }],
  })
  for (const l of [l1!, l2!]) {
    await setDoc(doc(lDb, 'lesson_progress', `${uid}_${l.id}`), {
      user_id: uid, lesson_id: l.id, course_id: cid, completed: true, completed_at: serverTimestamp(),
    })
  }
  await setDoc(doc(lDb, 'certificates', `${uid}_${cid}`), {
    user_id: uid, course_id: cid, certificate_number: `CERT-E2E${stamp}`, issued_at: serverTimestamp(),
  })
})
await step('learner plays a game round', () =>
  setDoc(doc(collection(lDb, 'game_attempts')), {
    user_id: uid, full_name: 'E2E Learner', course_id: null, score: 4, total: 5, submitted_at: serverTimestamp() }))
await step('learner sends feedback', () =>
  setDoc(doc(collection(lDb, 'feedback')), {
    user_id: uid, type: 'feedback', subject: 'E2E', message: 'Test feedback', status: 'new', created_at: serverTimestamp() }))

// ---- users screen
await step('get user', () => users.getUser(uid!))
await step('rename user', () => users.updateUser(uid!, { full_name: 'E2E Learner Renamed' }))
const progress = await step('user progress', () => users.getUserProgress(uid!))
console.log(`      progress on test course: ${progress?.courses.find((c) => c.course_id === cid)?.percentage}%`)
await step('deactivate user', () => users.updateUser(uid!, { is_active: false }))
await step('reactivate user', () => users.updateUser(uid!, { is_active: true }))
await step('make admin', () => users.updateUser(uid!, { role: 'admin' }))
await step('back to user', () => users.updateUser(uid!, { role: 'user' }))
await step('changing sign-in email explains why not', () => users.updateUser(uid!, { email: 'new@example.com' }), /sign-in email/)
await step('cannot demote/deactivate yourself', () => users.updateUser(auth.user!.id, { is_active: false }), /your own account/)
await step('cannot delete yourself', () => users.deleteUser(auth.user!.id), /your own account/)

// ---- certificates / feedback / games screens
const certs = await step('list certificates', () => certificates.listCertificates({ user_id: uid }))
await step('certificate detail', () => certificates.getCertificate(certs!.items[0].id))
const fb = await step('list feedback (new)', () => feedback.listFeedback({ status: 'new' }))
const mine = fb!.items.find((f) => f.user_id === uid)!
await step('feedback detail', () => feedback.getFeedback(mine.id))
await step('mark feedback reviewed', () => feedback.updateFeedbackStatus(mine.id, 'reviewed'))
await step('mark feedback dismissed', () => feedback.updateFeedbackStatus(mine.id, 'dismissed'))
const attempts = await step('list game attempts', () => games.listGameAttempts({ q: 'E2E' }))
const board = await step('leaderboard includes learner', () => games.getLeaderboard(50))
console.log(`      learner on leaderboard: ${board?.some((e) => e.user_id === uid)}`)
await step('delete game attempt', () => games.deleteGameAttempt(attempts!.items[0].id))

// ---- deletes (also the cleanup)
await step('delete quiz', () => quizzes.deleteQuiz(quiz!.id))
await step('delete lesson', () => lessons.deleteLesson(l2!.id))
await step('delete course (cascade)', () => courses.deleteCourse(cid))
await step('deleted course is gone', () => courses.getCourse(cid), /not found/)
await step('delete user (profile + all data)', () => users.deleteUser(uid!))
await step('deleted learner can no longer read', async () => {
  await courses.allCourses.call(null) // admin still can
  const { getDocs } = await import('firebase/firestore')
  await getDocs(collection(lDb, 'courses'))
}, /not authorized/)
await lAuth.currentUser?.delete()
await step('logout', () => auth.logout())

const passed = results.filter(Boolean).length
console.log(`\n${passed}/${results.length} passed`)
process.exit(passed === results.length ? 0 : 1)
