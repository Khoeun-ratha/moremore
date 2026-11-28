import { collection, deleteDoc, doc, getDoc, getDocs } from 'firebase/firestore'
import { db, iso, notFound, paginate, round2 } from '../firebase'
import type { GameAttemptAdmin, LeaderboardEntry, Page } from '../types/api'
import { allCourses } from './courses'
import { listUsers } from './users'

export interface GameAttemptListParams {
  q?: string
  page?: number
  page_size?: number
}

interface Attempt {
  id: string
  user_id: string
  course_id: number | null
  mode: string
  points: number
  score: number
  total: number
  submitted_at: string
}

async function allAttempts(): Promise<Attempt[]> {
  const snap = await getDocs(collection(db, 'game_attempts'))
  return snap.docs.map((d) => {
    const a = d.data()
    return {
      id: d.id,
      user_id: a.user_id as string,
      course_id: (a.course_id as number | null) ?? null,
      mode: (a.mode as string | undefined) ?? 'quick',
      // Rounds played before points existed count 100 per correct answer.
      points: (a.points as number | undefined) ?? (a.score as number) * 100,
      score: a.score as number,
      total: a.total as number,
      submitted_at: iso(a.submitted_at),
    }
  })
}

export async function listGameAttempts(params: GameAttemptListParams): Promise<Page<GameAttemptAdmin>> {
  const [attempts, users, courses] = await Promise.all([allAttempts(), listUsers(), allCourses()])
  const userMap = new Map(users.map((u) => [u.id, u]))
  const courseMap = new Map(courses.map((c) => [c.id, c]))
  let rows = attempts.filter((a) => userMap.has(a.user_id))
  if (params.q) {
    const n = params.q.toLowerCase()
    rows = rows.filter((a) => {
      const u = userMap.get(a.user_id)!
      return u.full_name.toLowerCase().includes(n) || u.email.toLowerCase().includes(n)
    })
  }
  rows.sort((a, b) => b.submitted_at.localeCompare(a.submitted_at))
  const page = paginate(rows, params.page, params.page_size)
  return {
    ...page,
    items: page.items.map((a) => {
      const u = userMap.get(a.user_id)!
      return {
        ...a,
        user_full_name: u.full_name,
        user_email: u.email,
        course_title: a.course_id != null ? (courseMap.get(a.course_id)?.title ?? null) : null,
        percentage: a.total ? round2((a.score / a.total) * 100) : 0,
      }
    }),
  }
}

export async function deleteGameAttempt(id: string) {
  const ref = doc(db, 'game_attempts', id)
  if (!(await getDoc(ref)).exists()) notFound('Game attempt')
  await deleteDoc(ref)
}

/** Each player's single best round, by points, then correct answers, then who set it first (same as the app). */
export async function getLeaderboard(limit = 5): Promise<LeaderboardEntry[]> {
  const [attempts, users] = await Promise.all([allAttempts(), listUsers()])
  const userMap = new Map(users.map((u) => [u.id, u]))
  const key = (a: Attempt) => [-a.points, -a.score, a.submitted_at] as const
  const better = (a: Attempt, b: Attempt) => {
    const [x, y] = [key(a), key(b)]
    return x[0] - y[0] || x[1] - y[1] || x[2].localeCompare(y[2])
  }
  const best = new Map<string, Attempt>()
  for (const a of attempts) {
    if (a.total <= 0 || !userMap.has(a.user_id)) continue
    const cur = best.get(a.user_id)
    if (!cur || better(a, cur) < 0) best.set(a.user_id, a)
  }
  return [...best.values()]
    .sort(better)
    .slice(0, limit)
    .map((a, i) => ({
      rank: i + 1,
      user_id: a.user_id,
      full_name: userMap.get(a.user_id)!.full_name,
      points: a.points,
      score: a.score,
      total: a.total,
      percentage: round2((a.score / a.total) * 100),
      achieved_at: a.submitted_at,
    }))
}
