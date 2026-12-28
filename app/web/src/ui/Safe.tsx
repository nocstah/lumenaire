import { Component, type ReactNode } from 'react'
import { Button } from './kit'

/** Holds a part of the window that breaks, so that the rest of it goes on. `at`: with another one it tries again by itself. */
export class Safe extends Component<{ what: string; at?: string; className?: string; leave?: () => void; children: ReactNode }, { broke: boolean; at?: string }> {
  state = { broke: false, at: this.props.at }
  static getDerivedStateFromError() { return { broke: true } }
  static getDerivedStateFromProps(p: { at?: string }, s: { broke: boolean; at?: string }) { return p.at === s.at ? null : { broke: false, at: p.at } }
  componentDidCatch(e: unknown) { console.error(`${this.props.what}:`, e) }
  render() {
    const { what, leave, className, children } = this.props
    if (!this.state.broke) return children
    return (
      <div className={className}><div className="nothing broke" role="alert"><p>{what} ran into a problem. Your themes and unsaved changes are safe.</p>
        <div className="acts"><Button onClick={() => this.setState({ broke: false })}>Try again</Button>{leave ? <Button kind="quiet" onClick={leave}>Back to themes</Button> : <Button kind="quiet" onClick={() => location.reload()}>Reload the window</Button>}</div></div></div>
    )
  }
}
