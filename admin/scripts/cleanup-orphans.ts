/** Removes profiles whose sign-in account no longer exists (here: the first admin,
 *  deleted in the Firebase console), using the website's own delete-user code. */
import { createPinia, setActivePinia } from 'pinia'
import { useAuthStore } from '../src/stores/auth'
import { deleteUser, listUsers } from '../src/api/users'

setActivePinia(createPinia())
const auth = useAuthStore()
await auth.login(process.env.LOGIN_EMAIL!, process.env.LOGIN_PASSWORD!)
const orphanEmails = (process.env.ORPHAN_EMAILS ?? '').split(',').filter(Boolean)
for (const u of await listUsers()) {
  if (orphanEmails.includes(u.email)) {
    await deleteUser(u.id)
    console.log(`removed leftover profile ${u.id.slice(0, 6)}… (${u.role})`)
  }
}
console.log('profiles now:', (await listUsers()).map((u) => u.role).join(', '))
await auth.logout()
process.exit(0)
