import assert from 'node:assert/strict'
import { appendFileSync, chmodSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import test from 'node:test'
import { pathToFileURL } from 'node:url'

const temp = mkdtempSync(join(tmpdir(), 'pawside-dsh-test-'))
const paw = join(temp, 'fake-paw.mjs')
const log = join(temp, 'calls.jsonl')

writeFileSync(paw, `#!/usr/bin/env node
import { appendFileSync, readFileSync } from 'node:fs'

const args = process.argv.slice(2)
const record = payload => appendFileSync(process.env.PAWSIDE_TEST_LOG, JSON.stringify({ args, payload }) + '\\n')

if (args[0] === 'hook') {
  const payload = JSON.parse(readFileSync(0, 'utf8'))
  record(payload)
  const event = payload.hook_event_name
  if (event === 'UserPromptSubmit') {
    process.stdout.write(JSON.stringify({
      hookSpecificOutput: { hookEventName: event, additionalContext: 'prompt context' },
    }))
  } else if (event === 'PostToolUse' && payload.tool_name === 'bash') {
    process.stdout.write(JSON.stringify({
      hookSpecificOutput: { hookEventName: event, additionalContext: 'tool context' },
    }))
  } else if (event === 'Stop') {
    process.stdout.write(JSON.stringify(payload.stop_hook_active === true
      ? {}
      : { decision: 'block', reason: 'continue with the private task ticket' }))
  } else {
    process.stdout.write('{}')
  }
  process.exit(0)
}

if (args[0] === 'ask') {
  record(null)
  const prompt = args[1]
  if (prompt === 'First question') {
    process.stdout.write(JSON.stringify({
      status: 'answered',
      actionLabel: 'Allow',
    }))
    process.exit(0)
  }
  if (prompt === 'Custom question') {
    process.stdout.write(JSON.stringify({
      status: 'answered',
      actionLabel: '',
      text: 'typed answer',
    }))
    process.exit(0)
  }
  if (prompt === 'Combined question') {
    process.stdout.write(JSON.stringify({
      status: 'answered',
      actionLabel: 'Allow',
      text: 'extra detail',
    }))
    process.exit(0)
  }
  process.stdout.write(JSON.stringify({ status: prompt === 'Timeout question' ? 'timeout' : 'dismissed' }))
  process.exit(2)
}

if (args[0] === 'say' || args[0] === 'act') {
  record(null)
  if (args.includes('please-fail')) {
    process.stderr.write('action unavailable now\\n')
    process.exit(1)
  }
  process.exit(0)
}

process.exit(1)
`)
chmodSync(paw, 0o755)
process.env.PAW_BIN = paw
process.env.PAWSIDE_TEST_LOG = log

const plugin = await import(pathToFileURL(join(import.meta.dirname, 'index.js')).href)

function calls() {
  try {
    return readFileSync(log, 'utf8').trim().split('\n').filter(Boolean).map(line => JSON.parse(line))
  } catch {
    return []
  }
}

async function waitFor(predicate, message) {
  const deadline = Date.now() + 3000
  while (Date.now() < deadline) {
    if (predicate(calls())) return
    await new Promise(resolve => setTimeout(resolve, 20))
  }
  assert.fail(message)
}

class FakeContext {
  constructor() {
    this.handlers = new Map()
    this.sections = []
    this.commandMap = new Map()
    this.warnings = []
    this.logger = { warn: message => this.warnings.push(String(message)) }
    this.systemPrompt = { section: section => this.sections.push(section) }
    this.commandsService = {
      register: command => this.commandMap.set(command.name, command),
    }
    this.commands = this.commandsService
  }

  on(event, handler) {
    const current = this.handlers.get(event) ?? []
    current.push(handler)
    this.handlers.set(event, current)
    return () => {}
  }
}

function makeContext() {
  const ctx = new FakeContext()
  plugin.apply(ctx)
  return ctx
}

async function emit(ctx, event, ...args) {
  let result
  for (const handler of ctx.handlers.get(event) ?? []) {
    result = await handler(...args)
  }
  return result
}

async function waterfall(ctx, event, payload, next) {
  return waterfallArgs(ctx, event, [payload], next)
}

async function waterfallArgs(ctx, event, args, next) {
  const handlers = ctx.handlers.get(event) ?? []
  let index = 0
  const invoke = async () => {
    const handler = handlers[index]
    index += 1
    return handler === undefined ? next() : handler(...args, invoke)
  }
  return invoke()
}

function humanMessage(id = 'human-1', text = 'hello') {
  return {
    id,
    role: 'user',
    content: [{ type: 'text', text }],
    source: { kind: 'user' },
  }
}

function session(id = '00000000-0000-4000-8000-000000000001', header = {}) {
  return { id, header }
}

function agentOf(currentSession) {
  const steered = []
  return {
    session: currentSession,
    steered,
    steer(message) {
      steered.push(message)
    },
  }
}

function lastIndex(match) {
  const values = calls()
  for (let index = values.length - 1; index >= 0; index -= 1) {
    if (match(values[index])) return index
  }
  return -1
}

test('exports the dsh plugin metadata and registers guidance and /paw', () => {
  assert.equal(plugin.name, 'pawside-dsh')
  assert.deepEqual(plugin.inject, ['systemPrompt', 'commands'])
  const ctx = makeContext()
  assert.equal(ctx.sections.length, 1)
  assert.equal(ctx.sections[0].name, 'pawside:companion')
  assert.match(ctx.sections[0].text, /mcp__pawside__paw_ask_user/u)
  assert.equal(ctx.commandMap.has('paw'), true)
})

test('session lifecycle, tool context, follow-up, interrupt, errors, and subagents use the desktop protocol', async () => {
  const ctx = makeContext()
  const rootSession = session()
  const root = agentOf(rootSession)
  const before = calls().length
  await emit(ctx, 'agent/created', { agent: root, source: 'startup' })
  await waitFor(values => values.slice(before).some(call => call.payload?.hook_event_name === 'SessionStart'),
    'SessionStart was not sent')

  let start = calls().slice(before).find(call => call.payload?.hook_event_name === 'SessionStart')
  assert.equal(start.payload.session_id, `dsh-${rootSession.id}`)
  assert.equal(start.payload.session_source, 'codex-desktop')
  assert.equal('turn_id' in start.payload, false)

  await emit(ctx, 'session/event', rootSession, { type: 'turn/start', data: { turn: 7 } })
  const promptCallCount = calls().filter(call => call.payload?.hook_event_name === 'UserPromptSubmit').length
  const message = humanMessage('human-7')
  const decision = await waterfall(ctx, 'agent/pre-step', {
    agent: root,
    messages: [message],
    turn: 7,
    step: 1,
    modelSelection: { provider: 'deepseek', model: 'deepseek-chat' },
  }, async () => ({ kind: 'enter', messages: [message] }))
  assert.equal(decision.messages.length, 2)
  assert.equal(decision.messages[1].source.kind, 'pawside')
  assert.match(decision.messages[1].content[0].text, /prompt context/u)
  const promptCall = calls().filter(call => call.payload?.hook_event_name === 'UserPromptSubmit').at(-1)
  assert.equal(promptCall.payload.turn_id, 'dsh-turn-7')
  assert.equal(promptCall.payload.session_source, 'codex-desktop')
  assert.equal(promptCall.payload.model, 'deepseek-chat')
  assert.equal(calls().filter(call => call.payload?.hook_event_name === 'UserPromptSubmit').length,
    promptCallCount + 1)

  await waterfall(ctx, 'agent/pre-step', {
    agent: root,
    messages: [message],
    turn: 7,
    step: 2,
    modelSelection: { provider: 'deepseek', model: 'deepseek-chat' },
  }, async () => ({ kind: 'enter', messages: [message] }))
  assert.equal(calls().filter(call => call.payload?.hook_event_name === 'UserPromptSubmit').length,
    promptCallCount + 1)

  const toolBefore = calls().length
  await emit(ctx, 'session/event', rootSession, {
    type: 'tool/call',
    data: { turn: 7, step: 2, callId: 'call-1', name: 'bash', arguments: '{}' },
  })
  await waitFor(values => values.slice(toolBefore).some(call => call.payload?.hook_event_name === 'PreToolUse'),
    'PreToolUse was not sent')
  const preTool = calls().slice(toolBefore).find(call => call.payload?.hook_event_name === 'PreToolUse')
  assert.equal(preTool.payload.tool_name, 'bash')
  assert.equal(preTool.payload.turn_id, 'dsh-turn-7')
  assert.equal(preTool.payload.model, 'deepseek-chat')
  const postDecision = await waterfallArgs(ctx, 'tools/post-execute', [{
    agent: root,
    name: 'bash',
    callId: 'call-1',
    signal: new AbortController().signal,
  }, { isError: false }], async () => ({ kind: 'accept', additionalContexts: [] }))
  assert.equal(postDecision.additionalContexts.length, 1)
  assert.match(postDecision.additionalContexts[0].content[0].text, /tool context/u)

  const stopBefore = calls().length
  await emit(ctx, 'agent/turn-stopping', {
    agent: root,
    turn: 7,
    signal: new AbortController().signal,
  })
  assert.equal(root.steered.length, 1)
  assert.equal(root.steered[0].source.kind, 'pawside')
  const firstStop = calls().slice(stopBefore).find(call => call.payload?.hook_event_name === 'Stop')
  assert.equal(firstStop.payload.stop_hook_active, false)

  await emit(ctx, 'agent/turn-stopping', {
    agent: root,
    turn: 7,
    signal: new AbortController().signal,
  })
  assert.equal(root.steered.length, 1)
  const secondStop = calls().filter(call => call.payload?.hook_event_name === 'Stop').at(-1)
  assert.equal(secondStop.payload.stop_hook_active, true)
  const stopCount = calls().filter(call => call.payload?.hook_event_name === 'Stop').length
  await emit(ctx, 'session/event', rootSession, {
    type: 'turn/end',
    data: { turn: 7, reason: { kind: 'completed' } },
  })
  assert.equal(calls().filter(call => call.payload?.hook_event_name === 'Stop').length, stopCount)

  await emit(ctx, 'session/event', rootSession, { type: 'turn/start', data: { turn: 8 } })
  const interruptBefore = calls().length
  await emit(ctx, 'session/event', rootSession, {
    type: 'turn/end',
    data: { turn: 8, reason: { kind: 'aborted', reason: 'user' } },
  })
  await waitFor(values => values.slice(interruptBefore).some(call => call.payload?.hook_event_name === 'Interrupt'),
    'Interrupt was not sent')

  const errorBefore = calls().length
  await emit(ctx, 'session/event', rootSession, { type: 'turn/start', data: { turn: 9 } })
  await emit(ctx, 'agent/error', { agent: root, turn: 9, step: 1, error: new Error('failed') })
  await waitFor(values => values.slice(errorBefore).some(call => call.payload?.hook_event_name === 'PostModelRequest'
    && call.payload.status === 'failed'), 'failed PostModelRequest was not sent')

  const childSession = session('00000000-0000-4000-8000-000000000002', {
    origin: 'subagent',
    parentSession: rootSession.id,
  })
  const child = agentOf(childSession)
  await emit(ctx, 'session/event', rootSession, { type: 'turn/start', data: { turn: 10 } })
  const childBefore = calls().length
  await emit(ctx, 'agent/created', { agent: child, source: 'startup' })
  await waitFor(values => values.slice(childBefore).some(call => call.payload?.hook_event_name === 'SubagentStart'),
    'SubagentStart was not sent')
  const subagentStart = calls().slice(childBefore).find(call => call.payload?.hook_event_name === 'SubagentStart')
  assert.equal(subagentStart.payload.session_id, `dsh-${rootSession.id}`)
  assert.equal(subagentStart.payload.turn_id, 'dsh-turn-10')

  const promptCallsBeforeChild = calls().filter(call => call.payload?.hook_event_name === 'UserPromptSubmit').length
  await emit(ctx, 'session/event', childSession, { type: 'turn/start', data: { turn: 1 } })
  await waterfall(ctx, 'agent/pre-step', {
    agent: child,
    messages: [humanMessage('child-human', 'child work')],
    turn: 1,
    step: 1,
    modelSelection: { provider: 'deepseek', model: 'deepseek-chat' },
  }, async () => ({ kind: 'enter', messages: [humanMessage('child-human', 'child work')] }))
  assert.equal(calls().filter(call => call.payload?.hook_event_name === 'UserPromptSubmit').length,
    promptCallsBeforeChild)
  await emit(ctx, 'agent/disposed', { agent: child })
  await waitFor(values => values.some(call => call.payload?.hook_event_name === 'SubagentStop'
    && call.payload.session_id === `dsh-${rootSession.id}`), 'SubagentStop was not sent')

  const endBefore = calls().length
  await emit(ctx, 'agent/disposed', { agent: root })
  await emit(ctx, 'session/disposed', rootSession)
  await waitFor(values => values.slice(endBefore).some(call => call.payload?.hook_event_name === 'SessionEnd'),
    'SessionEnd was not sent')
  assert.equal(calls().slice(endBefore).filter(call => call.payload?.hook_event_name === 'SessionEnd').length, 1)
  assert.equal('turn_id' in calls().slice(endBefore).find(
    call => call.payload?.hook_event_name === 'SessionEnd').payload, false)
})

test('approval stays native while Paw only receives a permission status', async () => {
  const ctx = makeContext()
  const currentSession = session('00000000-0000-4000-8000-000000000011')
  const agent = agentOf(currentSession)
  await emit(ctx, 'agent/created', { agent, source: 'startup' })
  await emit(ctx, 'session/event', currentSession, { type: 'turn/start', data: { turn: 3 } })
  const before = calls().length
  const outcome = await waterfall(ctx, 'approval/request', {
    agent,
    toolName: 'bash',
    reason: 'needs permission',
  }, async () => 'allowed-once')
  assert.equal(outcome, 'allowed-once')
  await waitFor(values => values.slice(before).some(call => call.payload?.hook_event_name === 'PermissionRequest'),
    'PermissionRequest was not sent')
  const status = calls().slice(before).find(call => call.payload?.hook_event_name === 'PermissionRequest')
  assert.equal(status.payload.tool_name, 'bash')
  assert.equal(calls().slice(before).some(call => call.args[0] === 'ask'), false)
})

test('model requests and compaction report stage status with the active model', async () => {
  const ctx = makeContext()
  const currentSession = session('00000000-0000-4000-8000-000000000031')
  const agent = agentOf(currentSession)
  await emit(ctx, 'agent/created', { agent, source: 'startup' })
  await emit(ctx, 'session/event', currentSession, { type: 'turn/start', data: { turn: 5 } })
  const message = humanMessage('human-5')
  const before = calls().length
  await waterfall(ctx, 'agent/pre-step', {
    agent,
    messages: [message],
    turn: 5,
    step: 1,
    modelSelection: { provider: 'deepseek', model: 'deepseek-chat' },
  }, async () => ({ kind: 'enter', messages: [message] }))

  await emit(ctx, 'session/event', currentSession, { type: 'step/start', data: { turn: 5, step: 1 } })
  await emit(ctx, 'session/event', currentSession, {
    type: 'assistant/message',
    data: { turn: 5, step: 1 },
  })
  await emit(ctx, 'session/event', currentSession, { type: 'step/end', data: { turn: 5, step: 1 } })
  await emit(ctx, 'session/event', currentSession, { type: 'step/start', data: { turn: 5, step: 2 } })
  await emit(ctx, 'session/event', currentSession, { type: 'step/end', data: { turn: 5, step: 2 } })
  await emit(ctx, 'session/event', currentSession, { type: 'compaction/start', data: { turn: 5 } })
  await emit(ctx, 'session/event', currentSession, { type: 'compaction/end', data: { turn: null } })

  await waitFor((values) => {
    const seen = values.slice(before).map(call => call.payload?.hook_event_name)
    return seen.filter(name => name === 'PreModelRequest').length >= 2
      && seen.filter(name => name === 'PostModelRequest').length >= 2
      && seen.includes('PreCompact')
      && seen.includes('PostCompact')
  }, 'model and compaction events were not sent')

  const hooks = calls().slice(before)
    .map(call => call.payload)
    .filter(payload => payload?.session_id === `dsh-${currentSession.id}`)
  const preModel = hooks.filter(payload => payload.hook_event_name === 'PreModelRequest')
  assert.equal(preModel.every(payload => payload.turn_id === 'dsh-turn-5'), true)
  assert.equal(preModel.every(payload => payload.model === 'deepseek-chat'), true)
  const postModel = hooks.filter(payload => payload.hook_event_name === 'PostModelRequest')
  assert.deepEqual(postModel.map(payload => payload.status).toSorted(), ['completed', 'unknown'])
  assert.equal(postModel.every(payload => payload.model === 'deepseek-chat'), true)
  const preCompact = hooks.find(payload => payload.hook_event_name === 'PreCompact')
  assert.equal(preCompact.turn_id, 'dsh-turn-5')
  assert.equal(preCompact.model, 'deepseek-chat')
  const postCompact = hooks.find(payload => payload.hook_event_name === 'PostCompact')
  assert.equal(postCompact.turn_id, 'dsh-turn-5')
  assert.equal(postCompact.model, 'deepseek-chat')
})

test('Paw question cards answer generic single questions and fall back without inventing answers', async () => {
  const ctx = makeContext()
  const currentSession = session('00000000-0000-4000-8000-000000000021')
  const agent = agentOf(currentSession)
  await emit(ctx, 'agent/created', { agent, source: 'startup' })
  await emit(ctx, 'session/event', currentSession, { type: 'turn/start', data: { turn: 4 } })

  const answered = await waterfall(ctx, 'user-questions/request', {
    agent,
    signal: new AbortController().signal,
    questions: [{
      id: 'q1',
      question: 'First question',
      options: [{ label: 'Allow' }, { label: 'Deny' }],
    }],
  }, async () => ({ answers: [{ id: 'q1', selected: ['native'] }] }))
  assert.deepEqual(answered, {
    answers: [{ id: 'q1', selected: ['Allow'] }],
  })
  const ask = calls().filter(call => call.args[0] === 'ask').at(-1)
  assert.deepEqual(ask.args.slice(0, 6), ['ask', 'First question', '--source', 'dsh', '--timeout', '45'])
  assert.equal(ask.args.includes('--choice'), true)
  assert.equal(ask.args.includes('--no-sound'), true)
  assert.equal(ask.args.at(-1), '--input')

  const custom = await waterfall(ctx, 'user-questions/request', {
    agent,
    signal: new AbortController().signal,
    questions: [{ id: 'q2', question: 'Custom question', header: 'Pick one' }],
  }, async () => ({ answers: [] }))
  assert.deepEqual(custom, { answers: [{ id: 'q2', selected: [], custom: 'typed answer' }] })
  const customAsk = calls().filter(call => call.args[0] === 'ask').at(-1)
  const titleIndex = customAsk.args.indexOf('--title')
  assert.equal(titleIndex > 0, true)
  assert.equal(customAsk.args[titleIndex + 1], 'Pick one')

  const combined = await waterfall(ctx, 'user-questions/request', {
    agent,
    signal: new AbortController().signal,
    questions: [{ id: 'q2b', question: 'Combined question' }],
  }, async () => ({ answers: [] }))
  assert.deepEqual(combined, { answers: [{ id: 'q2b', selected: [], custom: 'extra detail' }] })

  const timeout = await waterfall(ctx, 'user-questions/request', {
    agent,
    signal: new AbortController().signal,
    questions: [{ id: 'q3', question: 'Timeout question' }],
  }, async () => ({ answers: [{ id: 'q3', selected: ['native'] }] }))
  assert.deepEqual(timeout, { answers: [{ id: 'q3', selected: ['native'] }] })

  const multi = await waterfall(ctx, 'user-questions/request', {
    agent,
    signal: new AbortController().signal,
    questions: [{
      id: 'q4',
      question: 'Choose several',
      multiSelect: true,
      options: [{ label: 'A' }, { label: 'B' }],
    }],
  }, async () => ({ answers: [{ id: 'q4', selected: ['A', 'B'] }] }))
  assert.deepEqual(multi, { answers: [{ id: 'q4', selected: ['A', 'B'] }] })

  const approvalIntent = await waterfall(ctx, 'user-questions/request', {
    agent,
    signal: new AbortController().signal,
    questions: [{
      id: 'q5',
      question: 'Approve permission',
      intent: { kind: 'approval', approve: 'Allow', reject: 'Deny' },
      options: [{ label: 'Allow' }, { label: 'Deny' }],
    }],
  }, async () => ({ answers: [{ id: 'q5', selected: ['Allow'] }] }))
  assert.deepEqual(approvalIntent, { answers: [{ id: 'q5', selected: ['Allow'] }] })

  const batch = await waterfall(ctx, 'user-questions/request', {
    agent,
    signal: new AbortController().signal,
    questions: [
      { id: 'q6', question: 'First question' },
      { id: 'q7', question: 'Timeout question' },
    ],
  }, async () => ({ answers: [{ id: 'q6', selected: ['native'] }, { id: 'q7', selected: ['native'] }] }))
  assert.deepEqual(batch, {
    answers: [{ id: 'q6', selected: ['native'] }, { id: 'q7', selected: ['native'] }],
  })
})

test('/paw sends say and act commands and reports usage errors', async () => {
  const ctx = makeContext()
  const command = ctx.commandMap.get('paw')
  const before = calls().length
  const say = await command.handler({ rawInput: ' say hello from dsh', signal: new AbortController().signal })
  assert.deepEqual(say, { kind: 'success', text: 'Pawside message sent.' })
  const act = await command.handler({
    rawInput: ' act greet --pet 66 --value 1',
    signal: new AbortController().signal,
  })
  assert.deepEqual(act, { kind: 'success', text: 'Pawside action sent.' })
  const invalid = await command.handler({ rawInput: 'unknown', signal: new AbortController().signal })
  assert.equal(invalid.kind, 'error')
  assert.match(invalid.text, /Usage:/u)
  const recorded = calls().filter(call => call.args[0] === 'say' || call.args[0] === 'act')
  assert.deepEqual(recorded[0].args, ['say', 'hello from dsh', '--source', 'dsh', '--ttl', '6'])
  assert.deepEqual(recorded[1].args, ['act', 'greet', '--source', 'dsh', '--pet', '66', '--value', '1'])
  const failed = await command.handler({
    rawInput: ' act greet --pet please-fail',
    signal: new AbortController().signal,
  })
  assert.equal(failed.kind, 'error')
  assert.match(failed.text, /action unavailable now/u)
})

test.after(() => {
  rmSync(temp, { recursive: true, force: true })
})
