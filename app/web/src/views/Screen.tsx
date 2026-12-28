import { ArrowDown, ArrowLeft, ArrowUp, DotsThree, Fan, FilmStrip, ImageSquare, MagnifyingGlass, MonitorPlay, Plus, Trash, X } from '@phosphor-icons/react'
import { useReducedMotion } from 'motion/react'
import { useEffect, useMemo, useRef, useState, type PointerEvent } from 'react'
import * as Format from '@js/Format.js'
import { app, useApp, type App } from '../core/app'
import type { Source } from '../core/media'
import { alike } from '../core/store'
import type { Job, Json, Screen as ScreenT } from '../core/types'
import { Button, cx, IconButton, Menu, Row, Say, Segmented, Slider, Switch, Tip } from '../ui/kit'
import { savedLine, SaveButton, UndoRedo, useSaving } from './Saving'

type Step = 'screen' | 'pick' | 'crop'
interface Adding { then: 'set' | 'clip-add'; at: number | null }
interface Item { path: string; rel?: string | null; kind: string; w?: number; h?: number; duration?: number; thumb?: string; title?: string; fit?: Json; group?: string; id?: string }

const lineOf = (a: App, s: ScreenT | null, job: Job | null): Json => Format.screenLine(s, job, a.media.onCase(s?.role ?? ''), { previewLive: a.editor.previewLive && !!a.editor.preview?.screens, screensOn: a.engine.power('screens') !== 'off' })
/** The engine's words name the switch as the panel has it. */
const here = (tip?: string) => tip?.replace('Turn on Show on case', 'Turn on “Live on the case”')
const kindOf = (s: ScreenT | null) => String(s?.media?.probe?.kind || s?.media?.type || '')
const TO: Record<string, string> = { cancel: 'Cancel', retry: 'Try again', choose: 'Choose another', crop: 'Crop to fit' }

/** The theme's screens in the editor: what each one shows, and the way to its page. */
export function ScreensRow() {
  const v = useApp((a) => ({ has: a.hasScreensEditor, view: a.media.view, state: a.media.state, error: a.media.error, bare: !!a.media.view?.screens?.length && a.media.view.screens.every((s: ScreenT) => !s.media?.rel && s.modes?.current !== 'template'),
    line: Format.mapLine(a.media.view?.screens, (r: string) => a.media.jobFor(r), (r: string) => a.media.onCase(r), { previewLive: a.editor.previewLive && !!a.editor.preview?.screens, screensOn: a.engine.power('screens') !== 'off' }) }), (x, y) => x.has === y.has && x.view === y.view && x.state === y.state && x.error === y.error && x.bare === y.bare && alike(x.line, y.line))
  if (!v.has) return null
  const list = [...(v.view?.screens ?? [])].sort((a, b) => Number(a.kind === 'fan') - Number(b.kind === 'fan')), l = v.line
  const act = () => { const j = app.media.jobFor(l.role); if (l.action === 'retry' && j) app.media.retry(j.id); else app.ui.openScreen(l.role) }
  return (
    <section className="section" id="at-screens">
      <header><h2>Screens</h2><p>{v.bare ? 'This theme is only light: the screens keep what they show. Choose one to give it a picture or a video.' : 'Each one shows a picture or a video, cut to its size.'}</p></header>
      {v.state === 'failed' ? <Say text={v.error} level="urgent" /> : <div className="screens">{list.length ? list.map((s) => <ScreenTile key={s.role} s={s} />) : [2.1, 4, 1, 1, 1].map((r, i) => <div key={i} className="ghost" style={{ aspectRatio: r }} />)}</div>}
      {l.text && <div className="scene-line"><Say text={l.text} level={l.level} tip={here(l.tip)} />{(l.action === 'retry' || l.action === 'choose') && <Button small onClick={act}>{TO[l.action]}</Button>}</div>}
    </section>
  )
}
function ScreenTile({ s }: { s: ScreenT }) {
  const job = useApp((a) => { const j = a.media.jobFor(s.role); return j ? { run: Format.jobRunning(j), pct: Format.jobPercent(j), bad: j.state === 'failed' } : null }, alike), thumb = s.modes?.current === 'template' ? s.template?.thumb : s.media?.thumb
  return (
    <Tip text={Format.tileTip(s, '')}><button type="button" className={cx('screen-tile', s.shape === 'round' && 'round')} onClick={() => app.ui.openScreen(s.role)} aria-label={`${Format.screenShort(s)}: ${s.media?.title || 'nothing chosen'}`}>
      <span className="screen-pic" style={{ aspectRatio: Format.screenAspect(s) }}>{thumb ? <img src={app.link.file(thumb)} alt="" loading="lazy" /> : <ImageSquare size={18} aria-hidden />}{job?.run && <i className="screen-job" style={{ width: `${job.pct}%` }} />}</span>
      <small className={job?.bad ? 'bad' : ''}>{Format.screenShort(s)}</small></button></Tip>
  )
}

/** One screen: what it shows, its clips, how bright. Choosing and cropping are steps of the same page. */
export function ScreenPage() {
  const role = useApp((a) => a.media.role), v = useApp((a) => ({ s: a.media.screen(role), state: a.media.state, error: a.media.error, disk: a.media.view?.disk?.warn ?? '' }), alike), saving = useSaving()
  const [step, setStep] = useState<Step>('screen'), [adding, setAdding] = useState<Adding>({ then: 'set', at: null }), [item, setItem] = useState<Item | null>(null), [from, setFrom] = useState<Step>('pick')
  const s = v.s
  useEffect(() => { setStep('screen'); setItem(null) }, [role])
  const back = () => { if (step === 'crop') setStep(from); else if (step === 'pick') setStep('screen'); else app.ui.closeScreen() }
  useEffect(() => { app.ui.onBack = () => { if (step === 'screen') return false; back(); return true }; return () => { app.ui.onBack = null } })
  const pick = (then: Adding['then'] = 'set', at: number | null = null) => { setAdding({ then, at }); setStep('pick') }
  const crop = (it: Item, f: Step) => { setItem(it); setFrom(f); setStep('crop'); app.media.frameAt(it.path, -1) }
  const choose = (it: Item, source: Source) => {
    if (!Format.fitsAsIs(it.fit)) { crop(it, 'pick'); return }
    if (source === 'theme' && it.rel) { if (adding.then === 'clip-add') app.media.clipAdd(role, it.rel, adding.at); else app.media.set(role, it.rel) }
    else void app.media.prepare(role, it.path, { then: adding.then, at: adding.at, thumb: it.thumb })
    setStep('screen')
  }
  const short = s ? Format.screenShort(s) : Format.screenShort(role)
  const sub = step === 'pick' ? (adding.then === 'clip-add' ? 'Choose the clip to add' : 'Choose what it shows') : step === 'crop' ? 'Choose the part to keep' : [s?.kind === 'fan' ? Format.placeWords(s.place) : '', saving.unsaved || saving.saving ? savedLine(saving) : ''].filter(Boolean).join(' · ')
  return (
    <section tabIndex={-1} className="pane" aria-label={short}>
      <div className="bar edit-bar">
        <IconButton icon={ArrowLeft} label="Back" tip="Back  Esc" onClick={back} />
        <h1>{short}</h1><p className="bar-state">{sub}</p>
        {step === 'screen' && <UndoRedo s={saving} />}
        {step === 'screen' && s?.kind === 'fan' && s.managed !== false && <Menu items={() => [{ key: 'all', label: 'Use on every fan screen', icon: Fan, off: !s.media?.rel, note: s.media?.rel ? 'Their own choices go' : 'Choose something for this screen first', run: () => app.media.set(role, s.media.rel, true) }]}><IconButton icon={DotsThree} size={22} label="More" /></Menu>}
        {step === 'screen' && <SaveButton s={saving} />}
      </div>
      <div className="scroll">
        {!s ? <div className="nothing"><p>{v.state === 'failed' ? v.error : 'Reading the screens…'}</p></div>
          : step === 'pick' ? <Picker key={role} s={s} onPick={choose} />
          : step === 'crop' && item ? <Crop key={item.path} s={s} item={item} onUse={(box, time) => { void app.media.prepare(role, item.path, { ...adding, crop: box, time, thumb: item.thumb }); setStep('screen') }} />
          : <div className="body">{v.disk && <Say level="warn" text={/stage/.test(v.disk) ? 'Media waiting to be saved takes a lot of room. Save or discard a theme to free it.' : 'Your disk is nearly full. New media may not fit.'} />}
            <Shows s={s} pick={pick} crop={(it) => { setAdding({ then: 'set', at: null }); crop(it, 'screen') }} /></div>}
      </div>
    </section>
  )
}

function Shows({ s, pick, crop }: { s: ScreenT; pick: (then?: Adding['then'], at?: number | null) => void; crop: (it: Item) => void }) {
  const role = s.role, job = useApp((a) => a.media.jobFor(role)), note = useApp((a) => (a.media.note?.role === role ? a.media.note : null)), limits = useApp((a) => a.media.view?.limits ?? {})
  const clips: Json[] = s.clips?.items ?? [], template = s.modes?.current === 'template', m = s.media, empty = !m && !template, managed = s.managed !== false, listed = s.target?.kind === 'list'
  const many = s.kind === 'pump' && clips.length > 1, adds = job && Format.jobRunning(job) && job.then === 'clip-add' ? job : null
  const line = useApp<Json>((a) => lineOf(a, s, adds ? null : job), alike), kind = kindOf(s), canClip = s.kind === 'pump' && !empty && !template && (many || kind === 'video' || m?.type === 'video')
  const can: string[] = s.modes?.can ?? [], short = Format.screenShort(s).toLowerCase()
  const mode = (to: string) => {
    if (to === (template ? 'template' : 'media')) return
    const cur = s.target?.path ? Format.ptrGet(app.editor.draft ?? {}, s.target.path) : null, prev = cur?._prev ?? s.entry?._prev
    if (to === 'template' || prev?.path) app.media.mode(role, to)
    else pick('set')
  }
  const act = () => {
    if (line.action === 'cancel' && job) void app.media.cancel(job.id)
    else if (line.action === 'retry' && job) app.media.retry(job.id)
    else if (line.action === 'choose') pick('set')
    else if (line.action === 'crop') crop({ path: String(m?.abs ?? ''), kind, w: m?.probe?.w, h: m?.probe?.h, duration: m?.probe?.duration, thumb: m?.thumb, title: m?.title })
  }
  // What was just chosen counts, and not what the engine said before it.
  const bright = s.brightness, want = useApp((a) => a.media.brightnessOf(role)), set = want === undefined ? bright?.value : want, value = Number(set ?? (want === null ? 100 : bright?.effective) ?? 100)
  return (
    <>
      {can.includes('template') && can.includes('media') && <div className="ctl"><span className="ctl-name">Shows</span><Segmented label="What this screen shows" value={template ? 'template' : 'media'} onChange={mode}
        options={[{ value: 'template', label: 'Clock and stats', tip: "The theme's clock, date and readings" }, { value: 'media', label: 'Picture or video' }]} /></div>}
      <div className="show">
        <Playing s={s} job={job} />
        <div className="show-side">
          <strong>{!managed ? 'Not managed' : template ? 'Clock and stats' : empty ? 'Nothing chosen' : m?.title || 'A picture'}</strong>
          <span>{!managed ? 'The hardware profile leaves this screen alone.' : empty ? 'This theme leaves this screen as it is.' : template ? '' : [Format.mediaLine(m), many && `the first of ${clips.length} clips`].filter(Boolean).join(', ')}</span>
          {managed && !template && <div className="acts"><Button kind={empty ? 'primary' : 'plain'} onClick={() => pick('set')}>{empty ? 'Choose…' : 'Change…'}</Button>
            {!empty && !listed && <Button kind="quiet" onClick={() => app.media.set(role, 'none')} tip={`This theme then leaves the ${short} as it is`}>Remove</Button>}</div>}
        </div>
      </div>
      {(line.text || note) && <div className="scene-line">{line.text ? <Say text={line.text} level={line.level} tip={here(line.tip)} /> : <Say text={note!.text} level={note!.level} tip={note!.tip} />}{TO[line.action] && <Button small onClick={act}>{TO[line.action]}</Button>}</div>}
      {canClip && (
        <section className="section"><header><h2>Clips</h2><p>{many ? 'They take turns, from the top.' : 'Add another and they take turns.'}</p></header>
          {many && <ol className="clips-list">{clips.map((c, i) => (
            <li key={`${c.rel}-${i}`}>{c.thumb ? <img src={app.link.file(c.thumb)} alt="" /> : <span className="clip-none" />}<strong>{c.title || `Clip ${i + 1}`}</strong><small>{c.where === 'missing' ? 'Its file is missing' : Format.clipLength(c.duration)}</small>
              <IconButton icon={ArrowUp} size={16} label={`Move clip ${i + 1} up`} disabled={i === 0} onClick={() => app.media.clipMove(role, i, i - 1)} /><IconButton icon={ArrowDown} size={16} label={`Move clip ${i + 1} down`} disabled={i === clips.length - 1} onClick={() => app.media.clipMove(role, i, i + 1)} />
              <IconButton icon={Trash} size={16} label={`Remove clip ${i + 1}`} onClick={() => app.media.clipRemove(role, i)} /></li>))}</ol>}
          {adds && <div className="scene-line"><Say text={Format.jobText(adds)} /><Button small onClick={() => void app.media.cancel(adds.id)}>Cancel</Button></div>}
          <Button icon={Plus} small disabled={!!adds || clips.length >= Number(limits.clips_max ?? 64)} tip={adds ? 'Waits for the clip being prepared' : ''} onClick={() => pick('clip-add', clips.length || 1)}>Add a clip</Button>
          {many && <><div className="ctl"><span className="ctl-name">Change every</span><Segmented label="Change every" value={String(Number(s.clips.rotate) || 0)} options={Format.rotateOptions(limits.rotate_choices)} onChange={(x) => app.media.rotation(role, Number(x), s.clips.shuffle === true)} /></div>
            <Row title="Shuffle" text="Take turns in a random order"><Switch label="Shuffle" on={s.clips.shuffle === true} disabled={!Number(s.clips.rotate)} onChange={(on) => app.media.rotation(role, Number(s.clips.rotate) || 0, on)} /></Row></>}
        </section>
      )}
      {managed && !empty && bright && <div className="ctl-row"><Slider label="Brightness" value={value} min={0} max={100} step={5} text={(x) => `${x} %`} onChange={(x) => app.media.brightness(role, x)} />
        {set != null && <Button small kind="quiet" onClick={() => app.media.brightness(role, null)}>Use the usual</Button>}</div>}
    </>
  )
}
function Playing({ s, job }: { s: ScreenT; job: Job | null }) {
  const still = useReducedMotion(), waits = useApp((a) => (job && Format.jobRunning(job) && job.then !== 'clip-add' ? a.media.thumbs[job.id] ?? '' : '')), template = s.modes?.current === 'template', m = s.media
  const kind = kindOf(s), [bad, setBad] = useState(''), src = m?.abs ? app.link.file(m.abs) : '', thumb = waits || (template ? s.template?.thumb : m?.thumb), pct = job && Format.jobRunning(job) ? Format.jobPercent(job) : -1, aspect = Format.screenAspect(s)
  // Where nothing should move, the picture of a video, or else its first frame.
  const film = !waits && !template && !!src && kind !== 'image' && bad !== src && (!still || !thumb)
  return (
    <div className={cx('playing', s.shape === 'round' && 'round')} style={{ aspectRatio: aspect, '--ratio': aspect } as object}>
      {film ? <video key={src} src={src} poster={thumb ? app.link.file(thumb) : undefined} muted loop autoPlay={!still} preload="auto" playsInline onError={() => setBad(src)} /> : thumb || src ? <img src={thumb ? app.link.file(thumb) : src} alt="" /> : <ImageSquare size={30} aria-hidden />}
      {pct >= 0 && job?.then !== 'clip-add' && <i className="screen-job" style={{ width: `${pct}%` }} />}
    </div>
  )
}

// ---- choosing
const TABS: { value: Source; label: string; tip: string }[] = [{ value: 'theme', label: 'This theme', tip: 'Media already in this theme' }, { value: 'library', label: 'Library', tip: 'Your other themes and the L-Connect clips' }, { value: 'files', label: 'My files', tip: 'Your Videos and Pictures folders' }]
let lastTab: Source = 'theme'
function Picker({ s, onPick }: { s: ScreenT; onPick: (it: Item, from: Source) => void }) {
  const v = useApp((a) => ({ list: a.media.list, state: a.media.listState, error: a.media.listError }), alike), [tab, setTab] = useState<Source>(lastTab), [q, setQ] = useState(''), decided = useRef(false)
  const items: Item[] = v.list?.items ?? [], idx = v.list?.indexing, looking = idx?.state === 'running', missing = (v.list?.tools_missing ?? []).length > 0
  const go = (t: Source) => { decided.current = true; lastTab = t; setTab(t); app.media.find(t, s.role, q) }
  useEffect(() => { app.media.find(tab, s.role, q) }, [])
  // Nothing of the theme's own fits: the library is where to look.
  useEffect(() => { if (decided.current || !v.list || v.state === 'loading') return; decided.current = true; if (tab === 'theme' && !items.some((i) => Format.fitState(i.fit) !== 'poor')) { setTab('library'); app.media.find('library', s.role, q) } }, [v.list, v.state])
  const groups = useMemo(() => {
    const names: Json[] = v.list?.groups ?? [], out = names.map((g) => ({ id: String(g.id), label: String(g.label ?? ''), items: items.filter((i) => String(i.group ?? '') === String(g.id)) })).filter((g) => g.items.length)
    const rest = items.filter((i) => !names.some((g) => String(g.id) === String(i.group ?? '')))
    if (rest.length) out.push({ id: '', label: out.length ? 'Other files' : '', items: rest })
    if (out.length === 1) out[0].label = ''
    return out
  }, [v.list])
  const empty = v.state === 'failed' ? v.error : missing && !items.length ? 'Screen editing needs ffmpeg and ImageMagick.' : items.length || !v.list ? '' : q.trim() ? 'Nothing matches.' : looking ? 'Looking through your files…' : tab === 'files' ? 'There are no pictures or videos in your Videos and Pictures folders.' : 'Nothing here yet.'
  const used = (i: Item) => (!!i.rel && i.rel === s.media?.rel) || (!!i.path && i.path === s.media?.abs), aspect = Format.screenAspect(s)
  return (
    <div className="body">
      <div className="finder in">
        <label className="field"><MagnifyingGlass size={16} aria-hidden /><input id="search" autoFocus value={q} placeholder="Search" aria-label="Search pictures and videos" spellCheck={false} onChange={(e) => { setQ(e.target.value); app.media.find(tab, s.role, e.target.value) }}
          onKeyDown={(e) => { if (e.key === 'Escape' && q) { e.stopPropagation(); setQ(''); app.media.find(tab, s.role, '') } }} />{q && <button type="button" aria-label="Clear the search" onClick={() => { setQ(''); app.media.find(tab, s.role, '') }}><X size={14} weight="bold" /></button>}</label>
        <Segmented label="Where to look" value={tab} options={TABS} onChange={(t) => go(t as Source)} />
      </div>
      {empty && <div className="nothing"><p>{empty}</p>{tab === 'theme' && !q && v.list && <Button onClick={() => go('library')}>Look in the library</Button>}</div>}
      {!v.list && v.state !== 'failed' && <div className="media" style={{ '--least': aspect > 1.5 ? '200px' : '130px' } as object}>{Array.from({ length: 8 }, (_, i) => <div key={i} className="ghost" style={{ aspectRatio: aspect }} />)}</div>}
      {looking && items.length > 0 && <Say text={`Looking through your files… ${idx.done ?? 0} of ${idx.of ?? 0}`} />}
      {groups.map((g) => (
        <div key={g.id}>{g.label && <h3 className="group">{g.label}</h3>}
          <div className="media" style={{ '--least': aspect > 1.5 ? '200px' : '130px' } as object}>{g.items.map((i) => { const poor = Format.fitState(i.fit) === 'poor'; return (
            <Tip key={i.id ?? i.path} text={`${i.title ?? ''}\n${Format.fitTip(i.fit, Format.screenShort(s))}`}><button type="button" className={cx('media-tile', used(i) && 'on')} onClick={() => onPick(i, tab)}>
              <span className={cx('media-pic', s.shape === 'round' && 'round')} style={{ aspectRatio: aspect }}>{i.thumb ? <img src={app.link.file(i.thumb)} alt="" loading="lazy" /> : i.kind === 'image' ? <ImageSquare size={22} aria-hidden /> : <FilmStrip size={22} aria-hidden />}</span>
              <span className="media-foot"><strong>{i.title}</strong><small className={poor ? 'poor' : ''}>{used(i) ? 'On this screen' : poor ? 'Needs a crop' : Format.tileLineShort(i)}</small></span></button></Tip>) })}</div></div>
      ))}
      {v.list && Number(v.list.total) > items.length && <Button disabled={v.state === 'loading'} onClick={() => app.media.more()}>{v.state === 'loading' ? 'Loading…' : 'Show more'}</Button>}
    </div>
  )
}

// ---- cropping
const even = (v: number) => Math.max(0, 2 * Math.round(v / 2)), hold = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v))
function Crop({ s, item, onUse }: { s: ScreenT; item: Item; onUse: (box: number[], time: number) => void }) {
  const f = useApp((a) => ({ frame: a.media.frame?.for === item.path ? a.media.frame : null, state: a.media.frameState }), alike), movie = item.kind === 'video' || item.kind === 'animation'
  const W = Number(f.frame?.src_w || item.w || 0), H = Number(f.frame?.src_h || item.h || 0), long = Number(f.frame?.duration || item.duration || 0), aspect = Format.screenAspect(s), target = Number(s.media_size?.[0] ?? 400), known = W > 0 && H > 0
  const most = Math.min(W, H * aspect), zoomMax = known ? Math.max(1, Math.min(8, most / Math.max(1, target / 2))) : 1
  const [at, setAt] = useState<{ x: number; y: number; zoom: number }>({ x: 0.5, y: 0.5, zoom: 1 }), [time, setTime] = useState<number | null>(null), box = useRef<HTMLDivElement>(null), held = useRef<{ x: number; y: number; at: typeof at; corner: boolean } | null>(null)
  const cw = most / at.zoom, ch = cw / aspect, fx = hold(at.x * W - cw / 2, 0, W - cw), fy = hold(at.y * H - ch / 2, 0, H - ch)
  const put = (x: number, y: number, zoom = at.zoom) => { const z = hold(zoom, 1, zoomMax), w = most / z, h = w / aspect; setAt({ x: hold(x, w / 2 / W, 1 - w / 2 / W), y: hold(y, h / 2 / H, 1 - h / 2 / H), zoom: z }) }
  const line = Format.cropLine({ keep: known ? (cw * ch) / (W * H) : 1, scale: target / Math.max(1, cw), capS: movie ? (s.kind === 'main' ? 180 : 120) : 0, duration: long, screen: Format.screenShort(s) })
  const down = (e: PointerEvent, corner: boolean) => { e.stopPropagation(); (e.currentTarget as Element).setPointerCapture(e.pointerId); held.current = { x: e.clientX, y: e.clientY, at: { x: (fx + cw / 2) / W, y: (fy + ch / 2) / H, zoom: at.zoom }, corner } }
  const move = (e: PointerEvent) => {
    const d = held.current, r = box.current?.getBoundingClientRect()
    if (!d || !r || !(e.buttons & 1)) return
    const dx = (e.clientX - d.x) / r.width, dy = (e.clientY - d.y) / r.height
    if (!d.corner) put(d.at.x + dx, d.at.y + dy)
    else { const w0 = most / d.at.zoom / W, w = Math.max(0.02, w0 + 2 * (Math.abs(dx) > Math.abs(dy * H * aspect / W) ? dx : (dy * H * aspect) / W)); put(d.at.x, d.at.y, most / (w * W)) }
  }
  const moment = time ?? Number(f.frame?.time ?? long / 3), src = f.frame?.path ? `${app.link.file(f.frame.path)}&t=${Math.round(Number(f.frame.time ?? 0) * 1000)}` : item.thumb ? app.link.file(item.thumb) : ''
  const use = () => { if (known) onUse([even(fx), even(fy), even(cw), even(ch)], movie ? moment : 0) }
  return (
    <div className="body">
      <div className="crop-hold"><div className="crop" ref={box} style={{ aspectRatio: known ? W / H : 16 / 9, width: known ? `min(100%, ${Math.round((W / H) * 440)}px)` : '100%' }} onWheel={(e) => put(at.x, at.y, at.zoom * (e.deltaY < 0 ? 1.06 : 1 / 1.06))}>
        {src ? <img src={src} alt="" draggable={false} /> : <p>{f.state === 'failed' ? "Couldn't read a picture from it" : 'Reading a picture…'}</p>}
        {known && <div className={cx('crop-box', s.shape === 'round' && 'round')} role="application" tabIndex={0} aria-label={`The part to keep. ${line.text}. Arrows move it, plus and minus change its size.`} style={{ left: `${(fx / W) * 100}%`, top: `${(fy / H) * 100}%`, width: `${(cw / W) * 100}%`, height: `${(ch / H) * 100}%` }}
          onPointerDown={(e) => down(e, false)} onPointerMove={move} onPointerUp={() => (held.current = null)}
          onKeyDown={(e) => { const d = e.shiftKey ? 0.1 : 0.01, m: Record<string, () => void> = { ArrowLeft: () => put(at.x - d, at.y), ArrowRight: () => put(at.x + d, at.y), ArrowUp: () => put(at.x, at.y - d), ArrowDown: () => put(at.x, at.y + d), '+': () => put(at.x, at.y, at.zoom * 1.1), '=': () => put(at.x, at.y, at.zoom * 1.1), '-': () => put(at.x, at.y, at.zoom / 1.1), Enter: use }; if (m[e.key]) { e.preventDefault(); m[e.key]() } }}>
          <i onPointerDown={(e) => down(e, true)} onPointerMove={move} onPointerUp={() => (held.current = null)} /></div>}
      </div></div>
      {zoomMax > 1.01 && <Slider label="Zoom" value={at.zoom} min={1} max={zoomMax} step={0.01} text={(z) => `${z.toFixed(1)}×`} onChange={(z) => put(at.x, at.y, z)} />}
      {movie && long > 0 && <Slider label="Look at" tip="Another moment of the video, to place the frame by" value={hold(moment, 0, long)} min={0} max={long} step={0.1} text={(t) => Format.mmss(t)} onChange={(t) => { setTime(t); app.media.frameAt(item.path, Math.min(t, Math.max(0, long - 0.05))) }} />}
      <div className="scene-line"><Say text={line.text} tip={line.tip} /><Button kind="quiet" onClick={() => setAt({ x: 0.5, y: 0.5, zoom: 1 })}>Start again</Button><Button kind="primary" icon={MonitorPlay} disabled={!known} onClick={use}>Use this part</Button></div>
    </div>
  )
}
