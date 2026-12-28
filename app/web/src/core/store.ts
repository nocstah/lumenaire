import { useRef, useSyncExternalStore } from 'react'

/** Something that changes. Its fields are plain and written by its own methods;
 *  `changed` tells whoever listens once per turn, however many fields moved. */
export class Emitter {
  private listeners = new Set<() => void>()
  private told = false
  /** Goes up with every change, so that a value read twice in between is read once. */
  version = 0
  readonly subscribe = (f: () => void) => {
    this.listeners.add(f)
    return () => void this.listeners.delete(f)
  }
  readonly changed = () => {
    this.version += 1
    if (this.told) return
    this.told = true
    queueMicrotask(() => {
      this.told = false
      this.version += 1
      for (const f of [...this.listeners]) f()
    })
  }
}

/** A value read from an emitter: the component draws again only when it is another one. */
export function useRead<S extends Emitter, T>(source: S, read: (s: S) => T, same: (a: T, b: T) => boolean = Object.is): T {
  const last = useRef<{ v: T; at: number; read: unknown } | null>(null)
  const get = () => {
    const l = last.current, at = source.version
    if (l && l.at === at && l.read === read) return l.v
    const now = read(source), v = l && same(l.v, now) ? l.v : now
    last.current = { v, at, read }
    return v
  }
  return useSyncExternalStore(source.subscribe, get)
}

/** For a value put together on the spot. */
export const alike = (a: unknown, b: unknown) => a === b || JSON.stringify(a) === JSON.stringify(b)

/** One timer that is set, set again, or dropped. */
export class Timer {
  private id: ReturnType<typeof setTimeout> | null = null
  constructor(private ms: number, private f: () => void) {}
  get running() { return this.id !== null }
  restart(ms = this.ms) {
    this.stop()
    this.id = setTimeout(() => { this.id = null; this.f() }, ms)
  }
  start() { if (!this.running) this.restart() }
  stop() {
    if (this.id !== null) clearTimeout(this.id)
    this.id = null
  }
}

export const now = () => Date.now() / 1000
