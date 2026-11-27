import { AppError } from '../firebase'
import type { FileUploadResult } from '../types/api'

export type FileKind = 'video' | 'pdf' | 'image'

const CLOUD_NAME = import.meta.env.VITE_CLOUDINARY_CLOUD_NAME as string | undefined
const UPLOAD_PRESET = import.meta.env.VITE_CLOUDINARY_UPLOAD_PRESET as string | undefined
const RESOURCE_TYPE: Record<FileKind, string> = { video: 'video', pdf: 'raw', image: 'image' }
const ALLOWED: Record<FileKind, string[]> = {
  video: ['mp4', 'mov', 'webm', 'mkv'],
  pdf: ['pdf'],
  image: ['jpg', 'jpeg', 'png', 'webp', 'gif'],
}

/**
 * Firebase Storage needs the paid Blaze plan, so uploads go straight from the
 * browser to Cloudinary's free tier using an *unsigned upload preset*
 * (Cloudinary console → Settings → Upload → Add upload preset → Signing mode: Unsigned).
 * Without it configured, paste a public URL into the field instead.
 */
export async function uploadFile(kind: FileKind, file: File): Promise<FileUploadResult> {
  if (!CLOUD_NAME || !UPLOAD_PRESET) {
    throw new AppError(
      503,
      'File upload is not set up (free plan has no Firebase Storage). Paste a public link instead, or configure Cloudinary.',
    )
  }
  const ext = file.name.split('.').pop()?.toLowerCase() ?? ''
  if (!ALLOWED[kind].includes(ext)) throw new AppError(400, `.${ext} files are not allowed for ${kind}`)
  const form = new FormData()
  form.append('file', file)
  form.append('upload_preset', UPLOAD_PRESET)
  form.append('folder', `moremore/${kind}s`)
  const resp = await fetch(`https://api.cloudinary.com/v1_1/${CLOUD_NAME}/${RESOURCE_TYPE[kind]}/upload`, {
    method: 'POST',
    body: form,
  })
  const body = await resp.json()
  if (!resp.ok) throw new AppError(resp.status, body?.error?.message ?? 'Upload failed')
  return { url: body.secure_url, filename: file.name, kind, size_bytes: file.size }
}
