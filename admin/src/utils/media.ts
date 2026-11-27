// Course covers and sample files are served by Firebase Hosting at /media. Same origin
// in production; set VITE_MEDIA_ORIGIN (e.g. https://more-more-a4ee3.web.app) for local dev.
const ORIGIN = (import.meta.env.VITE_MEDIA_ORIGIN as string | undefined) ?? ''

/** Resolves a relative media path (e.g. "/media/videos/x.mp4") to an absolute URL. */
export function mediaUrl(path: string | null | undefined): string {
  if (!path) return ''
  if (/^https?:\/\//.test(path)) return path
  return `${ORIGIN}${path}`
}
