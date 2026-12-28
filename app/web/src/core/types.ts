/* The parts of the engine's JSON (docs/ENGINE.md) the app reads by name. It only
   ever grows, so everything else stays loose. */
export type Json = any
export type Hex = string

export interface Theme {
  name: string
  about?: string
  auto?: boolean
  preview?: string | null
  preview_mtime?: number | null
  preview_stale?: boolean
  swatch?: string[]
  palette?: Record<string, string> | null
  colors?: Json
  moving?: string | null
  coverage?: Json
  draft?: Json
  editable?: boolean
  edit_block?: string
  omarchy_slugs?: string[]
}

export interface Hint { code: string; level: string; text: string; fix?: string | null }
export interface Setting { path: string; value: Json; source?: string; range?: number[] | null; options?: string[] | null }
export interface Colours { path: string; value: Hex[]; source?: string; source_path?: string; shows?: Hex[]; hints?: Hint[][]; min?: number; max?: number }
export type LightKind = 'off' | 'colour' | 'gradient' | 'effect' | 'mode' | 'strands' | 'list'
/** One light of a part: the whole of it, one bar of a fan, or one strand of a cable. */
export interface Slot {
  slot: string
  kind: LightKind
  name: string | null
  path: string
  source?: string
  source_path?: string
  colours: Colours
  settings: Record<string, Setting>
  offset?: number | null
  strands?: Json[]
  strand?: number
  part?: string
}
export interface Light { slots: Slot[]; choices: Json }
export interface Role {
  role: string; kind: string; group: string | null; label: string | null; class?: string; present?: boolean
  form?: string; path?: string; readonly_reason?: string | null; fields?: Record<string, Json>; light?: Light | null
}
export interface View {
  name: string; mode: string; theme: Json; roles: Role[]; groups: Json[]; palette: Json; limits: Json; calibration: Json
  scene?: Json; problems?: Json[]; warnings?: Json[]; saved?: Json; rev?: number; dirty?: boolean; auto?: boolean; from?: string
  conflict?: boolean; vary?: Json; screens?: Json; machine?: string
}
export interface Screen {
  role: string; short?: string; label?: string; kind: string; group: string | null; place: string; wide?: boolean; index: number | null
  shape: string; media_size?: number[]; managed?: boolean; present?: boolean; changed?: boolean; media: Json; clips: Json; template: Json
  modes: Json; brightness: Json; target: Json; entry: Json; problems?: Json[]; pending?: Json
}
export interface ScreensView { name?: string; screens: Screen[]; map?: Json; limits?: Json; disk?: Json; tools_missing?: string[] | null }
export interface Job { id: string; role: string; state: string; draft?: string; source?: Json; recipe?: Json; then?: string; at?: number | null; [k: string]: Json }
/** `about`: the theme that one of the actions is for. */
export interface Notice { key: string; text: string; level: '' | 'info' | 'urgent'; actions: string[]; about?: string }
/** What is told on the desktop while no window is open, and from how many °C the coolant is hot (null: never). */
export interface Notices { enabled: boolean; coolant: number | null }
