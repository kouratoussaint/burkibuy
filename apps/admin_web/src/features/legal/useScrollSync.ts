import { type RefObject, useEffect, useRef } from 'react'
import { type LegalChunk, mapPosition } from './legalChunks'

/** Hauteur de chaque morceau dans la zone de texte, mesurée sur une copie invisible aux mêmes dimensions. */
function areaMarks(area: HTMLTextAreaElement, chunks: LegalChunk[]): number[] {
  const style = getComputedStyle(area)
  const copy = document.createElement('div')
  copy.style.cssText = `position:absolute;visibility:hidden;top:0;left:-9999px;box-sizing:border-box;white-space:pre-wrap;overflow-wrap:break-word;width:${area.clientWidth}px;padding:${style.padding};font:${style.font};line-height:${style.lineHeight};letter-spacing:${style.letterSpacing}`
  const spans = chunks.map((c, i) => {
    const end = chunks[i + 1]?.start ?? area.value.length
    const span = document.createElement('span')
    span.textContent = area.value.slice(c.start, end)
    copy.append(span)
    return span
  })
  document.body.append(copy)
  const marks = spans.map((s) => s.offsetTop)
  copy.remove()
  return [0, ...marks, area.scrollHeight]
}

/** L'aperçu suit la zone de texte quand on défile ou qu'on écrit, et inversement. */
export function useScrollSync(area: RefObject<HTMLTextAreaElement | null>, view: RefObject<HTMLDivElement | null>, chunks: LegalChunk[]) {
  // Le défilement provoqué par l'autre côté ne doit pas répondre.
  const leader = useRef<'write' | 'read' | null>(null)
  const timer = useRef<number | undefined>(undefined)
  const marks = useRef<{ width: number; list: number[] } | null>(null)

  const follow = (from: 'write' | 'read') => {
    const a = area.current
    const v = view.current
    if (!a || !v || a.clientHeight === 0 || v.clientHeight === 0) return
    if (leader.current && leader.current !== from) return
    leader.current = from
    window.clearTimeout(timer.current)
    timer.current = window.setTimeout(() => (leader.current = null), 120)
    if (marks.current?.width !== a.clientWidth) marks.current = { width: a.clientWidth, list: areaMarks(a, chunks) }
    const write = marks.current.list
    const top = v.getBoundingClientRect().top - v.scrollTop
    const read = [0, ...[...v.children].map((c) => c.getBoundingClientRect().top - top), v.scrollHeight]
    const [src, dst, m, n] = from === 'write' ? [a, v, write, read] : [v, a, read, write]
    const max = src.scrollHeight - src.clientHeight
    // Le repère glisse du haut vers le bas de l'écran : le début et la fin tombent juste des deux côtés.
    const part = max > 0 ? src.scrollTop / max : 0
    dst.scrollTop = mapPosition(m, n, src.scrollTop + part * src.clientHeight) - part * dst.clientHeight
  }
  const latest = useRef(follow)
  useEffect(() => {
    latest.current = follow
  })
  useEffect(() => {
    marks.current = null
    latest.current('write')
  }, [chunks])
  useEffect(() => () => window.clearTimeout(timer.current), [])
  return { onWrite: () => follow('write'), onRead: () => follow('read') }
}
