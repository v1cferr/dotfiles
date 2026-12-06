// Git Sync: VS Code's status bar sync indicator for Orca. The focused workspace's branch, the
// commits to pull (behind its upstream) and to push (ahead of it), and uncommitted files, with a
// `git fetch` every 3 minutes so "to pull" follows GitHub. Pressing it opens Source Control,
// where Orca's own pull, push and sync live. Why a plugin: docs/notes/apps/orca.md
import { execFile } from 'node:child_process'

const POLL_MS = 5_000 // local state: a commit, a pull, a checkout
const FETCH_MS = 180_000 // the remote, VS Code's autofetch period

type Git = (args: string[]) => Promise<string | null>

function git(cwd: string): Git {
  return (args) =>
    new Promise((resolve) => {
      execFile(
        'git',
        args,
        // Never a prompt: a fetch that needs credentials fails quietly instead of hanging.
        { cwd, timeout: 30_000, env: { ...process.env, GIT_TERMINAL_PROMPT: '0' } },
        (err, stdout) => resolve(err ? null : stdout.trim()),
      )
    })
}

export default function activate(orca: any) {
  const fetchedAt = new Map<string, number>()
  let busy = false

  const show = (fields: Record<string, unknown>) =>
    orca.host.call('statusBar.update', { id: 'sync', visible: true, ...fields }).catch(() => {})

  async function focusedPath(): Promise<string | null> {
    const ctx = await orca.host.call('workspace.readContext')
    if (!ctx?.workspaceId) return null
    const { workspaces } = await orca.host.call('workspace.list')
    const ws = workspaces.find((w: any) => w.id === ctx.workspaceId)
    // Only checkouts on this machine: git cannot reach an SSH or runtime host from here.
    if (!ws || (ws.hostId && ws.hostId !== 'local')) return null
    return ws.path
  }

  async function tick() {
    if (busy) return
    busy = true
    try {
      const path = await focusedPath()
      if (!path) {
        await orca.host.call('statusBar.update', { id: 'sync', visible: false })
        return
      }
      const run = git(path)
      const branch = await run(['rev-parse', '--abbrev-ref', 'HEAD'])
      if (branch === null) {
        await orca.host.call('statusBar.update', { id: 'sync', visible: false })
        return
      }
      const upstream = await run(['rev-parse', '--abbrev-ref', '@{upstream}'])
      if (upstream && Date.now() - (fetchedAt.get(path) ?? 0) > FETCH_MS) {
        fetchedAt.set(path, Date.now())
        await run(['fetch', '--quiet', '--no-tags', '--prune'])
      }
      const dirty = ((await run(['status', '--porcelain'])) ?? '').split('\n').filter(Boolean).length
      const changes = dirty ? `  ●${dirty}` : ''
      if (!upstream) {
        await show({ text: `${branch}${changes}`, tone: 'neutral', tooltip: `${branch} has no upstream: nothing to pull or push yet` })
        return
      }
      const [behind, ahead] = ((await run(['rev-list', '--left-right', '--count', '@{upstream}...HEAD'])) ?? '0\t0')
        .split(/\s+/)
        .map(Number)
      const fetched = fetchedAt.get(path)
      const when = fetched ? new Date(fetched).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) : 'never'
      await show({
        text: `${branch}  ↓${behind} ↑${ahead}${changes}`,
        tone: behind ? 'warning' : ahead ? 'accent' : 'success',
        tooltip: `${upstream}: ${behind} to pull, ${ahead} to push, ${dirty} uncommitted. Fetched ${when}. Click for Source Control.`,
      })
    } catch {
      // A transient host error: the next tick tries again.
    } finally {
      busy = false
    }
  }

  orca.events.on('workspace.changed', () => void tick())
  const timer = setInterval(() => void tick(), POLL_MS)
  void tick()
  return { dispose: () => clearInterval(timer) }
}
