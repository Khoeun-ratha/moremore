/** Signs in through the admin website's own login code (stores/auth.ts) — the
 *  same thing the Sign in button does, including the first-login admin claim. */
import { createPinia, setActivePinia } from 'pinia'
import { useAuthStore } from '../src/stores/auth'

setActivePinia(createPinia())
const auth = useAuthStore()
await auth.login(process.env.LOGIN_EMAIL!, process.env.LOGIN_PASSWORD!)
console.log(`signed in: role=${auth.user?.role}, active=${auth.user?.is_active}, isAdmin=${auth.isAdmin}`)
await auth.logout()
process.exit(0)
