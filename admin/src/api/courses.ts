import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  query,
  setDoc,
  serverTimestamp,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore'
import { AppError, auth, db, iso, nextId, notFound, paginate } from '../firebase'
import type { Course, CourseDetail, Page } from '../types/api'

export interface CourseListParams {
  q?: string
  category?: string
  page?: number
  page_size?: number
}

export interface CourseInput {
  title: string
  description: string
  category: string
  level: string
  cover_image_url?: string | null
}

export function toCourse(data: Record<string, unknown>): Course {
  return {
    id: data.id as number,
    title: (data.title as string) ?? '',
    description: (data.description as string) ?? '',
    category: (data.category as string) ?? '',
    level: (data.level as string) ?? '',
    cover_image_url: (data.cover_image_url as string | null) ?? null,
    created_by: (data.created_by as string) ?? '',
    created_at: iso(data.created_at),
    updated_at: iso(data.updated_at),
  }
}

export async function allCourses(): Promise<Course[]> {
  const snap = await getDocs(collection(db, 'courses'))
  return snap.docs.map((d) => toCourse(d.data()))
}

export async function listCourses(params: CourseListParams): Promise<Page<Course>> {
  let courses = await allCourses()
  if (params.category) courses = courses.filter((c) => c.category === params.category)
  if (params.q) {
    const needle = params.q.toLowerCase()
    courses = courses.filter((c) => c.title.toLowerCase().includes(needle) || c.description.toLowerCase().includes(needle))
  }
  courses.sort((a, b) => b.created_at.localeCompare(a.created_at) || b.id - a.id)
  return paginate(courses, params.page, params.page_size)
}

export async function getCourse(id: number): Promise<CourseDetail> {
  const snap = await getDoc(doc(db, 'courses', String(id)))
  if (!snap.exists()) notFound('Course')
  const lessons = await getDocs(query(collection(db, 'lessons'), where('course_id', '==', id)))
  return { ...toCourse(snap.data()), lesson_count: lessons.size }
}

export async function createCourse(input: CourseInput): Promise<Course> {
  if (!input.title?.trim()) throw new AppError(422, 'Title is required')
  const id = await nextId('courses')
  const data = {
    ...input,
    cover_image_url: input.cover_image_url ?? null,
    id,
    created_by: auth.currentUser?.uid ?? '',
    created_at: serverTimestamp(),
    updated_at: serverTimestamp(),
  }
  await setDoc(doc(db, 'courses', String(id)), data)
  return toCourse({ ...data, created_at: new Date(), updated_at: new Date() })
}

export async function updateCourse(id: number, input: Partial<CourseInput>): Promise<Course> {
  if (input.title !== undefined && !input.title.trim()) throw new AppError(422, 'Title is required')
  await updateDoc(doc(db, 'courses', String(id)), { ...input, updated_at: serverTimestamp() })
  return getCourse(id)
}

/** Deletes in chunks — a Firestore batch holds at most 500 writes. */
export async function deleteRefs(refs: { path: string }[]) {
  for (let i = 0; i < refs.length; i += 400) {
    const batch = writeBatch(db)
    for (const ref of refs.slice(i, i + 400)) batch.delete(doc(db, ref.path))
    await batch.commit()
  }
}

async function refsWhere(coll: string, field: string, value: unknown) {
  const snap = await getDocs(query(collection(db, coll), where(field, '==', value)))
  return snap.docs.map((d) => d.ref)
}

/** What the backend's delete cascade did: lessons, quizzes, attempts, progress, certificates, reviews, games. */
export async function deleteCourse(id: number) {
  const lessons = await getDocs(query(collection(db, 'lessons'), where('course_id', '==', id)))
  const refs = []
  for (const lesson of lessons.docs) {
    const quizId = lesson.data().quiz_id as number | null
    if (quizId != null) {
      refs.push(...(await refsWhere('quiz_attempts', 'quiz_id', quizId)), doc(db, 'quizzes', String(quizId)))
    }
    refs.push(...(await refsWhere('lesson_progress', 'lesson_id', lesson.data().id)), lesson.ref)
  }
  refs.push(
    ...(await refsWhere('certificates', 'course_id', id)),
    ...(await refsWhere('reviews', 'course_id', id)),
    ...(await refsWhere('game_attempts', 'course_id', id)),
  )
  await deleteRefs(refs)
  await deleteDoc(doc(db, 'courses', String(id)))
}
