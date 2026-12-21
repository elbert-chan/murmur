#!/usr/bin/env node
// Murmur local transcription helper.
// Owns one warm transcribe.cpp model and exchanges newline-delimited JSON with
// the native macOS app over stdin/stdout. No audio or text leaves this machine.

import readline from 'node:readline';
import { TranscribeModel, setLogHandler } from 'transcribe-cpp';

let model = null;
let loadedPath = null;
let draftModel = null;
let draftLoadedPath = null;
let draftSession = null;
let activeStream = null;
let queue = Promise.resolve();
let activeAbort = null;
let shuttingDown = false;

function send(message) {
  process.stdout.write(JSON.stringify(message) + '\n');
}

function logError(error) {
  const message = error && error.stack ? error.stack : String(error);
  try { process.stderr.write(`[murmur-helper] ${message}\n`); } catch {}
}

// Keep library diagnostics out of stdout, which is reserved for JSON frames.
try {
  setLogHandler((level, message) => {
    if (level === 'error' || level === 'warn') {
      try { process.stderr.write(`[transcribe.cpp:${level}] ${message}\n`); } catch {}
    }
  });
} catch {}

function describeError(error) {
  if (!error) return 'Unknown transcription error';
  const name = error.name || '';
  const message = error.message || String(error);
  return name && !message.includes(name) ? `${name}: ${message}` : message;
}

function decodePcm(encoded) {
  if (typeof encoded !== 'string') throw new Error('pcm (base64 float32) is required');
  const buffer = Buffer.from(encoded, 'base64');
  if (buffer.length < 4 || buffer.length % 4 !== 0) throw new Error('Invalid PCM payload');
  const copy = new ArrayBuffer(buffer.length);
  new Uint8Array(copy).set(buffer);
  return new Float32Array(copy);
}

async function resetDraftStream() {
  if (activeStream) {
    try { activeStream.reset(); } catch {}
    activeStream = null;
  }
  if (draftSession) {
    try { draftSession.dispose(); } catch {}
    draftSession = null;
  }
}

async function disposeDraftModel() {
  await resetDraftStream();
  if (draftModel) {
    try { draftModel.dispose(); } catch {}
    draftModel = null;
    draftLoadedPath = null;
  }
}

async function handleLoad(request) {
  if (typeof request.modelPath !== 'string' || request.modelPath.length === 0) {
    throw new Error('modelPath is required');
  }
  const started = Date.now();
  if (loadedPath !== request.modelPath) {
    if (model) {
      try { model.dispose(); } catch {}
      model = null;
      loadedPath = null;
    }
    model = await TranscribeModel.load(request.modelPath, {});
    loadedPath = request.modelPath;
  }
  const device = model.device || {};
  send({
    id: request.id,
    type: 'loaded',
    ok: true,
    modelPath: loadedPath,
    backend: model.backend || '',
    device: device.description || '',
    arch: model.arch || '',
    variant: model.variant || '',
    elapsedMs: Date.now() - started
  });
}

async function handleTranscribe(request) {
  if (!model) throw new Error('No model is loaded. Send load first.');
  const pcm = decodePcm(request.pcm);

  activeAbort = new AbortController();
  const started = Date.now();
  try {
    const options = { signal: activeAbort.signal };
    if (request.language && request.language !== 'auto') options.language = request.language;
    const result = await model.transcribe(pcm, options);
    send({
      id: request.id,
      type: 'result',
      ok: true,
      text: result.text || '',
      rawText: result.rawText || '',
      language: result.language || '',
      elapsedMs: Date.now() - started,
      timings: result.timings || null
    });
  } finally {
    activeAbort = null;
  }
}

// MARK: Live draft stream (Nemotron streaming model)

async function handleStreamStart(request) {
  if (typeof request.modelPath !== 'string' || request.modelPath.length === 0) {
    throw new Error('modelPath is required');
  }
  const started = Date.now();
  if (draftLoadedPath !== request.modelPath) {
    await disposeDraftModel();
    draftModel = await TranscribeModel.load(request.modelPath, {});
    draftLoadedPath = request.modelPath;
  }
  await resetDraftStream();
  draftSession = draftModel.createSession();
  const options = { commitPolicy: 'stable_prefix' };
  if (request.language && request.language !== 'auto') options.language = request.language;
  activeStream = await draftSession.stream(options);
  const device = draftModel.device || {};
  send({
    id: request.id,
    type: 'streamStarted',
    ok: true,
    modelPath: draftLoadedPath,
    backend: draftModel.backend || '',
    device: device.description || '',
    elapsedMs: Date.now() - started
  });
}

async function handleStreamAudio(request) {
  if (!activeStream) throw new Error('No live draft stream is active');
  const pcm = decodePcm(request.pcm);
  const update = await activeStream.feed(pcm);
  const text = activeStream.text;
  send({
    id: request.id,
    type: 'streamUpdate',
    ok: true,
    committed: text.committed || '',
    tentative: text.tentative || '',
    full: text.full || '',
    committedChanged: !!update.committedChanged,
    tentativeChanged: !!update.tentativeChanged,
    revision: update.revision || 0,
    inputReceivedMs: update.inputReceivedMs || 0,
    audioCommittedMs: update.audioCommittedMs || 0
  });
}

async function handleStreamFinish(request) {
  if (!activeStream) throw new Error('No live draft stream is active');
  const update = await activeStream.finalize();
  const text = activeStream.text;
  const snapshot = activeStream.snapshot || {};
  const finalText = snapshot.text || text.full || '';
  const committed = text.committed || '';
  const language = snapshot.language || '';
  await resetDraftStream();
  send({
    id: request.id,
    type: 'streamFinal',
    ok: true,
    text: finalText,
    committed,
    language,
    isFinal: !!update.isFinal
  });
}

async function handleShutdown() {
  shuttingDown = true;
  if (activeAbort) { try { activeAbort.abort(); } catch {} }
  await disposeDraftModel();
  if (model) {
    try { model.dispose(); } catch {}
    model = null;
  }
  // Let the last response flush, then leave.
  setTimeout(() => process.exit(0), 30);
}

async function handleRequest(request) {
  try {
    switch (request.cmd) {
      case 'ping':
        send({ id: request.id, type: 'pong', ok: true });
        break;
      case 'load':
        await handleLoad(request);
        break;
      case 'transcribe':
        await handleTranscribe(request);
        break;
      case 'streamStart':
        await handleStreamStart(request);
        break;
      case 'streamAudio':
        await handleStreamAudio(request);
        break;
      case 'streamFinish':
        await handleStreamFinish(request);
        break;
      case 'streamCancel':
        await resetDraftStream();
        send({ id: request.id, type: 'streamCancelled', ok: true });
        break;
      case 'unload':
        await disposeDraftModel();
        if (model) { try { model.dispose(); } catch {} }
        model = null;
        loadedPath = null;
        send({ id: request.id, type: 'unloaded', ok: true });
        break;
      case 'shutdown':
        send({ id: request.id, type: 'bye', ok: true });
        await handleShutdown();
        break;
      default:
        throw new Error(`Unknown command: ${request.cmd}`);
    }
  } catch (error) {
    if (!shuttingDown) {
      logError(error);
      send({ id: request.id, type: 'error', ok: false, error: describeError(error) });
    }
  }
}

const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
rl.on('line', (line) => {
  if (!line.trim()) return;
  let request;
  try {
    request = JSON.parse(line);
  } catch (error) {
    send({ type: 'error', ok: false, error: 'Malformed JSON request' });
    return;
  }
  // Cancellation must bypass the model queue so it can abort an in-flight run.
  if (request.cmd === 'cancel') {
    if (activeAbort) { try { activeAbort.abort(); } catch {} }
    return;
  }
  queue = queue.then(() => handleRequest(request)).catch(logError);
});

rl.on('close', () => {
  if (!shuttingDown) {
    if (draftModel) { try { draftModel.dispose(); } catch {} }
    if (model) { try { model.dispose(); } catch {} }
  }
  process.exit(0);
});

process.on('uncaughtException', (error) => {
  logError(error);
});
process.on('unhandledRejection', (error) => {
  logError(error);
});

send({ type: 'ready', version: 1, pid: process.pid });
