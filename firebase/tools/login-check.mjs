/** Quick live check: signs in as ADMIN_EMAIL and prints the profile role. */
import { signInWithEmailAndPassword, signOut } from 'firebase/auth'
import { doc, getDoc } from 'firebase/firestore'
import { connect, need } from './lib.mjs'

const { auth, db } = connect()
try {
  await signInWithEmailAndPassword(auth, need('ADMIN_EMAIL').trim().toLowerCase(), 'definitely-wrong-pass')
  console.log('FAIL  wrong password was accepted')
} catch (e) {
  console.log(`PASS  wrong password rejected (${e.code})`)
}
const { user } = await signInWithEmailAndPassword(auth, need('ADMIN_EMAIL').trim().toLowerCase(), need('ADMIN_PASSWORD'))
console.log('PASS  correct password signs in')
const profile = await getDoc(doc(db, 'users', user.uid))
console.log(`PASS  profile found: role=${profile.data().role}, active=${profile.data().is_active}`)
await signOut(auth)
console.log('PASS  signed out')
process.exit(0)
