import type { Asked, AskBody } from './ask'

/** What a command of the engine answered. */
export interface Answer { code: number; out: string; err: string }
/** A message from the server's stream. */
export type Message = { type: string } & Record<string, unknown>

/** Everything the page can't do by itself. The tests and the pictures bring their own. */
export interface Link {
  run(args: string[]): Promise<Answer>
  /** The same, for a page that is going away: nobody hears the answer. */
  last(args: string[]): void
  /** Listens; the function returned stops it. `up` tells whether the stream is there. */
  listen(take: (m: Message) => void, up: (on: boolean) => void): () => void
  /** Which version of the app the server has; '' when it doesn't say. */
  version(): Promise<string>
  /** The page again, from the start. */
  reload(): void
  open(what: 'log' | 'design' | 'check' | 'hook'): Promise<boolean>
  /** Asks the daemon for its settings again; `sensors`: and looks once more at which sensors there are. */
  wakeDaemon(sensors?: boolean): void
  /** The conversation with the agent, and which agents there are. */
  asked(): Promise<Asked | null>
  ask(body: AskBody): Promise<{ ok: boolean; error?: string }>
  file(path: string): string
}

const json = { 'Content-Type': 'application/json' }

export const server: Link = {
  async run(args) {
    try {
      const r = await fetch('/api/run', { method: 'POST', headers: json, body: JSON.stringify({ args }) })
      const a = await r.json()
      return r.ok ? a : { code: -1, out: '', err: String(a.error ?? r.status) }
    } catch {
      return { code: -1, out: '', err: "Lumenaire's local server isn't answering" }
    }
  },
  last(args) { void fetch('/api/run', { method: 'POST', headers: json, body: JSON.stringify({ args }), keepalive: true }).catch(() => {}) },
  listen(take, up) {
    let s: EventSource, again: ReturnType<typeof setTimeout> | undefined
    const open = () => {
      s = new EventSource('/api/events')
      s.onopen = () => up(true)
      s.onmessage = (e) => take(JSON.parse(e.data))
      // The browser goes on trying, but not after an answer that isn't a stream, such as from another program on this port.
      s.onerror = () => { up(false); if (s.readyState === EventSource.CLOSED) { clearTimeout(again); again = setTimeout(open, 3000) } }
    }
    open()
    return () => { clearTimeout(again); s.close() }
  },
  async version() {
    try {
      const r = await fetch('/api/hello'), m = await r.json()
      return r.ok && m.app === 'lumenaire' ? String(m.version ?? '') : ''
    } catch {
      return ''
    }
  },
  reload() { location.reload() },
  async open(what) {
    try {
      const r = await fetch('/api/open', { method: 'POST', headers: json, body: JSON.stringify({ what }) })
      return (await r.json()).ok === true
    } catch {
      return false
    }
  },
  wakeDaemon(sensors = true) { void fetch('/api/daemon', { method: 'POST', headers: json, body: JSON.stringify(sensors ? {} : { only: 'daemon' }) }).catch(() => {}) },
  async asked() {
    try {
      const r = await fetch('/api/ask')
      return r.ok ? await r.json() : null
    } catch {
      return null
    }
  },
  async ask(body) {
    try {
      return await (await fetch('/api/ask', { method: 'POST', headers: json, body: JSON.stringify(body) })).json()
    } catch {
      return { ok: false, error: "Lumenaire's local server isn't answering." }
    }
  },
  file: (path) => `/api/file?path=${encodeURIComponent(path)}`,
}

/** The engine is there, and the one program it can't do without isn't. */
export const noJq = (a: Answer) => a.code === 127 && /\bjq\b/.test(a.err)

/** The engine's answer to a command with --json, or null when it isn't an object or list. */
export function reply(out: string): any {
  try {
    const v = JSON.parse(out)
    return v && typeof v === 'object' ? v : null
  } catch {
    return null
  }
}
