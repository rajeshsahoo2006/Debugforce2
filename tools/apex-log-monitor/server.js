#!/usr/bin/env node
/**
 * Apex Log Monitor Server
 * Streams sf apex log tail output in real-time and provides analysis endpoint.
 * Run: node server.js [--port 3456] [--org your-org-alias]
 */

const http = require('http');
const { spawn, execSync } = require('child_process');
const path = require('path');
const fs = require('fs');

const PORT = parseInt(process.env.PORT || process.argv.find((a) => a.startsWith('--port='))?.split('=')[1] || '3456', 10);
const ORG_ARG = process.argv.find((a) => a.startsWith('--org='));
const TARGET_ORG = ORG_ARG ? ORG_ARG.split('=')[1] : 'DEFAULT_TARGET_ORG';

// Apex log format: HH:MM:SS.mmm (micros)|EVENT_TYPE|... - match EVENT_TYPE after pipe
const ERROR_PATTERNS = [
  { pattern: /\|EXCEPTION_THROWN(?!\w)/g, label: 'EXCEPTION_THROWN', severity: 'error' },
  { pattern: /\|FATAL_ERROR(?!\w)/g, label: 'FATAL_ERROR', severity: 'error' },
  { pattern: /\|UNHANDLED_EXCEPTION(?!\w)/g, label: 'UNHANDLED_EXCEPTION', severity: 'error' },
  { pattern: /\|VALIDATION_FAIL(?!\w)/g, label: 'VALIDATION_FAIL', severity: 'error' },
  { pattern: /\|VALIDATION_FORMULA(?!\w)/g, label: 'VALIDATION_FORMULA', severity: 'warning' },
  { pattern: /\|LIMIT_USAGE(?!\w)/g, label: 'LIMIT_USAGE', severity: 'warning' },
  { pattern: /System\.LimitException/g, label: 'LIMIT_EXCEPTION', severity: 'error' },
  { pattern: /System\.Exception/g, label: 'SYSTEM_EXCEPTION', severity: 'error' },
  { pattern: /NullPointerException/g, label: 'NULL_POINTER', severity: 'error' },
  { pattern: /FATAL_ERROR|Apex script unhandled/g, label: 'FATAL', severity: 'error' },
];

function analyzeLogs(logContent) {
  const lines = logContent.split('\n');
  const errors = [];
  const errorTypes = new Set();

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    for (const { pattern, label, severity } of ERROR_PATTERNS) {
      const re = new RegExp(pattern.source, pattern.flags);
      if (re.test(line)) {
        errorTypes.add(label);
        const ctxBefore = lines.slice(Math.max(0, i - 1), i).join('\n');
        const ctxAfter = lines.slice(i + 1, Math.min(lines.length, i + 2)).join('\n');
        const shortLine = line.length > 120 ? line.slice(0, 120) + '…' : line;
        errors.push({
          line,
          type: label,
          severity,
          context: `${ctxBefore}\n>>> ${shortLine} <<<\n${ctxAfter}`,
        });
        break;
      }
    }
  }

  let summary;
  if (errors.length === 0) {
    summary = '✅ No errors, exceptions, or warnings detected in this log.';
  } else {
    summary = `🚨 Found ${errors.length} issue(s): ${[...errorTypes].join(', ')}`;
  }

  let report = `${summary}\n`;
  if (errors.length > 0) {
    report += '\n--- Errors ---\n';
    errors.forEach((err, i) => {
      const shortLine = err.line.trim().length > 100 ? err.line.trim().slice(0, 100) + '…' : err.line.trim();
      report += `[${i + 1}] ${err.type}: ${shortLine}\n`;
    });
    report += '\n--- Quick fixes ---\n';
    if (errors.some((e) => e.type.includes('VALIDATION'))) report += '• Validation: Check rule formula/criteria\n';
    if (errors.some((e) => e.type.includes('EXCEPTION') || e.type === 'FATAL')) report += '• Apex: Add try/catch, validate inputs\n';
    if (errors.some((e) => e.type.includes('LIMIT'))) report += '• Limits: Optimize SOQL/DML, use bulk patterns\n';
  }
  return { report, errors };
}

const LOGS_DIR = path.join(process.cwd(), '.debugforce', 'logs');
const TAIL_LOG_FILE = 'apex-tail.log';

let tailProcess = null;
let logBuffer = [];
let logFileStream = null;
let currentLogPath = null;

function getLogFilePath() {
  return path.join(LOGS_DIR, TAIL_LOG_FILE);
}

function startTail(orgAlias) {
  if (tailProcess) {
    tailProcess.kill('SIGTERM');
    tailProcess = null;
  }
  if (logFileStream) {
    try {
      logFileStream.end();
    } catch (e) {
      /* ignore */
    }
    logFileStream = null;
  }
  logBuffer = [];
  currentLogPath = null;

  try {
    if (!fs.existsSync(LOGS_DIR)) {
      fs.mkdirSync(LOGS_DIR, { recursive: true });
    }
  } catch (e) {
    console.error('Failed to create logs dir:', e.message);
  }

  const logPath = getLogFilePath();
  try {
    logFileStream = fs.createWriteStream(logPath, { flags: 'w' });
    currentLogPath = logPath;
  } catch (e) {
    console.error('Failed to create log file:', e.message);
  }

  const org = orgAlias?.trim() || (ORG_ARG ? TARGET_ORG : null);
  const args = ['apex', 'tail', 'log', '--debug-level', 'DEBUG'];
  if (org) args.push('--target-org', org);
  tailProcess = spawn('sf', args, {
    stdio: ['ignore', 'pipe', 'pipe'],
    shell: true,
    cwd: process.cwd(),
  });

  const writeToFile = (text) => {
    if (logFileStream && logFileStream.writable) {
      logFileStream.write(text);
    }
  };

  tailProcess.stdout?.on('data', (chunk) => {
    const text = chunk.toString();
    logBuffer.push(text);
    writeToFile(text);
  });
  tailProcess.stderr?.on('data', (chunk) => {
    const text = chunk.toString();
    logBuffer.push(text);
    writeToFile(text);
  });
  tailProcess.on('close', (code) => {
    tailProcess = null;
    if (logFileStream) {
      try {
        logFileStream.end();
      } catch (e) {
        /* ignore */
      }
      logFileStream = null;
    }
  });
  return { ok: true, org: org || '(default)', logPath: currentLogPath ? `.debugforce/logs/${TAIL_LOG_FILE}` : null };
}

function stopTail() {
  if (tailProcess) {
    tailProcess.kill('SIGTERM');
    tailProcess = null;
  }
  if (logFileStream) {
    try {
      logFileStream.end();
    } catch (e) {
      /* ignore */
    }
    logFileStream = null;
  }
  return { ok: true, logPath: currentLogPath ? `.debugforce/logs/${TAIL_LOG_FILE}` : null };
}

function getLogs() {
  return logBuffer.join('');
}

const ORG_CACHE_TTL_MS = 2 * 60 * 1000; // 2 minutes
let orgCache = { orgs: [], expiresAt: 0 };

function getConnectedOrgs(forceRefresh = false) {
  if (!forceRefresh && Date.now() < orgCache.expiresAt) {
    return orgCache.orgs;
  }
  try {
    const out = execSync('sf org list --json', {
      encoding: 'utf8',
      cwd: process.cwd(),
      maxBuffer: 1024 * 1024,
      timeout: 60000, // sf org list can be slow when checking connection status
    });
    const raw = out?.trim();
    if (!raw) {
      orgCache = { orgs: [], expiresAt: Date.now() + ORG_CACHE_TTL_MS };
      return [];
    }
    const data = JSON.parse(raw);
    const result = data?.result || data;
    const scratchOrgs = result.scratchOrgs || [];
    const nonScratchOrgs = result.nonScratchOrgs || [];
    const other = result.other || [];
    const sandboxes = result.sandboxes || [];
    const all = [...scratchOrgs, ...nonScratchOrgs, ...other, ...sandboxes];
    const connected = all.filter((o) => o.connectedStatus === 'Connected');
    const orgs = connected.map((o) => ({
      alias: o.alias || o.username,
      username: o.username,
      orgId: o.orgId,
    }));
    orgCache = { orgs, expiresAt: Date.now() + ORG_CACHE_TTL_MS };
    return orgs;
  } catch (e) {
    console.error('getConnectedOrgs error:', e.message);
    return orgCache.orgs; // Return stale cache on error
  }
}

const HTML_PATH = path.join(__dirname, 'index.html');

const server = http.createServer((req, res) => {
  const url = new URL(req.url || '/', `http://localhost:${PORT}`);

  if (url.pathname === '/' && req.method === 'GET') {
    fs.readFile(HTML_PATH, (err, data) => {
      if (err) {
        res.writeHead(500);
        res.end('Failed to load UI');
        return;
      }
      res.writeHead(200, { 'Content-Type': 'text/html' });
      res.end(data);
    });
    return;
  }

  if (url.pathname === '/api/start' && req.method === 'POST') {
    let body = '';
    req.on('data', (c) => (body += c));
    req.on('end', () => {
      try {
        const { org } = JSON.parse(body || '{}');
        const result = startTail(org);
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify(result));
      } catch (e) {
        res.writeHead(400);
        res.end(JSON.stringify({ error: e.message }));
      }
    });
    return;
  }

  if (url.pathname === '/api/stop' && req.method === 'POST') {
    stopTail();
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ ok: true }));
    return;
  }

  if (url.pathname === '/api/orgs' && req.method === 'GET') {
    try {
      const forceRefresh = url.searchParams.get('refresh') === '1';
      const orgs = getConnectedOrgs(forceRefresh);
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ orgs }));
    } catch (e) {
      res.writeHead(500, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ error: e.message }));
    }
    return;
  }

  if (url.pathname === '/api/logs' && req.method === 'GET') {
    const logPath = currentLogPath ? `.debugforce/logs/${TAIL_LOG_FILE}` : null;
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ logs: getLogs(), logPath }));
    return;
  }

  if (url.pathname === '/api/analyze' && req.method === 'POST') {
    let body = '';
    req.on('data', (c) => (body += c));
    req.on('end', () => {
      try {
        const { logContent } = JSON.parse(body || '{}');
        const content = logContent || getLogs();
        const { report, errors } = analyzeLogs(content);
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ report, errors, hasErrors: errors.length > 0 }));
      } catch (e) {
        res.writeHead(400);
        res.end(JSON.stringify({ error: e.message }));
      }
    });
    return;
  }

  res.writeHead(404);
  res.end('Not found');
});

server.listen(PORT, () => {
  console.log(`Apex Log Monitor: http://localhost:${PORT}`);
  console.log(`Default org: ${ORG_ARG ? TARGET_ORG : '(project default - omit --target-org)'}`);
  console.log('Usage: Start log tail from UI, then click Analyze to analyze output.');
});
