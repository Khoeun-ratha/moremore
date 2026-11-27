import { collection, doc, getDoc, getDocs, query, runTransaction, updateDoc, where, writeBatch } from 'firebase/firestore'
import { AppError, db, nextId, notFound } from '../firebase'
import type { Quiz, QuizCreate, QuizWithAnswers } from '../types/api'
import { deleteRefs } from './courses'

interface StoredQuestion {
  id: number
  text: string
  order_index: number
  choices: { id: number; text: string; is_correct: boolean }[]
}

function sortedQuestions(questions: StoredQuestion[]): StoredQuestion[] {
  return [...(questions ?? [])].sort((a, b) => a.order_index - b.order_index || a.id - b.id)
}

function toQuizWithAnswers(data: Record<string, unknown>): QuizWithAnswers {
  return {
    id: data.id as number,
    lesson_id: data.lesson_id as number,
    title: (data.title as string) ?? '',
    passing_score: (data.passing_score as number) ?? 0,
    questions: sortedQuestions(data.questions as StoredQuestion[]),
  }
}

/** Question/choice ids only need to be unique inside the quiz and across quizzes (the game mixes them). */
function buildQuestions(quizId: number, input: QuizCreate): StoredQuestion[] {
  if (!input.title.trim()) throw new AppError(422, 'Title is required')
  if (input.questions.length === 0) throw new AppError(422, 'A quiz needs at least one question')
  input.questions.forEach((q, i) => {
    if (!q.text.trim()) throw new AppError(422, `Question ${i + 1} needs text`)
    if (q.choices.length < 2) throw new AppError(422, `Question ${i + 1} needs at least two choices`)
    if (q.choices.filter((c) => c.is_correct).length !== 1) {
      throw new AppError(422, `Question ${i + 1} must have exactly one correct choice`)
    }
  })
  if (input.passing_score < 0 || input.passing_score > 100) throw new AppError(422, 'Passing score must be 0–100')
  return input.questions.map((q, i) => {
    const questionId = quizId * 1000 + i + 1
    return {
      id: questionId,
      text: q.text,
      order_index: q.order_index,
      choices: q.choices.map((c, j) => ({ id: questionId * 100 + j + 1, text: c.text, is_correct: c.is_correct })),
    }
  })
}

export async function getLessonQuiz(lessonId: number): Promise<Quiz> {
  const lesson = await getDoc(doc(db, 'lessons', String(lessonId)))
  if (!lesson.exists()) notFound('Lesson')
  const quizId = lesson.data().quiz_id as number | null
  if (quizId == null) notFound('Quiz')
  return getQuizWithAnswers(quizId)
}

export async function getQuizWithAnswers(quizId: number): Promise<QuizWithAnswers> {
  const snap = await getDoc(doc(db, 'quizzes', String(quizId)))
  if (!snap.exists()) notFound('Quiz')
  return toQuizWithAnswers(snap.data())
}

export async function createLessonQuiz(lessonId: number, input: QuizCreate): Promise<Quiz> {
  const lessonRef = doc(db, 'lessons', String(lessonId))
  const id = await nextId('quizzes')
  const questions = buildQuestions(id, input)
  return runTransaction(db, async (tx) => {
    const lesson = await tx.get(lessonRef)
    if (!lesson.exists()) notFound('Lesson')
    if (lesson.data().quiz_id != null) throw new AppError(409, 'This lesson already has a quiz')
    const quiz = {
      id,
      lesson_id: lessonId,
      course_id: lesson.data().course_id as number,
      title: input.title,
      passing_score: input.passing_score,
      questions,
    }
    tx.set(doc(db, 'quizzes', String(id)), quiz)
    tx.update(lessonRef, { quiz_id: id })
    return toQuizWithAnswers(quiz)
  })
}

export async function updateQuiz(quizId: number, input: QuizCreate): Promise<Quiz> {
  await updateDoc(doc(db, 'quizzes', String(quizId)), {
    title: input.title,
    passing_score: input.passing_score,
    questions: buildQuestions(quizId, input),
  })
  return getQuizWithAnswers(quizId)
}

export async function deleteQuiz(quizId: number) {
  const snap = await getDoc(doc(db, 'quizzes', String(quizId)))
  if (!snap.exists()) notFound('Quiz')
  const attempts = await getDocs(query(collection(db, 'quiz_attempts'), where('quiz_id', '==', quizId)))
  await deleteRefs(attempts.docs.map((d) => d.ref))
  const batch = writeBatch(db)
  batch.delete(snap.ref)
  const lessonRef = doc(db, 'lessons', String(snap.data().lesson_id))
  if ((await getDoc(lessonRef)).exists()) batch.update(lessonRef, { quiz_id: null })
  await batch.commit()
}
