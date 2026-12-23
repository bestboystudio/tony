import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const read = (file: string) => readFileSync(join(import.meta.dirname, '../.github/workflows', file), 'utf8')

test('CI reruns itself only when GitHub had no machine for a job of the newest commit', (t) => {
  const workflow = read('rerun.yml')
  assert.equal(workflow.match(/workflows: \[(.+)\]/)?.[1], read('ci.yml').match(/^name: (.+)/)?.[1], 'rerun.yml listens to another workflow')

  // Stand-ins for git and gh, first on PATH: only a rerun prints, so stdout is what the script reran.
  const bin = mkdtempSync(join(tmpdir(), 'tony-rerun-'))
  t.after(() => rmSync(bin, { recursive: true }))
  const fake = (name: string, body: string) => writeFileSync(join(bin, name), `#!/bin/bash\n${body}\n`, { mode: 0o755 })
  fake('git', `printf '%s\\trefs/heads/main\\n' "$NEWEST"`)
  fake('gh', `case "$*" in
    'run '*) echo "$*" ;;
    'api repos/o/r/actions/runs/42/attempts/3/jobs '*) echo 7; exit "$API_EXIT" ;;
    'api repos/o/r/check-runs/7/annotations '*) echo "$WHY" ;;
    *) exit 1 ;;
  esac`)

  const script = workflow.split('run: |\n')[1].replace(/^ {10}/gm, '')
  const busy = 'Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times.'
  const noMachine = `The job was not acquired by Runner of type hosted even after multiple attempts\n${busy}`
  const run = (env: Record<string, string> = {}) => {
    const { status, stdout } = spawnSync('bash', ['-e', '-c', script], {
      encoding: 'utf8',
      env: { PATH: `${bin}:${process.env.PATH}`, GH_REPO: 'o/r', RUN_ID: '42', ATTEMPT: '3', HEAD_REPO: 'o/r', HEAD_BRANCH: 'main', HEAD_SHA: 'abc', NEWEST: 'abc', WHY: noMachine, API_EXIT: '0', ...env },
    })
    return { status, stdout }
  }
  assert.deepEqual(run(), { status: 0, stdout: 'run rerun 42 --failed\n' }, 'no machine')
  assert.deepEqual(run({ WHY: busy }), { status: 0, stdout: '' }, 'cancelled for another reason')
  assert.deepEqual(run({ NEWEST: 'def' }), { status: 0, stdout: '' }, 'a newer commit on the branch')
  assert.deepEqual(run({ API_EXIT: '1' }), { status: 1, stdout: '' }, 'GitHub does not answer')
})
