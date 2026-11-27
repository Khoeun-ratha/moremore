import { sendPasswordResetEmail } from 'firebase/auth'
import { collection, doc, getDoc, getDocs, query, updateDoc, where } from 'firebase/firestore'
import { AppError, auth, db, iso, notFound, round2 } from '../firebase'
import type { CourseProgress, OverallProgress, User, UserRole } from '../types/api'
import { allCourses, deleteRefs } from './courses'
import { sortLessons } from './lessons'

const ADMIN_TIER: UserRole[] = ['admin', 'super_admin']

export function toUser(data: Record<string, unknown>): User {
  return {
    id: data.id as string,
    email: (data.email as string) ?? '',
    full_name: (data.full_name as string) ?? '',
    phone: (data.phone as string | null) ?? null,
    avatar_url: (data.avatar_url as string | null) ?? null,
    role: (data.role as UserRole) ?? 'user',
    is_active: data.is_active !== false,
    created_at: iso(data.created_at),
  }
}

async function currentProfile(): Promise<User> {
  const uid = auth.currentUser?.uid
  const snap = uid ? await getDoc(doc(db, 'users', uid)) : null
  if (!snap?.exists()) throw new AppError(401, 'Not signed in')
  return toUser(snap.data())
}

/** Same rule the backend had: only a super admin may touch another admin account. */
function requireSuperAdminForAdminTarget(me: User, target: User) {
  if (ADMIN_TIER.includes(target.role) && me.role !== 'super_admin') {
    throw new AppError(403, 'Only a super admin can manage admin accounts')
  }
}

export async function listUsers(): Promise<User[]> {
  const snap = await getDocs(collection(db, 'users'))
  return snap.docs.map((d) => toUser(d.data())).sort((a, b) => a.created_at.localeCompare(b.created_at))
}

export async function getUser(id: string): Promise<User> {
  const snap = await getDoc(doc(db, 'users', id))
  if (!snap.exists()) notFound('User')
  return toUser(snap.data())
}

export async function updateUser(id: string, input: Partial<Pick<User, 'full_name' | 'email' | 'is_active' | 'role'>>) {
  const [me, user] = await Promise.all([currentProfile(), getUser(id)])
  if (input.role !== undefined && input.role !== user.role && me.role !== 'super_admin') {
    throw new AppError(403, 'Only a super admin can grant or revoke admin roles')
  }
  requireSuperAdminForAdminTarget(me, user)
  if (input.email !== undefined && input.email !== user.email) {
    // The sign-in email lives in Firebase Authentication, which only a server
    // (or the user themselves) can change on the free plan.
    throw new AppError(400, 'The sign-in email can only be changed by the user from the app')
  }
  if (id === me.id && (input.is_active === false || (input.role !== undefined && input.role !== me.role))) {
    throw new AppError(400, "You can't deactivate or demote your own account")
  }
  const { email: _ignored, ...updates } = input
  if (Object.keys(updates).length) await updateDoc(doc(db, 'users', id), updates)
  return getUser(id)
}

/** Removes the profile and all of the user's data. Their Firebase Auth login can no
 *  longer reach anything (no profile = no access under the security rules). */
export async function deleteUser(id: string) {
  const [me, user] = await Promise.all([currentProfile(), getUser(id)])
  requireSuperAdminForAdminTarget(me, user)
  if (id === me.id) throw new AppError(400, "You can't delete your own account")
  const refs = []
  for (const coll of ['quiz_attempts', 'lesson_progress', 'certificates', 'reviews', 'feedback', 'game_attempts']) {
    const snap = await getDocs(query(collection(db, coll), where('user_id', '==', id)))
    refs.push(...snap.docs.map((d) => d.ref))
  }
  const authored = await getDocs(query(collection(db, 'courses'), where('created_by', '==', id)))
  for (const course of authored.docs) await updateDoc(course.ref, { created_by: me.id })
  if (user.phone) refs.push(doc(db, 'phones', user.phone))
  refs.push(doc(db, 'users', id))
  await deleteRefs(refs)
}

/** Sends Firebase's password-reset email (setting a password directly needs a server). */
export async function resetUserPassword(id: string) {
  const [me, user] = await Promise.all([currentProfile(), getUser(id)])
  requireSuperAdminForAdminTarget(me, user)
  await sendPasswordResetEmail(auth, user.email)
}

export async function getUserProgress(id: string): Promise<OverallProgress> {
  await getUser(id)
  const [courses, lessonsSnap, progressSnap, certSnap] = await Promise.all([
    allCourses(),
    getDocs(collection(db, 'lessons')),
    getDocs(query(collection(db, 'lesson_progress'), where('user_id', '==', id))),
    getDocs(query(collection(db, 'certificates'), where('user_id', '==', id))),
  ])
  const completed = new Set(progressSnap.docs.filter((d) => d.data().completed).map((d) => d.data().lesson_id as number))
  const certs = new Map(certSnap.docs.map((d) => [d.data().course_id as number, d.data().certificate_number as string]))
  const byCourse = new Map<number, { id: number; order_index: number }[]>()
  for (const l of lessonsSnap.docs.map((d) => d.data() as { id: number; order_index: number; course_id: number })) {
    byCourse.set(l.course_id, [...(byCourse.get(l.course_id) ?? []), l])
  }
  const items: CourseProgress[] = courses
    .sort((a, b) => a.id - b.id)
    .map((c) => {
      const lessons = sortLessons(byCourse.get(c.id) ?? [])
      const done = lessons.filter((l) => completed.has(l.id)).length
      return {
        course_id: c.id,
        course_title: c.title,
        total_lessons: lessons.length,
        completed_lessons: done,
        percentage: lessons.length ? round2((done / lessons.length) * 100) : 0,
        certificate_number: certs.get(c.id) ?? null,
      }
    })
  const total = items.reduce((s, i) => s + i.total_lessons, 0)
  const done = items.reduce((s, i) => s + i.completed_lessons, 0)
  return { courses: items, overall_percentage: total ? round2((done / total) * 100) : 0 }
}
