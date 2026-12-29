import assert from 'node:assert/strict'
import { test } from 'node:test'
import { summarize } from './main.ts'

const key = { usage_daily: 0.47, usage_weekly: 1.5, usage_monthly: 2.09, limit: 50, limit_remaining: 36.59 }

test('shows today and the balance when the key cap is higher', () => {
  const s = summarize(key, { total_credits: 20, total_usage: 13.41 })
  assert.equal(s.text, 'OpenCode $0.47 today · $6.59 left')
  assert.equal(s.tone, 'neutral')
  assert.ok(s.tooltip.length <= 256, 'Orca caps a tooltip at 256 characters')
})

test('shows the key cap when it stops me before the balance does', () => {
  const s = summarize({ ...key, limit_remaining: 1.5 }, { total_credits: 100, total_usage: 48.5 })
  assert.equal(s.text, 'OpenCode $0.47 today · $1.50 left')
  assert.equal(s.tone, 'danger')
})

test('a key with no cap uses the balance alone, and an overdrawn one reads as negative', () => {
  const s = summarize({ ...key, limit: null, limit_remaining: null }, { total_credits: 20, total_usage: 20.4 })
  assert.equal(s.text, 'OpenCode $0.47 today · -$0.40 left')
  assert.equal(s.tone, 'danger')
  assert.ok(!s.tooltip.includes('cap'))
})

test('warns at 5 dollars', () => {
  assert.equal(summarize(key, { total_credits: 20, total_usage: 15 }).tone, 'warning')
})
