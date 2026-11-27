import { collection, doc, getDoc, getDocs, query, serverTimestamp, setDoc, updateDoc, where } from 'firebase/firestore'
import { AppError, db, iso, nextId, notFound } from '../firebase'
import type { Lesson } from '../types/api'
import { deleteRefs } from './courses'

export interface LessonInput {
  title: string
  order_index: number
  content: string
  video_url: string | null
  file_url: string | null
}

export function toLesson(data: Record<string, unknown>): Lesson {
  return {
    id: data.id as number,
    course_id: data.course_id as number,
    title: (data.title as string) ?? '',
    order_index: (data.order_index as number) ?? 0,
    content: (data.content as string) ?? '',
    video_url: (data.video_url as string | null) ?? null,
    file_url: (data.file_url as string | null) ?? null,
    created_at: iso(data.created_at),
    has_quiz: data.quiz_id != null,
  }
}

export function sortLessons<T extends { order_index: number; id: number }>(lessons: T[]): T[] {
  return [...lessons].sort((a, b) => a.order_index - b.order_index || a.id - b.id)
}

export async function listLessons(courseId: number): Promise<Lesson[]> {
  const course = await getDoc(doc(db, 'courses', String(courseId)))
  if (!course.exists()) notFound('Course')
  const snap = await getDocs(query(collection(db, 'lessons'), where('course_id', '==', courseId)))
  return sortLessons(snap.docs.map((d) => toLesson(d.data())))
}

export async function getLesson(id: number): Promise<Lesson> {
  const snap = await getDoc(doc(db, 'lessons', String(id)))
  if (!snap.exists()) notFound('Lesson')
  return toLesson(snap.data())
}

export async function createLesson(courseId: number, input: LessonInput): Promise<Lesson> {
  if (!input.title?.trim()) throw new AppError(422, 'Title is required')
  const course = await getDoc(doc(db, 'courses', String(courseId)))
  if (!course.exists()) notFound('Course')
  const id = await nextId('lessons')
  const data = { ...input, id, course_id: courseId, quiz_id: null, created_at: serverTimestamp() }
  await setDoc(doc(db, 'lessons', String(id)), data)
  return toLesson({ ...data, created_at: new Date() })
}

export async function updateLesson(id: number, input: Partial<LessonInput>): Promise<Lesson> {
  if (input.title !== undefined && !input.title.trim()) throw new AppError(422, 'Title is required')
  await updateDoc(doc(db, 'lessons', String(id)), { ...input })
  return getLesson(id)
}

export async function deleteLesson(id: number) {
  const snap = await getDoc(doc(db, 'lessons', String(id)))
  if (!snap.exists()) notFound('Lesson')
  const refs = []
  const quizId = snap.data().quiz_id as number | null
  if (quizId != null) {
    const attempts = await getDocs(query(collection(db, 'quiz_attempts'), where('quiz_id', '==', quizId)))
    refs.push(...attempts.docs.map((d) => d.ref), doc(db, 'quizzes', String(quizId)))
  }
  const progress = await getDocs(query(collection(db, 'lesson_progress'), where('lesson_id', '==', id)))
  refs.push(...progress.docs.map((d) => d.ref), snap.ref)
  await deleteRefs(refs)
}
