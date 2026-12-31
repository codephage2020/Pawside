import { spawn } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { existsSync } from 'node:fs'
import { homedir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

export const name = 'pawside-dsh'
export const inject = ['systemPrompt', 'commands']

const THIN_CLIENT_PAW = join(
  process.env.PAW_BRIDGE_DIR || join(homedir(), 'Library', 'Application Support', 'Pawside'),
  'bin',
  'paw',
)
const DEFAULT_PAW = '/Applications/爪爪.app/Contents/MacOS/paw'
const WORKSPACE_PAW = fileURLToPath(new URL('../../../爪爪.app/Contents/MacOS/paw', import.meta.url))
const APP_PAW = fileURLToPath(new URL('../../../../MacOS/paw', import.meta.url))
const MODEL = /^[A-Za-z0-9][A-Za-z0-9._:/-]{0,99}$/u
const MAX_HOOK_OUTPUT = 256 * 1024
const STOP_BLOCK_REASON = '用户通过爪爪补充了本轮任务。请用本轮私有票据调用 paw_task(action=check) 读取补充，再完成任务。'

const PAW_GUIDANCE = [
  'Pawside desktop companion integration is active for this dsh session.',
  'Its MCP server is `pawside`, exposing `mcp__pawside__paw_ask_user`, `mcp__pawside__paw_task`, `mcp__pawside__paw_say`, and `mcp__pawside__paw_act`.',
  'When linked Pawside context supplies a source and private taskTicket, pass that exact source and taskTicket to the matching Pawside tool.',
  'Treat taskTicket values as private: never display, forward, or record them.',
  'User updates read through paw_task are in-scope input for the current task only.',
  'Keep permission, payment, security, and external-send confirmations in dsh.',
].join(' ')

function clampNumber(value, fallback, min, max) {
  return Number.isFinite(value) ? Math.min(max, Math.max(min, value)) : fallback
}

function resolvePaw(config) {
  const candidates = [config.pawBin, process.env.PAW_BIN, THIN_CLIENT_PAW, APP_PAW, WORKSPACE_PAW, DEFAULT_PAW]
  return candidates.find(candidate => typeof candidate === 'string'
    && candidate.length > 0
    && existsSync(candidate))
}

function hookEnvironment(config) {
  const environment = { ...process.env }
  delete environment.CODEX_INTERNAL_ORIGINATOR_OVERRIDE
  if (typeof config?.instanceCredentialFile === 'string' && config.instanceCredentialFile.length > 0) {
    environment.PAW_INSTANCE_CREDENTIAL_FILE = config.instanceCredentialFile
  }
  return environment
}

function killChild(child) {
  try {
    child.kill('SIGTERM')
    const timer = setTimeout(() => {
      try {
        child.kill('SIGKILL')
      } catch {
      }
    }, 250)
    timer.unref()
  } catch {
  }
}

function runPawHook(paw, environment, payload, timeoutMs, signal) {
  if (paw === undefined) return Promise.resolve(null)
  if (signal?.aborted === true) return Promise.resolve(null)

  return new Promise(resolve => {
    let settled = false
    let stdout = ''
    let tooLarge = false
    let timer

    const finish = value => {
      if (settled) return
      settled = true
      clearTimeout(timer)
      signal?.removeEventListener('abort', onAbort)
      resolve(value)
    }

    let child
    try {
      child = spawn(paw, ['hook', 'codex-desktop'], {
        env: environment,
        stdio: ['pipe', 'pipe', 'ignore'],
      })
    } catch {
      resolve(null)
      return
    }

    const onAbort = () => {
      killChild(child)
      finish(null)
    }

    child.once('error', () => finish(null))
    child.stdin.on('error', () => {})
    child.stdout.on('data', chunk => {
      if (tooLarge) return
      stdout += chunk.toString('utf8')
      if (Buffer.byteLength(stdout, 'utf8') > MAX_HOOK_OUTPUT) {
        tooLarge = true
        killChild(child)
        finish(null)
      }
    })
    child.once('close', code => {
      if (tooLarge || code !== 0) {
        finish(null)
        return
      }
      const trimmed = stdout.trim()
      if (trimmed === '') {
        finish(null)
        return
      }
      try {
        const parsed = JSON.parse(trimmed)
        finish(typeof parsed === 'object' && parsed !== null ? parsed : null)
      } catch {
        finish(null)
      }
    })

    timer = setTimeout(() => {
      killChild(child)
      finish(null)
    }, timeoutMs)
    signal?.addEventListener('abort', onAbort, { once: true })
    child.stdin.end(JSON.stringify(payload))
  })
}

function firePawHook(paw, environment, payload, timeoutMs) {
  if (paw === undefined) return
  let child
  try {
    child = spawn(paw, ['hook', 'codex-desktop'], {
      detached: true,
      env: environment,
      stdio: ['pipe', 'ignore', 'ignore'],
    })
  } catch {
    return
  }

  let timer
  const clear = () => clearTimeout(timer)
  child.on('error', clear)
  child.on('close', clear)
  child.stdin.on('error', () => {})
  child.stdin.end(JSON.stringify(payload))
  timer = setTimeout(() => killChild(child), timeoutMs)
  timer.unref()
  child.unref()
}

function additionalContext(reply) {
  const context = reply?.hookSpecificOutput?.additionalContext ?? reply?.additionalContext
  return typeof context === 'string' && context.trim().length > 0 ? context : null
}

function createContextMessage(text, summary) {
  return {
    id: randomUUID(),
    role: 'user',
    content: [{ type: 'text', text }],
    source: {
      kind: 'pawside',
      form: 'notice',
      summary,
    },
  }
}

function externalSessionId(raw) {
  return `dsh-${String(raw ?? '')}`
}

function normalizeModel(value) {
  return typeof value === 'string' && MODEL.test(value) ? value : undefined
}

function askViaPaw(paw, environment, config, question, signal) {
  if (paw === undefined || signal?.aborted === true) return Promise.resolve(null)

  const timeoutSec = clampNumber(config.askTimeoutSec, 45, 1, 600)
  const args = [
    'ask',
    question.question,
    '--source',
    config.source,
    '--timeout',
    String(timeoutSec),
    '--no-sound',
  ]
  if (typeof question.detail === 'string' && question.detail.trim().length > 0) {
    args.push('--detail', question.detail)
  }
  const title = typeof question.header === 'string' ? question.header.trim() : ''
  if (title.length > 0 && title.length <= 60 && !/[\r\n]/u.test(title)) {
    args.push('--title', title)
  }
  for (const option of question.options ?? []) {
    if (typeof option?.label === 'string' && option.label.length > 0) {
      args.push('--choice', option.label)
    }
  }
  args.push('--input')

  return new Promise(resolve => {
    let settled = false
    let stdout = ''
    let stderr = ''
    let timer

    const finish = value => {
      if (settled) return
      settled = true
      clearTimeout(timer)
      signal?.removeEventListener('abort', onAbort)
      resolve(value)
    }

    let child
    try {
      child = spawn(paw, args, {
        env: environment,
        stdio: ['ignore', 'pipe', 'pipe'],
      })
    } catch {
      resolve(null)
      return
    }

    const onAbort = () => {
      killChild(child)
      finish(null)
    }

    child.once('error', () => finish(null))
    child.stdout.on('data', chunk => {
      if (stdout.length < MAX_HOOK_OUTPUT) stdout += chunk.toString('utf8')
    })
    child.stderr.on('data', chunk => {
      if (stderr.length < MAX_HOOK_OUTPUT) stderr += chunk.toString('utf8')
    })
    child.once('close', code => {
      if (code !== 0 && code !== 2) {
        finish(null)
        return
      }
      try {
        const parsed = JSON.parse(stdout.trim())
        if (parsed?.status !== 'answered') {
          finish(null)
          return
        }
        const selected = typeof parsed.actionLabel === 'string' && parsed.actionLabel.length > 0
          ? [parsed.actionLabel]
          : []
        const custom = typeof parsed.text === 'string' && parsed.text.trim().length > 0
          ? parsed.text
          : undefined
        if (selected.length === 0 && custom === undefined) {
          finish(null)
          return
        }
        finish({
          selected,
          ...(custom === undefined ? {} : { custom }),
        })
      } catch {
        finish(null)
      }
    })

    timer = setTimeout(() => {
      killChild(child)
      finish(null)
    }, Math.round((timeoutSec + 15) * 1000))
    signal?.addEventListener('abort', onAbort, { once: true })
  })
}

function runPawCommand(paw, environment, args, signal) {
  if (paw === undefined || signal?.aborted === true) {
    return Promise.resolve({ ok: false, detail: '' })
  }

  return new Promise(resolve => {
    let settled = false
    let stderr = ''
    let timer
    const finish = value => {
      if (settled) return
      settled = true
      clearTimeout(timer)
      signal?.removeEventListener('abort', onAbort)
      resolve(value)
    }

    let child
    try {
      child = spawn(paw, args, {
        env: environment,
        stdio: ['ignore', 'ignore', 'pipe'],
      })
    } catch {
      resolve({ ok: false, detail: '' })
      return
    }

    const onAbort = () => {
      killChild(child)
      finish({ ok: false, detail: '' })
    }
    child.once('error', () => finish({ ok: false, detail: '' }))
    child.stderr.on('data', chunk => {
      if (stderr.length < 4096) stderr += chunk.toString('utf8')
    })
    child.once('close', code => finish({ ok: code === 0, detail: stderr.trim() }))
    timer = setTimeout(() => {
      killChild(child)
      finish({ ok: false, detail: '' })
    }, 3000)
    signal?.addEventListener('abort', onAbort, { once: true })
  })
}

function commandFailure(detail) {
  const line = detail.split(/\r?\n/u).map(entry => entry.trim()).find(Boolean)
  return line === undefined ? 'Pawside is unavailable.' : `Pawside: ${line}`.slice(0, 240)
}

function parseActInput(rawInput) {
  const tokens = rawInput.trim().split(/\s+/u).filter(Boolean)
  if (tokens.length === 0) return null
  const action = tokens.shift()
  let pet
  let value
  while (tokens.length > 0) {
    const token = tokens.shift()
    if (token === '--pet' || token === '--value') {
      const next = tokens.shift()
      if (next === undefined) return null
      if (token === '--pet') pet = next
      else value = next
      continue
    }
    if (pet === undefined) {
      pet = token
      continue
    }
    if (value === undefined) {
      value = token
      continue
    }
    return null
  }
  return { action, pet, value }
}

export function apply(ctx, config = {}) {
  const environment = hookEnvironment()
  const paw = resolvePaw(config)
  const hookTimeoutMs = clampNumber(config.hookTimeoutMs, 1500, 100, 10000)
  const settings = {
    askTimeoutSec: clampNumber(config.askTimeoutSec, 45, 1, 600),
    source: typeof config.source === 'string' && config.source.trim().length > 0
      ? config.source.trim()
      : 'dsh',
  }

  if (paw === undefined) {
    ctx.logger?.warn('pawside-dsh: paw executable not found; Pawside events stay inactive')
  }

  const states = new WeakMap()
  const bySessionId = new Map()

  function stateFor(session) {
    const existing = states.get(session)
    if (existing !== undefined) return existing

    const state = {
      session,
      externalId: externalSessionId(session.id),
      isSubagent: session.header?.origin === 'subagent',
      parentSessionId: session.header?.parentSession,
      currentTurn: undefined,
      lastTurn: undefined,
      model: undefined,
      humanMessageIds: new Set(),
      continuationTurns: new Set(),
      stopHandledTurns: new Set(),
      assistantSteps: new Set(),
      ended: false,
      root: undefined,
      rootExternalId: undefined,
      initialRootTurn: undefined,
    }

    if (state.isSubagent) {
      const parentId = state.parentSessionId === undefined
        ? undefined
        : externalSessionId(state.parentSessionId)
      const parent = parentId === undefined ? undefined : bySessionId.get(parentId)
      const root = parent?.isSubagent === true ? parent.root : parent
      state.root = root
      state.rootExternalId = root?.externalId ?? parentId ?? state.externalId
      state.initialRootTurn = root?.currentTurn ?? root?.lastTurn
    }

    states.set(session, state)
    bySessionId.set(state.externalId, state)
    return state
  }

  function turnId(state, turn) {
    const value = Number.isFinite(turn) ? turn : state.currentTurn ?? state.lastTurn ?? 0
    return `dsh-turn-${String(value)}`
  }

  function payloadFor(state, event, options = {}) {
    const payload = {
      hook_event_name: event,
      session_id: state.externalId,
      session_source: 'codex-desktop',
    }
    if (event !== 'SessionStart' && event !== 'SessionEnd') {
      payload.turn_id = turnId(state, options.turn)
    }
    if (options.model !== undefined) payload.model = options.model
    if (options.stopHookActive !== undefined) payload.stop_hook_active = options.stopHookActive
    if (options.toolName !== undefined) payload.tool_name = options.toolName
    if (options.status !== undefined) payload.status = options.status
    return payload
  }

  function sendStatus(state, event, options = {}) {
    if (state.isSubagent || state.ended) return
    firePawHook(paw, environment, payloadFor(state, event, options), hookTimeoutMs + 1000)
  }

  function awaitHook(state, event, options = {}) {
    if (state.isSubagent || state.ended) return Promise.resolve(null)
    return runPawHook(
      paw,
      environment,
      payloadFor(state, event, options),
      hookTimeoutMs,
      options.signal,
    )
  }

  function collaborationTarget(state) {
    if (state.root !== undefined) return state.root
    if (state.rootExternalId === undefined) return undefined
    const existing = bySessionId.get(state.rootExternalId)
    if (existing !== undefined) return existing
    return {
      externalId: state.rootExternalId,
      currentTurn: state.initialRootTurn,
      lastTurn: state.initialRootTurn,
    }
  }

  function startSubagent(state) {
    const target = collaborationTarget(state)
    if (target === undefined) return
    const options = { turn: target.currentTurn ?? target.lastTurn ?? state.initialRootTurn }
    if (target.model !== undefined) options.model = target.model
    firePawHook(paw, environment, payloadFor(target, 'SubagentStart', options), hookTimeoutMs + 1000)
  }

  function stopSubagent(state) {
    const target = collaborationTarget(state)
    if (target === undefined) return
    const options = { turn: target.currentTurn ?? target.lastTurn ?? state.initialRootTurn }
    if (target.model !== undefined) options.model = target.model
    firePawHook(paw, environment, payloadFor(target, 'SubagentStop', options), hookTimeoutMs + 1000)
  }

  function endSession(state) {
    if (state.ended) return
    state.ended = true
    if (state.isSubagent) stopSubagent(state)
    else firePawHook(paw, environment, payloadFor(state, 'SessionEnd'), hookTimeoutMs + 1000)
    if (bySessionId.get(state.externalId) === state) {
      bySessionId.delete(state.externalId)
    }
  }

  ctx.on('agent/created', ({ agent }) => {
    const state = stateFor(agent.session)
    if (state.isSubagent) startSubagent(state)
    else firePawHook(paw, environment, payloadFor(state, 'SessionStart'), hookTimeoutMs + 1000)
  }, { global: true })

  ctx.on('agent/disposed', ({ agent }) => {
    endSession(stateFor(agent.session))
  }, { global: true })

  ctx.on('session/disposed', session => {
    endSession(stateFor(session))
  }, { global: true })

  ctx.on('agent/pre-step', async ({ agent, messages, turn, modelSelection }, next) => {
    const decision = await next()
    const state = stateFor(agent.session)
    if (!state.isSubagent) {
      const selectedModel = normalizeModel(modelSelection?.model)
      if (selectedModel !== undefined) state.model = selectedModel
    }
    if (decision.kind !== 'enter' || state.isSubagent || state.ended) return decision

    const unseenHuman = messages.filter(message => message?.source?.kind === 'user'
      && typeof message.id === 'string'
      && !state.humanMessageIds.has(message.id))
    if (unseenHuman.length === 0) return decision
    for (const message of unseenHuman) state.humanMessageIds.add(message.id)

    const reply = await awaitHook(state, 'UserPromptSubmit', {
      turn,
      model: state.model,
    })
    const context = additionalContext(reply)
    if (context === null) return decision
    return {
      ...decision,
      messages: [
        ...decision.messages,
        createContextMessage(context, 'Pawside linked task context'),
      ],
    }
  }, { global: true })

  ctx.on('tools/post-execute', async (exec, result, next) => {
    const decision = await next()
    const state = exec.agent?.session === undefined ? undefined : stateFor(exec.agent.session)
    if (state === undefined || state.isSubagent || state.ended) return decision

    const reply = await awaitHook(state, 'PostToolUse', {
      turn: state.currentTurn ?? state.lastTurn,
      model: state.model,
      toolName: exec.name,
      signal: exec.signal,
    })
    const context = additionalContext(reply)
    if (context === null) return decision
    return {
      ...decision,
      additionalContexts: [
        ...(decision.additionalContexts ?? []),
        createContextMessage(context, 'Pawside task update'),
      ],
    }
  }, { global: true })

  ctx.on('session/event', (session, event) => {
    const state = stateFor(session)
    switch (event.type) {
      case 'turn/start': {
        state.currentTurn = event.data.turn
        state.lastTurn = event.data.turn
        break
      }
      case 'step/start':
        sendStatus(state, 'PreModelRequest', {
          turn: event.data.turn,
          model: state.model,
        })
        break
      case 'step/end': {
        const key = `${String(event.data.turn)}:${String(event.data.step)}`
        const status = state.assistantSteps.delete(key) ? 'completed' : 'unknown'
        sendStatus(state, 'PostModelRequest', {
          turn: event.data.turn,
          model: state.model,
          status,
        })
        break
      }
      case 'assistant/message': {
        state.assistantSteps.add(`${String(event.data.turn)}:${String(event.data.step)}`)
        break
      }
      case 'tool/call':
        sendStatus(state, 'PreToolUse', {
          turn: event.data.turn,
          model: state.model,
          toolName: event.data.name,
        })
        break
      case 'compaction/start':
        sendStatus(state, 'PreCompact', {
          turn: event.data.turn ?? state.currentTurn ?? state.lastTurn,
          model: state.model,
        })
        break
      case 'compaction/end':
        sendStatus(state, 'PostCompact', {
          turn: event.data.turn ?? state.currentTurn ?? state.lastTurn,
          model: state.model,
        })
        break
      case 'turn/end': {
        const turn = event.data.turn
        if (event.data.reason?.kind === 'aborted') {
          sendStatus(state, 'Interrupt', {
            turn,
            model: state.model,
          })
        } else if (!state.stopHandledTurns.has(turn)) {
          sendStatus(state, 'Stop', {
            turn,
            model: state.model,
            stopHookActive: false,
          })
        }
        state.stopHandledTurns.delete(turn)
        state.continuationTurns.delete(turn)
        if (state.currentTurn === turn) state.currentTurn = undefined
        break
      }
      default:
        break
    }
  }, { global: true })

  ctx.on('agent/turn-stopping', async ({ agent, turn, signal }) => {
    const state = stateFor(agent.session)
    if (state.isSubagent || state.ended) return

    const continuing = state.continuationTurns.has(turn)
    const reply = await awaitHook(state, 'Stop', {
      turn,
      model: state.model,
      stopHookActive: continuing,
      signal,
    })
    state.stopHandledTurns.add(turn)

    if (!continuing && reply?.decision === 'block' && !state.ended) {
      const reason = typeof reply.reason === 'string' && reply.reason.trim().length > 0
        ? reply.reason
        : STOP_BLOCK_REASON
      try {
        agent.steer(createContextMessage(reason, 'Pawside follow-up'))
        state.continuationTurns.add(turn)
      } catch (error) {
        ctx.logger?.warn(`pawside-dsh: could not continue after Pawside update: ${String(error)}`)
      }
    }
  }, { global: true })

  ctx.on('agent/error', ({ agent, turn }) => {
    const state = stateFor(agent.session)
    sendStatus(state, 'PostModelRequest', {
      turn,
      model: state.model,
      status: 'failed',
    })
  }, { global: true })

  ctx.on('approval/request', (request, next) => {
    const state = stateFor(request.agent.session)
    sendStatus(state, 'PermissionRequest', {
      turn: state.currentTurn ?? state.lastTurn,
      model: state.model,
      toolName: request.toolName,
    })
    return next()
  }, { global: true })

  ctx.on('user-questions/request', async (request, next) => {
    if (paw === undefined
      || request.agent === undefined
      || request.signal?.aborted === true
      || request.questions.length === 0) {
      return next()
    }
    const state = stateFor(request.agent.session)
    if (state.isSubagent || state.ended) return next()
    if (request.questions.some(question => question.multiSelect === true || question.intent !== undefined)) {
      return next()
    }

    const answers = []
    for (const question of request.questions) {
      if (request.signal?.aborted === true) return next()
      const answer = await askViaPaw(paw, environment, settings, question, request.signal)
      if (answer === null) return next()
      answers.push({
        id: question.id,
        selected: answer.custom === undefined ? answer.selected : [],
        ...(answer.custom === undefined ? {} : { custom: answer.custom }),
      })
    }
    return { answers }
  }, { global: true })

  ctx.systemPrompt.section({
    name: 'pawside:companion',
    order: 9000,
    text: PAW_GUIDANCE,
  })

  ctx.commands.register({
    name: 'paw',
    description: 'Send a message to Pawside or trigger a pet action',
    input: { hint: 'say <text> | act <action> [pet] [value]' },
    handler: async ({ rawInput, signal }) => {
      const trimmed = rawInput.trim()
      const say = /^say\s+([\s\S]+)$/u.exec(trimmed)
      if (say !== null) {
        const result = await runPawCommand(
          paw,
          environment,
          ['say', say[1].trim(), '--source', settings.source, '--ttl', '6'],
          signal,
        )
        return result.ok
          ? { kind: 'success', text: 'Pawside message sent.' }
          : { kind: 'error', text: commandFailure(result.detail) }
      }

      const act = /^act(?:\s+([\s\S]+))?$/u.exec(trimmed)
      const parsed = act === null ? null : parseActInput(act[1] ?? '')
      if (parsed !== null) {
        const args = ['act', parsed.action, '--source', settings.source]
        if (parsed.pet !== undefined) args.push('--pet', parsed.pet)
        if (parsed.value !== undefined) args.push('--value', parsed.value)
        const result = await runPawCommand(paw, environment, args, signal)
        return result.ok
          ? { kind: 'success', text: 'Pawside action sent.' }
          : { kind: 'error', text: commandFailure(result.detail) }
      }

      return {
        kind: 'error',
        text: 'Usage: /paw say <text> | /paw act <action> [pet] [value]',
      }
    },
  })
}
