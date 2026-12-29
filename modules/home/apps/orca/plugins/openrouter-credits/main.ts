// OpenRouter Credits: today's spend and what is left, in Orca's status bar. Two GETs to OpenRouter
// with the key OpenCode uses, read from its sops file on each poll: docs/notes/apps/orca.md
import { readFile } from 'node:fs/promises'

const KEY_FILE = '/run/secrets/openrouter_api_key'
const API = 'https://openrouter.ai/api/v1'
const POLL_MS = 120_000
const WARN_USD = 5
const DANGER_USD = 2

export type KeyData = {
  usage_daily: number
  usage_weekly: number
  usage_monthly: number
  limit: number | null
  limit_remaining: number | null
}
export type CreditsData = { total_credits: number; total_usage: number }

const usd = (n: number) => `${n < 0 ? '-' : ''}$${Math.abs(n).toFixed(2)}`

/** The status bar item for one reading. A key cap below the balance is what stops me first. */
export function summarize(key: KeyData, credits: CreditsData) {
  const balance = credits.total_credits - credits.total_usage
  const cap = key.limit_remaining ?? Infinity
  const left = Math.min(balance, cap)
  const lines = [
    `OpenRouter balance ${usd(balance)}: ${usd(credits.total_usage)} used of ${usd(credits.total_credits)} bought`,
    `This key (OpenCode, Hermes, the MCP): ${usd(key.usage_daily)} today, ${usd(key.usage_weekly)} this week, ${usd(key.usage_monthly)} this month (UTC)`,
  ]
  if (key.limit !== null && key.limit_remaining !== null) {
    lines.push(`key cap: ${usd(key.limit_remaining)} left of ${usd(key.limit)}`)
  }
  return {
    text: `OpenCode ${usd(key.usage_daily)} today · ${usd(left)} left`,
    tone: left <= DANGER_USD ? 'danger' : left <= WARN_USD ? 'warning' : 'neutral',
    tooltip: lines.join(' | '),
  }
}

async function get<T>(path: string, token: string, numbers: (keyof T)[]): Promise<T> {
  const res = await fetch(API + path, {
    headers: { Authorization: `Bearer ${token}` },
    signal: AbortSignal.timeout(15_000),
  })
  if (!res.ok) throw new Error(`OpenRouter ${path} answered ${res.status}`)
  const data = ((await res.json()) as { data?: T }).data
  if (!data || numbers.some((n) => typeof data[n] !== 'number')) {
    throw new Error(`OpenRouter ${path} answered in an unknown shape`)
  }
  return data
}

export default function activate(orca: any) {
  let shown = false // a reading is on the bar: a failed poll keeps it and says so in the tooltip

  const show = (fields: Record<string, unknown>) =>
    orca.host.call('statusBar.update', { id: 'credits', visible: true, ...fields }).catch(() => {})

  async function refresh() {
    let token: string
    try {
      token = (await readFile(KEY_FILE, 'utf8')).trim()
    } catch {
      // A host without the secret has no OpenRouter in OpenCode either: nothing to show.
      await show({ visible: false })
      return
    }
    try {
      const [key, credits] = await Promise.all([
        get<KeyData>('/key', token, ['usage_daily', 'usage_weekly', 'usage_monthly']),
        get<CreditsData>('/credits', token, ['total_credits', 'total_usage']),
      ])
      await show(summarize(key, credits))
      shown = true
    } catch (err) {
      const why = err instanceof Error ? err.message : 'OpenRouter did not answer'
      await show({ ...(shown ? {} : { text: 'OpenCode: no data' }), tone: 'warning', tooltip: `Not updated: ${why}` })
    }
  }

  orca.commands.register('openrouter-credits.refresh', refresh)
  const timer = setInterval(() => void refresh(), POLL_MS)
  void refresh()
  return { dispose: () => clearInterval(timer) }
}
