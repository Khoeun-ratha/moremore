import { FirebaseError } from 'firebase/app'
import { AppError } from '../firebase'

/** Turns data-layer errors into the message the admin sees. */
export function extractErrorMessage(error: unknown, fallback: string): string {
  if (error instanceof AppError) return error.message
  if (error instanceof FirebaseError) {
    if (error.code === 'permission-denied' || error.code === 'firestore/permission-denied') {
      return 'You are not authorized to do that.'
    }
    if (error.code === 'unavailable' || error.code === 'auth/network-request-failed') {
      return 'Could not reach the server. Check your connection and try again.'
    }
    if (error.code === 'auth/too-many-requests') return 'Too many attempts. Please try again later.'
  }
  return fallback
}
