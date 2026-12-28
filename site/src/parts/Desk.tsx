import type { CSSProperties } from 'react'
import type { Desk as Colours } from '../room/looks'

/* A desktop in a theme's own colours (its colors.toml). The commands in it are real ones, and so is the answer. */
const CODE: [string, string][][] = [
  [['magenta', 'def '], ['blue', 'evening'], ['ink', '(case, hour):']],
  [['dim', '    # nobody needs noon in here']],
  [['magenta', '    if '], ['ink', 'hour '], ['cyan', '>= '], ['yellow', '23'], ['ink', ':']],
  [['magenta', '        return '], ['ink', 'case.'], ['blue', 'wear'], ['ink', '('], ['green', '"embers"'], ['ink', ')']],
  [['magenta', '    return '], ['ink', 'case.'], ['blue', 'wear'], ['ink', '('], ['green', '"today"'], ['ink', ')']],
]
export function Desk({ c, name, id, light }: { c: Colours; name: string; id: string; light: boolean }) {
  const v = Object.fromEntries(Object.entries(c).map(([k, x]) => [`--${k}`, `#${x}`])) as CSSProperties
  return (
    <div className="desk" style={v} role="img" aria-label={`A desktop in the ${name} theme`}>
      <div className="desk-top"><span className="desk-spots"><i className="on" /><i /><i /><i /></span><span>{name}</span><span className="desk-tray"><i /><i /><i /></span></div>
      <svg className="desk-hills" viewBox="0 0 800 460" preserveAspectRatio="none"><circle cx="196" cy="128" r="50" /><path d="M0 330 90 262l70 44 118-110 84 74 62-48 128 118 96-86 72 52 80-60v214H0Z" /><path d="M0 392l130-76 92 58 106-92 134 104 92-58 108 72 138-88v148H0Z" /><path d="M0 436l190-56 160 46 180-62 270 66v30H0Z" /></svg>
      <div className="desk-win back">{CODE.map((l, i) => <p key={i}><s>{i + 1}</s>{l.map(([k, w], j) => <span key={j} style={{ color: `var(--${k})` }}>{w}</span>)}</p>)}</div>
      <div className="desk-win front">
        <p><b>❯</b> omarchy theme set {id}</p>
        <p><b>❯</b> lumenaire omarchy status</p>
        <p className="out">Omarchy theme: {name} ({id}, {light ? 'light' : 'dark'})</p>
        <p className="out">Its case theme: omarchy-{id} (made from its colours)</p>
        <p className="out">The case shows it now.</p>
        <p className="desk-row">{(['red', 'yellow', 'green', 'cyan', 'blue', 'magenta'] as const).map((k) => <i key={k} style={{ background: `var(--${k})` }} />)}</p>
        <p><b>❯</b> <span className="caret" /></p>
      </div>
    </div>
  )
}
