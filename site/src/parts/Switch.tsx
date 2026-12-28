import { useSeen, useStage } from './stage'

/** The light switch by the door. It works: the page has no other light than the case. */
export function Switch({ className = '', words }: { className?: string; words?: boolean }) {
  const s = useStage(), on = useSeen((x) => x.on, true)
  return (
    <button type="button" role="switch" aria-checked={on} aria-label="Lights" className={`switch ${className}`} onClick={() => s?.light(!on)}>
      <span className="plate" aria-hidden><span className="rocker"><i /></span></span>
      {words && <span className="switch-word" aria-hidden>{on ? 'Turn off the lights' : 'And on again'}</span>}
    </button>
  )
}
