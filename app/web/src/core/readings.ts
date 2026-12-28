import type { App } from './app'
import type { Message } from './api'
import type { Json } from './types'

export interface FanGroup { id: string; label: string; rpms: number[]; avg: number }

/** What the server reads for the page: the Lian Li daemon's telemetry and the PC's own temperatures. */
export class Readings {
  state: 'connecting' | 'online' | 'offline' = 'connecting'
  everOnline = false
  devices: Json[] = []
  config: Json = null
  telemetry: Json = null
  coolant: number | null = null
  coolantAt = 0
  cpu: number | null = null
  gpu: number | null = null
  gpuLoad: number | null = null
  gpuWatts: number | null = null
  sources: Json = null

  constructor(private app: App) {}

  take(m: Message) {
    if (m.type === 'sources') this.sources = m.sources
    else if (m.type === 'sensors') {
      const v = (k: string) => (typeof m[k] === 'number' ? (m[k] as number) : null)
      this.cpu = v('cpu'); this.gpu = v('gpu'); this.gpuLoad = v('load'); this.gpuWatts = v('watts')
    } else if (m.type === 'daemon') {
      if (m.state) {
        this.state = m.state as typeof this.state
        if (this.state === 'online') this.everOnline = true
        else this.telemetry = null
      } else if (m.method === 'ListDevices') this.devices = m.data as Json[]
      else if (m.method === 'GetConfig') this.config = m.data
      else if (m.method === 'GetTelemetry') {
        this.telemetry = m.data
        const pump = this.pumpId, temps = this.telemetry.coolant_temps ?? {}
        const c = pump ? temps[pump] : Object.values(temps)[0]
        if (typeof c === 'number') { this.coolant = c; this.coolantAt = Date.now() }
      }
    }
  }
  get pumpId(): string | null { return this.app.engine.profile?.pump_device || this.sources?.coolant?.device_id || this.devices.find((d) => d?.has_pump)?.device_id || null }
  get pumpRpm(): number | null {
    const r = this.pumpId ? this.telemetry?.fan_rpms?.[this.pumpId] : null
    return Array.isArray(r) && r.length ? Number(r[r.length - 1]) : null
  }
  get coolantAge(): number | null { return this.coolantAt ? Math.max(0, Math.floor((Date.now() - this.coolantAt) / 1000)) : null }
  private generic(d: Json, count = 0) {
    const n = Number(d?.fan_count) > 0 ? Number(d.fan_count) : count
    return d?.has_fan && n > 0 ? `${n}-fan ${/LCD/i.test(d.name || '') ? 'LCD ' : ''}group` : String(d?.name || '')
  }
  label(id: string) {
    const own = this.app.engine.status?.labels?.[id], d = this.devices.find((x) => x?.device_id === id)
    return own || (d && this.generic(d)) || (id.startsWith('wireless:') ? `Wireless device ${id.slice(9).toLowerCase()}` : id)
  }
  get fans(): FanGroup[] {
    const rpms = this.telemetry?.fan_rpms ?? {}
    const ids = this.devices.length ? this.devices.filter((d) => d?.family === 'Tlv2Led' && !d.wireless_group_mac).map((d) => String(d.device_id)) : Object.keys(rpms)
    const seen: Record<string, number> = {}
    return ids.filter((id) => id.startsWith('wireless:') && rpms[id]?.length).map((id) => {
      const r = rpms[id].map(Number), d = this.devices.find((x) => x?.device_id === id)
      let label = this.app.engine.status?.labels?.[id] || (d ? this.generic(d, r.length) : `${r.length}-fan group`)
      seen[label] = (seen[label] ?? 0) + 1
      if (seen[label] > 1) label += ` ${seen[label]}`
      return { id, label, rpms: r, avg: Math.round(r.reduce((a: number, b: number) => a + b, 0) / r.length) }
    })
  }
  /** Lights the daemon should have and can't reach. */
  get missing() {
    if (!this.devices.length) return []
    const here = new Set(this.devices.map((d) => d?.device_id))
    return ((this.config?.rgb ?? []) as string[]).filter((id) => String(id).startsWith('wireless:') && !here.has(id)).map((id) => this.label(id))
  }
  get lcds(): { have: number; want: number } | null {
    return this.config ? { have: this.devices.filter((d) => d?.has_lcd).length, want: this.config.lcds?.length ?? 0 } : null
  }
  playing(serial: string): string {
    const d = this.devices.find((x) => x?.serial === serial)
    const l = (this.config?.lcds ?? []).find((x: Json) => x.serial === serial || (d && (x.serial === d.device_id || x.serial === `serial:${d.device_id}`)))
    return l?.path ? String(l.path) : ''
  }
  get alert(): Json { return this.config?.thermal_alert ?? this.app.engine.status?.alert ?? null }
}
