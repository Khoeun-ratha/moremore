import { collection, doc, getDoc, getDocs, updateDoc } from 'firebase/firestore'
import { db, iso, notFound, paginate } from '../firebase'
import type { Feedback, FeedbackStatus, FeedbackType, Page } from '../types/api'
import { listUsers, toUser } from './users'

export interface FeedbackListParams {
  q?: string
  type?: FeedbackType
  status?: FeedbackStatus
  page?: number
  page_size?: number
}

function toFeedback(id: string, f: Record<string, unknown>, user: { full_name: string; email: string }): Feedback {
  return {
    id,
    type: f.type as FeedbackType,
    subject: (f.subject as string) ?? '',
    message: (f.message as string) ?? '',
    status: (f.status as FeedbackStatus) ?? 'new',
    created_at: iso(f.created_at),
    user_id: f.user_id as string,
    user_full_name: user.full_name,
    user_email: user.email,
  }
}

export async function listFeedback(params: FeedbackListParams): Promise<Page<Feedback>> {
  const [snap, users] = await Promise.all([getDocs(collection(db, 'feedback')), listUsers()])
  const userMap = new Map(users.map((u) => [u.id, u]))
  let items = snap.docs
    .filter((d) => userMap.has(d.data().user_id))
    .map((d) => toFeedback(d.id, d.data(), userMap.get(d.data().user_id)!))
  if (params.type) items = items.filter((f) => f.type === params.type)
  if (params.status) items = items.filter((f) => f.status === params.status)
  if (params.q) {
    const n = params.q.toLowerCase()
    items = items.filter((f) =>
      [f.subject, f.message, f.user_full_name, f.user_email].some((v) => v.toLowerCase().includes(n)),
    )
  }
  items.sort((a, b) => b.created_at.localeCompare(a.created_at))
  return paginate(items, params.page, params.page_size)
}

export async function getFeedback(id: string): Promise<Feedback> {
  const snap = await getDoc(doc(db, 'feedback', id))
  if (!snap.exists()) notFound('Feedback')
  const user = await getDoc(doc(db, 'users', snap.data().user_id as string))
  if (!user.exists()) notFound('Feedback')
  return toFeedback(snap.id, snap.data(), toUser(user.data()))
}

export async function updateFeedbackStatus(id: string, status: FeedbackStatus): Promise<Feedback> {
  await updateDoc(doc(db, 'feedback', id), { status })
  return getFeedback(id)
}
