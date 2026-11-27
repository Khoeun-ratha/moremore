/** Deletes leftover courses whose title starts with a test prefix (default "UI Test Course"). */
import { createPinia, setActivePinia } from 'pinia'
import { useAuthStore } from '../src/stores/auth'
import { allCourses, deleteCourse } from '../src/api/courses'

setActivePinia(createPinia())
const auth = useAuthStore()
await auth.login(process.env.LOGIN_EMAIL!, process.env.LOGIN_PASSWORD!)
const prefix = process.env.PREFIX ?? 'UI Test Course'
for (const c of await allCourses()) {
  if (c.title.startsWith(prefix)) {
    await deleteCourse(c.id)
    console.log(`deleted leftover "${c.title}"`)
  }
}
console.log(`courses now: ${(await allCourses()).length}`)
await auth.logout()
process.exit(0)
