import { Menu as M } from '@base-ui/react/menu'
import { Slider as S } from '@base-ui/react/slider'
import { Switch as W } from '@base-ui/react/switch'
import { Toggle } from '@base-ui/react/toggle'
import { ToggleGroup } from '@base-ui/react/toggle-group'
import { Tooltip } from '@base-ui/react/tooltip'
import { CaretRight, Check, type Icon } from '@phosphor-icons/react'
import { useEffect, useState, type ComponentProps, type ReactElement, type ReactNode } from 'react'
import { Glide } from './Glide'

const cx = (...c: (string | false | null | undefined)[]) => c.filter(Boolean).join(' ')
export { cx }

/** A word or two about a control, after a moment on it. Nothing in it is needed to use the app. */
export function Tip({ text, children, side = 'top' }: { text?: string; children: ReactElement<Record<string, unknown>>; side?: 'top' | 'bottom' | 'left' | 'right' }) {
  if (!text) return children
  return (
    <Tooltip.Root>
      <Tooltip.Trigger render={children} delay={450} />
      <Tooltip.Portal><Tooltip.Positioner side={side} sideOffset={7} className="layer"><Tooltip.Popup className="tip">{text}</Tooltip.Popup></Tooltip.Positioner></Tooltip.Portal>
    </Tooltip.Root>
  )
}
type ButtonProps = ComponentProps<'button'> & { kind?: 'plain' | 'primary' | 'quiet' | 'danger'; icon?: Icon; tip?: string; small?: boolean }
export function Button({ kind = 'plain', icon: I, tip, small, className, children, disabled, onClick, ...rest }: ButtonProps) {
  // A button that can't be used says why, so it stays reachable.
  return (
    <Tip text={tip}>
      <button type="button" {...rest} aria-disabled={disabled || undefined} onClick={disabled ? undefined : onClick} className={cx('btn', kind, small && 'small', className)}>
        {I && <I size={small ? 15 : 17} weight="bold" aria-hidden />}{children && <span>{children}</span>}
      </button>
    </Tip>
  )
}
/** Copies a text, and says so. */
export function CopyButton({ text, children, ...rest }: Omit<ButtonProps, 'onClick'> & { text: string }) {
  const [done, setDone] = useState(false)
  useEffect(() => { if (!done) return; const t = setTimeout(() => setDone(false), 2000); return () => clearTimeout(t) }, [done])
  return <Button {...rest} onClick={() => void navigator.clipboard?.writeText(text).then(() => setDone(true))}>{done ? 'Copied' : children}</Button>
}
export function IconButton({ icon: I, label, tip, className, disabled, onClick, weight = 'bold', size = 18, ...rest }: Omit<ComponentProps<'button'>, 'children'> & { icon: Icon; label: string; tip?: string; weight?: 'bold' | 'fill' | 'regular'; size?: number }) {
  return (
    <Tip text={tip ?? label}>
      <button type="button" {...rest} aria-label={label} aria-disabled={disabled || undefined} onClick={disabled ? undefined : onClick} className={cx('icon', className)}><I size={size} weight={weight} aria-hidden /></button>
    </Tip>
  )
}

/** `more`: opens a menu of its own beside it. `on`: it is so already. `end`: a word at the other side, such as a time. */
export interface MenuItem { key: string; label: string; end?: string; icon?: Icon; off?: boolean; note?: string; danger?: boolean; line?: boolean; on?: boolean; more?: () => MenuItem[]; run?: () => void }
function MenuList({ items }: { items: () => MenuItem[] }) {
  return items().map((i) => {
    const chosen = i.on && <Check size={15} weight="bold" className="menu-end" aria-label="Chosen" />
    // Beside a word at the end the mark goes in front, so that those stay in line.
    const what = <>{i.icon ? <i.icon size={17} aria-hidden /> : <span className="menu-gap">{i.end && chosen}</span>}<span>{i.label}{i.note && <small>{i.note}</small>}</span>{i.end ? <span className="menu-word">{i.end}</span> : chosen}</>
    return (
      <div key={i.key} className="menu-row">
        {i.line && <M.Separator className="menu-line" />}
        {i.more ? (
          <M.SubmenuRoot>
            <M.SubmenuTrigger className="menu-item">{what}<CaretRight size={13} weight="bold" className="menu-end" aria-hidden /></M.SubmenuTrigger>
            <M.Portal><M.Positioner className="layer" sideOffset={2} collisionPadding={12}><M.Popup className="menu"><MenuList items={i.more} /></M.Popup></M.Positioner></M.Portal>
          </M.SubmenuRoot>
        ) : <M.Item className={cx('menu-item', i.danger && 'danger')} disabled={i.off} onClick={i.run}>{what}</M.Item>}
      </div>
    )
  })
}
/** `items` is asked when the menu opens. */
export function Menu({ items, children, align = 'end' }: { items: () => MenuItem[]; children: ReactElement<Record<string, unknown>>; align?: 'start' | 'end' }) {
  return (
    <M.Root modal={false}>
      <M.Trigger render={children} />
      <M.Portal>
        <M.Positioner align={align} sideOffset={6} className="layer">
          <M.Popup className="menu">
            <MenuList items={items} />
          </M.Popup>
        </M.Positioner>
      </M.Portal>
    </M.Root>
  )
}

export function Switch({ on, onChange, label, disabled, busy }: { on: boolean; onChange: (v: boolean) => void; label: string; disabled?: boolean; busy?: boolean }) {
  return <W.Root checked={on} disabled={disabled} onCheckedChange={(v) => onChange(v)} aria-label={label} className={cx('switch', busy && 'busy')}><W.Thumb className="switch-thumb" /></W.Root>
}
/** A line with a title, what it does, and a control at its end. */
export function Row({ title, text, children, tone }: { title: ReactNode; text?: ReactNode; children?: ReactNode; tone?: 'warn' }) {
  return (
    <div className="row">
      <div className="row-text"><strong>{title}</strong>{text && <span className={tone}>{text}</span>}</div>
      {children && <div className="row-end">{children}</div>}
    </div>
  )
}
export interface Option { value: string; label: string; icon?: Icon; tip?: string }
export function Segmented({ value, options, onChange, label, disabled }: { value: string; options: Option[]; onChange: (v: string) => void; label: string; disabled?: boolean }) {
  return (
    <ToggleGroup value={[value]} onValueChange={(v) => { if (v[0]) onChange(String(v[0])) }} aria-label={label} disabled={disabled} className="segments">
      <Glide on="[data-pressed]" at={value} also={options.map((o) => o.value).join()} className="segment-on" />
      {options.map((o) => (
        <Tip key={o.value} text={o.tip}>
          <Toggle value={o.value} aria-label={o.label || o.tip} className="segment">{o.icon ? <o.icon size={17} weight="bold" aria-hidden /> : o.label}</Toggle>
        </Tip>
      ))}
    </ToggleGroup>
  )
}
/** A slider that shows its value in words. The thumb moves at once; `onChange` hears every step. */
export function Slider({ label, tip, value, text, min, max, step, onChange, onDone, disabled }: { label: string; tip?: string; value: number; text: string | ((v: number) => string); min: number; max: number; step: number; onChange: (v: number) => void; onDone?: (v: number) => void; disabled?: boolean }) {
  const [held, setHeld] = useState<number | null>(null), v = held ?? value
  return (
    <S.Root className="slider" value={v} min={min} max={max} step={step} disabled={disabled} onValueChange={(x) => { setHeld(x as number); onChange(x as number) }} onValueCommitted={(x) => { setHeld(null); onDone?.(x as number) }}>
      <Tip text={tip}><S.Label className="slider-label">{label}</S.Label></Tip>
      <S.Control className="slider-control"><S.Track className="slider-track"><S.Indicator className="slider-fill" /><S.Thumb className="slider-thumb" getAriaValueText={() => (typeof text === 'string' ? text : text(v))} /></S.Track></S.Control>
      <output className="slider-value">{typeof text === 'string' ? text : text(v)}</output>
    </S.Root>
  )
}
export function Dots({ colours, most = 6 }: { colours: string[]; most?: number }) {
  return <span className="dots" aria-hidden>{[...new Set(colours.map((c) => c.replace('#', '').toLowerCase()))].slice(0, most).map((c) => <i key={c} style={{ background: `#${c}` }} />)}</span>
}
/** "9", "930", "9:30", "9.30 pm" and "21:30" as HH:MM, or "" when it isn't a time. */
export function timeOf(text: string): string {
  const m = /^(\d{1,2})(?:[:.\s]?(\d{2}))?\s*([ap])?\.?m?\.?$/i.exec(text.trim())
  if (!m) return ''
  let h = Number(m[1])
  const min = Number(m[2] ?? 0), half = m[3]?.toLowerCase()
  if (half) { if (h < 1 || h > 12) return ''; h = (h % 12) + (half === 'p' ? 12 : 0) }
  return h < 24 && min < 60 ? `${String(h).padStart(2, '0')}:${String(min).padStart(2, '0')}` : ''
}
/** A time of day. The arrow keys move it by a quarter of an hour. What isn't one stays, with how to write it; Esc takes it back. */
export function TimeField({ value, label, onChange }: { value: string; label: string; onChange: (v: string) => void }) {
  const [typed, setTyped] = useState<string | null>(null), bad = typed !== null && !timeOf(typed)
  const done = () => { const v = timeOf(typed ?? ''); if (v || !typed?.trim()) setTyped(null); if (v && v !== value) onChange(v) }
  const move = (by: number) => { const [h, m] = (timeOf(typed ?? value) || '00:00').split(':').map(Number), t = (Math.round((h * 60 + m) / 15) * 15 + by + 1440) % 1440; setTyped(null); onChange(`${String(Math.floor(t / 60)).padStart(2, '0')}:${String(t % 60).padStart(2, '0')}`) }
  return (
    <label className="time"><span>{label}</span>
      <span className={cx('field', bad && 'bad')}><input value={typed ?? value} inputMode="numeric" spellCheck={false} maxLength={8} aria-invalid={bad || undefined} onFocus={(e) => e.currentTarget.select()} onChange={(e) => setTyped(e.target.value)} onBlur={done}
        onKeyDown={(e) => { if (e.key === 'Escape' && typed !== null) { e.stopPropagation(); setTyped(null) } else if (e.key === 'Enter') done(); else if (e.key === 'ArrowUp' || e.key === 'ArrowDown') { e.preventDefault(); move(e.key === 'ArrowUp' ? 15 : -15) } }} /></span>
      {bad && !!typed?.trim() && <small role="status">Write it like 21:30</small>}
    </label>
  )
}
/** A reading whose figures roll to the next one, each by itself. */
export function Roll({ text }: { text: string }) {
  const all = [...text]
  return <span className="roll"><span className="hidden">{text}</span><span aria-hidden>{all.map((c, i) => (/\d/.test(c) ? <span key={all.length - i} className="roll-one"><span style={{ translate: `0 ${-10 * Number(c)}%` }}>{'0123456789'.split('').map((d) => <i key={d}>{d}</i>)}</span></span> : <span key={`${all.length - i}${c}`}>{c}</span>))}</span></span>
}
/** What something says about itself, under it. */
export function Say({ text, level, tip }: { text?: string; level?: string; tip?: string }) {
  if (!text) return null
  const p = <p className={cx('say', level === 'urgent' || level === 'warn' ? level : '')}>{text}</p>
  return tip && tip !== text ? <Tip text={tip}>{p}</Tip> : p
}
export { Tooltip }
