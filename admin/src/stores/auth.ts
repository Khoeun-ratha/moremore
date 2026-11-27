import { defineStore } from 'pinia'
import { onAuthStateChanged, signInWithEmailAndPassword, signOut } from 'firebase/auth'
import { doc, getDoc, serverTimestamp, writeBatch } from 'firebase/firestore'
import { AppError, auth, db } from '../firebase'
import type { User } from '../types/api'
import { toUser } from '../api/users'

/** Resolves once Firebase has restored (or not) the persisted session after a page load. */
const authReady = new Promise<void>((resolve) => {
  const stop = onAuthStateChanged(auth, () => {
    stop()
    resolve()
  })
})

export const useAuthStore = defineStore('auth', {
  state: () => ({
    user: null as User | null,
  }),

  getters: {
    isAuthenticated: (state) => !!state.user,
    isAdmin: (state) => state.user?.role === 'admin' || state.user?.role === 'super_admin',
    isSuperAdmin: (state) => state.user?.role === 'super_admin',
  },

  actions: {
    async login(email: string, password: string) {
      try {
        await signInWithEmailAndPassword(auth, email.trim(), password)
      } catch (err) {
        const code = (err as { code?: string }).code ?? ''
        if (['auth/invalid-credential', 'auth/wrong-password', 'auth/user-not-found', 'auth/invalid-email'].includes(code)) {
          throw new AppError(401, 'Incorrect email or password')
        }
        if (code === 'auth/too-many-requests') throw new AppError(429, 'Too many attempts. Please try again later')
        if (code === 'auth/user-disabled') throw new AppError(403, 'Account is disabled')
        throw err
      }
      await this.fetchCurrentUser()
      if (!this.user) await this.claimSuperAdmin()
      if (!this.user) {
        await this.logout()
        throw new AppError(401, 'This account no longer exists')
      }
      if (!this.user.is_active) {
        await this.logout()
        throw new AppError(403, 'Account is disabled')
      }
    },

    /**
     * First login of a super admin whose sign-in account was added in the Firebase
     * console: creates the profile. The security rules only allow this while a
     * one-time claim for exactly this email is switched on, so for anyone else it
     * is simply denied (and they get "account no longer exists").
     */
    async claimSuperAdmin() {
      const current = auth.currentUser
      if (!current?.email) return
      const phoneKey = `admin-${current.uid.slice(0, 8)}`
      const batch = writeBatch(db)
      batch.set(doc(db, 'phones', phoneKey), { uid: current.uid, email: current.email })
      batch.set(doc(db, 'users', current.uid), {
        id: current.uid,
        email: current.email,
        phone: phoneKey,
        full_name: 'Super Admin',
        role: 'super_admin',
        is_active: true,
        gender: null,
        avatar_url: null,
        created_at: serverTimestamp(),
      })
      try {
        await batch.commit()
        await this.fetchCurrentUser()
      } catch {
        // Not allowed to claim — the caller reports the account as missing.
      }
    },

    async fetchCurrentUser() {
      const uid = auth.currentUser?.uid
      if (!uid) {
        this.user = null
        return
      }
      const snap = await getDoc(doc(db, 'users', uid))
      this.user = snap.exists() ? toUser(snap.data()) : null
    },

    async logout() {
      this.user = null
      await signOut(auth)
    },

    /** Restores the profile for a session Firebase kept from a previous visit. */
    async restoreSession() {
      await authReady
      try {
        await this.fetchCurrentUser()
        if (this.user && !this.user.is_active) await this.logout()
      } catch {
        // Offline or rules denied (deactivated): treat as signed out.
        this.user = null
      }
    },
  },
})
