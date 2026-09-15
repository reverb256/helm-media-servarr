#!/usr/bin/env node
// verify-mcp-recs.mjs — runnable gates for the arr-mcp / jellyfin-mcp k3s migration + recs workstream.
// Usage: node verify-mcp-recs.mjs G1 [G2 ...]   (no args = run all defined gates)
// Prints "GATE <id> PASS: <evidence>" or "GATE <id> FAIL: <evidence>"; exit 0 iff every requested gate passes.
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';

const NEXUS = 'j_kro@100.76.105.73';
const KC = 'sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml';
const ARR_URL = 'http://100.76.105.73:6060';
const JF_URL = 'http://100.76.105.73:8084';
const ARR_TOKEN = '45cc8e6ad481d7e7a828f9ffaf41d7e671070407766188c4626059dc0b6c9f78';
const JF_TOKEN = '7388d30ff65dd468a892b4c9d05dc877b965b56b3595e4b8ca642348b5a85118';
const REPO = `${process.env.HOME}/Work/Projects/arr-k3s-migration`;
const SKILL = `${process.env.HOME}/.hermes/skills/infrastructure/arr-media-stack/SKILL.md`;
const MONITOR = `${process.env.HOME}/.hermes/scripts/media-mcp-health.sh`;

function ssh(cmd, timeoutMs = 30000) {
  return execFileSync('ssh', ['-o', 'ConnectTimeout=15', NEXUS, cmd], { encoding: 'utf8', timeout: timeoutMs }).trim();
}
function curl(args, timeoutMs = 15000) {
  return execFileSync('curl', ['-s', '--max-time', '10', ...args], { encoding: 'utf8', timeout: timeoutMs }).trim();
}
function pass(id, evidence) { return { id, ok: true, evidence }; }
function fail(id, evidence) { return { id, ok: false, evidence }; }

async function mcpCall(url, token, method, params, sessionId) {
  const headers = {
    'Content-Type': 'application/json',
    'Accept': 'application/json, text/event-stream',
    'Authorization': `Bearer ${token}`,
  };
  if (sessionId) headers['mcp-session-id'] = sessionId;
  const res = await fetch(`${url}/mcp`, {
    method: 'POST', headers,
    body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params }),
    signal: AbortSignal.timeout(20000),
  });
  const text = await res.text();
  return { status: res.status, text, sid: res.headers.get('mcp-session-id') };
}
function parseRpc(text) {
  const dataLines = text.split('\n').filter((l) => l.startsWith('data:'));
  const payload = dataLines.length ? dataLines.map((l) => l.slice(5).trim()).join('') : text;
  try { return JSON.parse(payload); } catch { return null; }
}
async function mcpInit(url, token) {
  const init = await mcpCall(url, token, 'initialize', {
    protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'unlazy-gate', version: '1.0' },
  });
  const parsed = parseRpc(init.text);
  let sid = init.sid;
  if (!sid) {
    const m = init.text.match(/mcp-session-id['":\s]+([A-Za-z0-9-]+)/i);
    if (m) sid = m[1];
  }
  if (sid) {
    try { await mcpCall(url, token, 'notifications/initialized', {}, sid); } catch { /* notification may 202 */ }
  }
  return { parsed, sid, raw: init.text };
}

async function G1() {
  const cfg = ssh('cat /data/media/config/arr-mcp/config.yaml');
  const need = ['sonarr', 'radarr', 'prowlarr', 'bazarr', 'seerr', 'qbittorrent'];
  const missing = need.filter((n) => !new RegExp(`^  ${n}:`, 'm').test(cfg));
  const hostUrls = (cfg.match(/http:\/\/nexus:\d+/g) || []).length;
  if (missing.length) return fail('G1', `missing service blocks: ${missing.join(',')}`);
  if (hostUrls) return fail('G1', `${hostUrls} unreachable host URL(s) http://nexus:* remain`);
  return pass('G1', `6 services present (${need.join(',')}), zero http://nexus: URLs`);
}

async function G2() {
  const ready = ssh(`${KC} get deploy arr-mcp -n media -o jsonpath='{.status.readyReplicas}'`);
  if (ready !== '1') return fail('G2', `arr-mcp readyReplicas=${ready || 'none'}`);
  const ui = curl(['-o', '/dev/null', '-w', '%{http_code}', `${ARR_URL}/`]);
  if (!['200', '301', '302', '308'].includes(ui)) return fail('G2', `arr-mcp UI http ${ui}`);
  const { parsed } = await mcpInit(ARR_URL, ARR_TOKEN);
  if (!parsed || !parsed.result || !parsed.result.serverInfo) {
    return fail('G2', `MCP initialize failed: ${JSON.stringify(parsed || 'unparseable').slice(0, 180)}`);
  }
  return pass('G2', `ready=1, UI ${ui}, serverInfo=${JSON.stringify(parsed.result.serverInfo).slice(0, 90)}`);
}

async function G3() {
  const ready = ssh(`${KC} get deploy jellyfin-mcp -n media -o jsonpath='{.status.readyReplicas}'`);
  if (ready !== '1') return fail('G3', `jellyfin-mcp readyReplicas=${ready || 'none'}`);
  const health = curl(['-o', '/dev/null', '-w', '%{http_code}', `${JF_URL}/health`]);
  if (health !== '200') return fail('G3', `jellyfin-mcp /health http ${health}`);
  const spec = JSON.parse(ssh(`${KC} get deploy jellyfin-mcp -n media -o json`));
  const env = (spec.spec.template.spec.containers[0].env || []);
  const uid = (env.find((e) => e.name === 'JELLYFIN_USER_ID') || {}).value || '';
  const isUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(uid);
  const isZero = /^0{8}-0{4}-0{4}-0{4}-0{12}$/.test(uid);
  if (!isUuid || isZero) return fail('G3', `JELLYFIN_USER_ID=${uid || '(unset)'} (uuid=${isUuid}, zero=${isZero})`);
  return pass('G3', `ready=1, /health 200, JELLYFIN_USER_ID=${uid}`);
}

async function G4() {
  const { sid, parsed } = await mcpInit(JF_URL, JF_TOKEN);
  if (!parsed || !parsed.result || !parsed.result.serverInfo) return fail('G4', 'jellyfin-mcp initialize failed');
  let tools = await mcpCall(JF_URL, JF_TOKEN, 'tools/list', {}, sid);
  let trpc = parseRpc(tools.text);
  if ((!trpc || !trpc.result) && sid) {
    tools = await mcpCall(JF_URL, JF_TOKEN, 'tools/list', {}, sid);
    trpc = parseRpc(tools.text);
  }
  const list = trpc && trpc.result && trpc.result.tools ? trpc.result.tools : null;
  if (!list || list.length < 10) return fail('G4', `tools/list returned ${list ? list.length : 'no'} tools`);
  return pass('G4', `initialized, ${list.length} tools listed`);
}

async function G5() {
  const { sid } = await mcpInit(ARR_URL, ARR_TOKEN);
  const tl = await mcpCall(ARR_URL, ARR_TOKEN, 'tools/list', {}, sid);
  const trpc = parseRpc(tl.text);
  const tools = trpc && trpc.result && trpc.result.tools ? trpc.result.tools.map((t) => t.name) : [];
  if (!tools.length) return fail('G5', 'arr-mcp tools/list empty');
  const pref = tools.filter((n) => /(list|get|status|health|queue|calendar|search)/i.test(n));
  const candidates = (pref.length ? pref : tools).slice(0, 4);
  for (const name of candidates) {
    try {
      const call = await mcpCall(ARR_URL, ARR_TOKEN, 'tools/call', { name, arguments: {} }, sid);
      const crpc = parseRpc(call.text);
      const res = crpc && crpc.result;
      if (res && !res.isError) {
        const chars = JSON.stringify(res.content || res).length;
        if (chars > 2) return pass('G5', `called ${name} -> ${chars} chars of live data; ${tools.length} tools total`);
      }
    } catch { /* try next candidate */ }
  }
  return fail('G5', `no arg-free read tool among ${candidates.join(', ')} returned data`);
}

function G6() {
  let liveOk = false, liveOut = '';
  try { liveOut = execFileSync('bash', [MONITOR], { encoding: 'utf8', timeout: 40000 }).trim(); liveOk = true; }
  catch (e) { liveOut = String(e.stdout || e.message).slice(0, 160); }
  if (!liveOk) return fail('G6', `monitor failed on live endpoints: ${liveOut}`);
  let negOk = false;
  try {
    execFileSync('bash', [MONITOR, '--arr', 'http://127.0.0.1:59999', '--jf', 'http://127.0.0.1:59999'], { encoding: 'utf8', timeout: 40000 });
  } catch (e) { negOk = (e.status !== 0); }
  if (!negOk) return fail('G6', 'negative control: monitor did NOT fail on dead ports');
  return pass('G6', `live run: ${liveOut.replace(/\n/g, '; ')} | negative control exited non-zero`);
}

function G7() {
  const out = (k) => { try { return execFileSync('hermes', ['config', 'get', `mcp_servers.${k}.url`], { encoding: 'utf8', timeout: 20000 }).trim(); } catch (e) { return `ERR ${e.message}`; } };
  const a = out('arr-mcp'), j = out('jellyfin-mcp');
  if (!a.includes(`${ARR_URL}/mcp`)) return fail('G7', `arr-mcp url: ${a}`);
  if (!j.includes(`${JF_URL}/mcp`)) return fail('G7', `jellyfin-mcp url: ${j}`);
  return pass('G7', `arr-mcp=${a} | jellyfin-mcp=${j}`);
}

function G8() {
  const results = [];
  for (const name of ['arr-mcp', 'jellyfin-mcp']) {
    try {
      const out = execFileSync('hermes', ['mcp', 'test', name], { encoding: 'utf8', timeout: 90000, stdio: ['ignore', 'pipe', 'pipe'] });
      results.push(`${name}: OK (${out.trim().split('\n').slice(-1)[0].slice(0, 80)})`);
    } catch (e) {
      const msg = String(e.stdout || '') + String(e.stderr || '');
      results.push(`${name}: FAIL (${msg.trim().slice(0, 140)})`);
    }
  }
  const bad = results.filter((r) => r.includes(': FAIL'));
  if (bad.length) return fail('G8', results.join(' | '));
  return pass('G8', results.join(' | '));
}

function G9() {
  let committed = '';
  try { committed = execFileSync('git', ['-C', REPO, 'log', '-1', '--format=%H %s', '--', 'manifests/media-mcp.yaml'], { encoding: 'utf8', timeout: 15000 }).trim(); } catch { /* noop */ }
  if (!committed) return fail('G9', 'manifests/media-mcp.yaml not committed');
  let doc = '';
  try { doc = readFileSync(SKILL, 'utf8'); } catch { /* noop */ }
  const hasArr = doc.includes('arr-mcp');
  const hasJf = doc.includes('jellyfin-mcp');
  if (!hasArr || !hasJf) return fail('G9', `skill doc missing arr-mcp=${hasArr} jellyfin-mcp=${hasJf}`);
  return pass('G9', `commit: ${committed.slice(0, 60)} | skill documents both MCP servers`);
}

const GATES = { G1, G2, G3, G4, G5, G6, G7, G8, G9 };
const requested = process.argv.slice(2).length ? process.argv.slice(2) : Object.keys(GATES);
let allOk = true;
for (const id of requested) {
  const fn = GATES[id];
  if (!fn) { console.log(`GATE ${id} FAIL: unknown gate`); allOk = false; continue; }
  try {
    const r = await fn();
    console.log(`GATE ${r.id} ${r.ok ? 'PASS' : 'FAIL'}: ${r.evidence}`);
    if (!r.ok) allOk = false;
  } catch (e) {
    console.log(`GATE ${id} FAIL: ${String(e.message || e).slice(0, 200)}`);
    allOk = false;
  }
}
process.exit(allOk ? 0 : 1);
