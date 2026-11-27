import { collection, doc, getDoc, getDocs, query, where } from 'firebase/firestore'
import { db, iso, notFound, paginate } from '../firebase'
import type { Certificate, Page } from '../types/api'
import { allCourses, toCourse } from './courses'
import { listUsers, toUser } from './users'

export interface CertificateListParams {
  q?: string
  user_id?: string
  course_id?: number
  page?: number
  page_size?: number
}

function toCertificate(
  id: string,
  c: Record<string, unknown>,
  user: { full_name: string; email: string },
  course: { title: string },
): Certificate {
  return {
    id,
    course_id: c.course_id as number,
    course_title: course.title,
    user_id: c.user_id as string,
    user_full_name: user.full_name,
    user_email: user.email,
    certificate_number: c.certificate_number as string,
    issued_at: iso(c.issued_at),
  }
}

export async function listCertificates(params: CertificateListParams): Promise<Page<Certificate>> {
  const certQuery = params.user_id
    ? query(collection(db, 'certificates'), where('user_id', '==', params.user_id))
    : collection(db, 'certificates')
  const [snap, users, courses] = await Promise.all([getDocs(certQuery), listUsers(), allCourses()])
  const userMap = new Map(users.map((u) => [u.id, u]))
  const courseMap = new Map(courses.map((c) => [c.id, c]))
  let certs = snap.docs
    .filter((d) => userMap.has(d.data().user_id) && courseMap.has(d.data().course_id))
    .map((d) => toCertificate(d.id, d.data(), userMap.get(d.data().user_id)!, courseMap.get(d.data().course_id)!))
  if (params.course_id) certs = certs.filter((c) => c.course_id === params.course_id)
  if (params.q) {
    const n = params.q.toLowerCase()
    certs = certs.filter((c) =>
      [c.certificate_number, c.user_full_name, c.user_email, c.course_title].some((v) => v.toLowerCase().includes(n)),
    )
  }
  certs.sort((a, b) => b.issued_at.localeCompare(a.issued_at))
  return paginate(certs, params.page, params.page_size)
}

export async function getCertificate(id: string): Promise<Certificate> {
  const snap = await getDoc(doc(db, 'certificates', id))
  if (!snap.exists()) notFound('Certificate')
  const c = snap.data()
  const [user, course] = await Promise.all([
    getDoc(doc(db, 'users', c.user_id as string)),
    getDoc(doc(db, 'courses', String(c.course_id))),
  ])
  if (!user.exists() || !course.exists()) notFound('Certificate')
  return toCertificate(snap.id, c, toUser(user.data()), toCourse(course.data()))
}
