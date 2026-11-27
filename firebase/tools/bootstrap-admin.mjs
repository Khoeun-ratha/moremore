/**
 * Creates the first super admin — once. The security rules allow a super_admin
 * profile only while config/bootstrap does not exist, and this script creates
 * that marker in the same write, so afterwards nobody can do it again.
 *
 *   ADMIN_EMAIL=... ADMIN_PASSWORD=... ADMIN_PHONE=+855... ADMIN_NAME="..." node bootstrap-admin.mjs
 */
import { createUserWithEmailAndPassword, signInWithEmailAndPassword } from 'firebase/auth'
import { doc, getDoc, serverTimestamp, writeBatch } from 'firebase/firestore'
import { connect, need } from './lib.mjs'

const email = need('ADMIN_EMAIL').trim().toLowerCase()
const password = need('ADMIN_PASSWORD')
const phone = need('ADMIN_PHONE').trim()
const name = process.env.ADMIN_NAME || 'Super Admin'
const { auth, db } = connect()

let cred
try {
  cred = await createUserWithEmailAndPassword(auth, email, password)
  console.log('created Firebase Auth account')
} catch (err) {
  if (err.code !== 'auth/email-already-in-use') throw err
  cred = await signInWithEmailAndPassword(auth, email, password)
  console.log('signed in to existing Firebase Auth account')
}
const uid = cred.user.uid

if ((await getDoc(doc(db, 'config', 'bootstrap'))).exists()) {
  const profile = await getDoc(doc(db, 'users', uid))
  console.log(`Already bootstrapped. This account's role: ${profile.exists() ? profile.data().role : '(no profile)'}`)
  process.exit(0)
}

const batch = writeBatch(db)
batch.set(doc(db, 'phones', phone), { uid, email })
batch.set(doc(db, 'users', uid), {
  id: uid,
  email,
  phone,
  full_name: name,
  role: 'super_admin',
  is_active: true,
  gender: null,
  avatar_url: null,
  created_at: serverTimestamp(),
})
batch.set(doc(db, 'config', 'bootstrap'), { uid })
await batch.commit()
console.log(`super admin ready (uid ${uid.slice(0, 6)}…)`)
process.exit(0)
