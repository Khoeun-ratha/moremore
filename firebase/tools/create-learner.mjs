/** Registers a learner exactly like the app does (Auth account + profile + phone claim). */
import { createUserWithEmailAndPassword } from 'firebase/auth'
import { doc, serverTimestamp, writeBatch } from 'firebase/firestore'
import { connect, need } from './lib.mjs'

const email = need('LEARNER_EMAIL').trim().toLowerCase()
const phone = need('LEARNER_PHONE').trim()
const { auth, db } = connect()
const { user } = await createUserWithEmailAndPassword(auth, email, need('LEARNER_PASSWORD'))
const b = writeBatch(db)
b.set(doc(db, 'phones', phone), { uid: user.uid, email })
b.set(doc(db, 'users', user.uid), {
  id: user.uid, email, phone, full_name: process.env.LEARNER_NAME || 'Demo Learner', role: 'user',
  is_active: true, gender: null, avatar_url: null, created_at: serverTimestamp(),
})
await b.commit()
console.log('learner created')
process.exit(0)
