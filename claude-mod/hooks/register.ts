import type { EngineInterface, Register } from 'claude-code'

// /speak [list | N | stop | voice [get | list | set NAME | speed get | speed set X] | output [get | list | set MODE] | --full | --local | --remote | --voice X ...]
// /speak-full [N ...]  = /speak --full
// Runs the `speak` CLI (installed by install.sh). The answer is shown to the
// person only: it starts no agent turn and never enters the model's context.

function split(s: string): string[] {
  return s.trim() === '' ? [] : s.trim().split(/\s+/)
}

async function runSpeak($: EngineInterface, args: string[]) {
  const sessionId = await $.session.id()
  try {
    const { exitCode, stdout, stderr } = await $.process.run(
      ['speak', ...args, '--session', sessionId],
      { timeoutMs: 15000 },
    )
    const out = (stdout + stderr).trim() || (exitCode === 0 ? 'OK' : `speak exited ${exitCode}`)
    return { text: out, isTextDisplayOnly: true as const }
  } catch (err) {
    return { text: `Could not run speak: ${String(err)}`, isTextDisplayOnly: true as const }
  }
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({
      name: 'speak',
      description: 'Read this agent\'s latest reply aloud (args: list, N, stop, voice list, voice set NAME, --full)',
      isTerminalOnly: true,
    })
    await $.command.register({
      name: 'speak-full',
      description: 'Read this agent\'s whole last turn aloud: step updates + final reply',
      isTerminalOnly: true,
    })
    return next(e)
  })

  on('command.run', { command: 'speak' }, async ($, e) => runSpeak($, split(e.args)))
  on('command.run', { command: 'speak-full' }, async ($, e) => runSpeak($, [...split(e.args), '--full']))
}
