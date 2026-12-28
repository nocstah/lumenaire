import { Strip } from '@app/ui/Strip'
import { useRef, type KeyboardEvent } from 'react'
import { useStage } from './stage'

export interface Choice { id: string; name: string; light: Parameters<typeof Strip>[0]['light'] }
/** A row to choose one from, each shown as the light it is. The arrow keys go through it. */
export function Choices({ label, all, value, onChange, className = '', n = 18, children }: { label: string; all: Choice[]; value: string; onChange: (id: string) => void; className?: string; n?: number; children?: (c: Choice) => React.ReactNode }) {
  const box = useRef<HTMLDivElement>(null), s = useStage()
  // Who picks a light wants to see it.
  const pick = (id: string) => { onChange(id); s?.light(true) }
  const key = (e: KeyboardEvent) => {
    const by = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key]
    if (!by) return
    e.preventDefault()
    const i = (all.findIndex((c) => c.id === value) + by + all.length) % all.length
    pick(all[i].id); box.current?.querySelectorAll<HTMLElement>('[role=radio]')[i]?.focus()
  }
  return (
    <div ref={box} role="radiogroup" aria-label={label} className={`choices ${className}`} onKeyDown={key}>
      {all.map((c) => (
        <button key={c.id} type="button" role="radio" aria-checked={c.id === value} tabIndex={c.id === value ? 0 : -1} onClick={() => pick(c.id)}>
          <Strip light={c.light} n={n} lit />
          {children ? children(c) : <span className="choice-name">{c.name}</span>}
        </button>
      ))}
    </div>
  )
}
