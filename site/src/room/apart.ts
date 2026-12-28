import { InstancedBufferAttribute, InstancedMesh, Float32BufferAttribute, type BufferGeometry, type Group, type InstancedBufferGeometry, type Mesh, type RawShaderMaterial, type Vector3 } from 'three'
import type { CasePlan } from '@stage/plan'
import { Spring } from '@stage/room/rig'

/* The case, taken apart. Every piece knows which part it is of, and the parts come out of the case towards you.
   The light goes on as if they were still in their place. */

/** The parts, how far each comes out, and what belongs to it. */
const PARTS: { roles: string[]; out: number }[] = [
  { roles: ['fans.side'], out: 150 }, { roles: ['fans.bottom'], out: 190 }, { roles: ['fans.top'], out: 150 }, { roles: ['pump.ring', 'screen.pump'], out: 330 },
  { roles: ['ram'], out: 210 }, { roles: ['gpu'], out: 400 }, { roles: ['strimer.atx24', 'strimer.gpu'], out: 270 }, { roles: ['screen.main.ring', 'screen.main'], out: 250 },
]
const N = PARTS.length + 1

export class Apart {
  private lift = { value: new Float32Array(N) }
  private springs = PARTS.map(() => new Spring(0, 0, 46, 11))
  private ups: { value: { value: number }; part: number }[] = []

  constructor(plan: CasePlan, group: Group) {
    const rects = PARTS.map((p) => plan.hits.filter((h) => p.roles.includes(h.id)).map((h) => [h.x - plan.w / 2, plan.h / 2 - h.y - h.h, h.x + h.w - plan.w / 2, plan.h / 2 - h.y]))
    /** The part that all of these places lie in. */
    const inPart = (at: [number, number][]) => { for (const m of [3, 9]) { const i = rects.findIndex((r) => r.some((q) => at.every(([x, y]) => x >= q[0] - m && y >= q[1] - m && x <= q[2] + m && y <= q[3] + m))); if (i >= 0) return i + 1 } return 0 }
    const roleOf = (role: string) => PARTS.findIndex((p) => p.roles.includes(role)) + 1
    const done = new Set<RawShaderMaterial>(), TO = 'gl_Position = projectionMatrix * viewMatrix * modelMatrix * '
    const patch = (m: RawShaderMaterial, what: string, moved: string) => {
      if (done.has(m)) return
      done.add(m)
      const at = m.vertexShader.lastIndexOf(TO)
      if (at < 0) throw new Error('The shaders of the case have changed')
      m.vertexShader = m.vertexShader.slice(0, at).replace('void main() {', `${what}\nvoid main() {`) + `${TO}vec4(${moved}, 1.); }`; m.needsUpdate = true
    }
    const HAS = `in float part; uniform float lift[${N}];`
    for (const o of [...group.children] as Mesh[]) {
      const m = o.material as RawShaderMaterial, g = o.geometry as BufferGeometry
      if (o instanceof InstancedMesh) {
        const own = new Float32Array(o.count), lcd = plan.fans.filter((f) => f.lcd).length === o.count, fans = plan.fans.filter((f) => f.lcd === lcd)
        fans.forEach((f, i) => { own[i] = inPart([[f.x + f.size / 2 - plan.w / 2, plan.h / 2 - f.y - f.size / 2]]) })
        g.setAttribute('part', new InstancedBufferAttribute(own, 1)); patch(m, HAS, 'p.xyz + vec3(0., 0., lift[int(part + .5)])'); m.uniforms.lift = this.lift
      } else if (g.getAttribute('skin')) {
        const p = g.getAttribute('position'), own = new Float32Array(p.count)
        for (let i = 0; i < p.count; i += 3) {
          const at = [0, 1, 2].map((k) => [p.getX(i + k), p.getY(i + k)] as [number, number]), deep = Math.max(p.getZ(i), p.getZ(i + 1), p.getZ(i + 2))
          own.fill(deep > -48 ? inPart(at) : 0, i, i + 3)
        }
        g.setAttribute('part', new Float32BufferAttribute(own, 1)); patch(m, HAS, 'p.xyz + vec3(0., 0., lift[int(part + .5)])'); m.uniforms.lift = this.lift
      } else if (g.getAttribute('seg')) {
        const own: number[] = []
        for (const l of plan.lines) for (let i = 0, n = l.fine ? l.fine.length / 4 : l.n; i < n; i++) own.push(roleOf(l.role))
        ;(g as InstancedBufferGeometry).setAttribute('part', new InstancedBufferAttribute(new Float32Array(own), 1)); patch(m, HAS, 'p + vec3(0., 0., lift[int(part + .5)])'); m.uniforms = { ...m.uniforms, lift: this.lift }
      } else if (m.uniforms.place) {
        const at = m.uniforms.place.value as Vector3, s = plan.screens.find((q) => Math.abs(q.x + q.w / 2 - plan.w / 2 - at.x) < 1 && Math.abs(plan.h / 2 - q.y - q.h / 2 - at.y) < 1), up = { value: 0 }
        patch(m, 'uniform float up;', 'P + vec3(0., 0., up)'); m.uniforms.up = up
        if (s) this.ups.push({ value: up, part: s.role.startsWith('screen.fan') ? inPart([[at.x, at.y]]) : roleOf(s.role) })
      }
    }
  }
  /** `much`: 0 whole, 1 apart. The parts that are named come out further. */
  step(much: number, named: string[] | null, dt: number, still: boolean) {
    let on = false
    PARTS.forEach((p, i) => {
      const s = this.springs[i]; s.to = much * p.out * (named?.some((r) => p.roles.includes(r)) ? 1.3 : 1)
      if (still) s.jump(); else if (!s.still) { s.step(dt); on = true }
      this.lift.value[i + 1] = s.x
    })
    for (const u of this.ups) u.value.value = u.part ? this.lift.value[u.part] : 0
    return on
  }
}
