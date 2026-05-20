const http = require('http');
const fs = require('fs');
const path = require('path');
const { spawn, spawnSync } = require('child_process');

const PORT = process.env.PORT ? Number(process.env.PORT) : 3310;
const APP_ROOT = path.resolve(__dirname, '..');
const WEBAPP_ROOT = __dirname;
const PUBLIC_DIR = path.join(WEBAPP_ROOT, 'public');
const REPORTS_DIR = path.join(WEBAPP_ROOT, 'reports');
const CONTROL_SCRIPT = path.join(APP_ROOT, 'lab_control.ps1');
// Keep reports in fallback PDF mode (no browser rendering, no extra windows).
const ENABLE_BROWSER_PDF = false;

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.pdf': 'application/pdf'
};

const jobs = new Map();
const runQueue = [];
let runningJobId = null;
let idCounter = 1;

const LAB_PARAM_HINTS = {
  lab3: [
    { key: 'loginName', label: 'Login Name', type: 'text', defaultValue: 'lab_user' },
    { key: 'loginPassword', label: 'Login Password', type: 'password', defaultValue: 'LabUser_2026_Str0ng!' },
    { key: 'roleName', label: 'Role Name', type: 'text', defaultValue: 'lab_reader' }
  ],
  lab4: [
    { key: 'backupPath', label: 'Backup Path', type: 'text', defaultValue: '/var/opt/mssql/data' }
  ],
  lab6: [
    { key: 'fullBackupTime', label: 'Full Backup Time (HH:mm)', type: 'text', defaultValue: '02:00' },
    { key: 'diffEveryHours', label: 'Diff Every Hours', type: 'number', defaultValue: 6 },
    { key: 'logEveryMinutes', label: 'Log Every Minutes', type: 'number', defaultValue: 15 }
  ],
  lab7: [
    { key: 'deadlockEmail', label: 'Deadlock Alert Email', type: 'text', defaultValue: 'senya8211@gmail.com' }
  ],
  lab8: [
    { key: 'forceRecreate', label: 'Force Recreate', type: 'boolean', defaultValue: false },
    { key: 'runPlannedFailover', label: 'Run Planned Failover', type: 'boolean', defaultValue: false },
    { key: 'skipSnapshot', label: 'Skip Snapshot', type: 'boolean', defaultValue: false },
    { key: 'skipErrorDemo', label: 'Skip Error Demo', type: 'boolean', defaultValue: false }
  ]
};

const BASE_CONNECTION_FIELDS = [
  { key: 'connectionMode', label: 'Connection Mode', type: 'select', options: ['container', 'host'], defaultValue: 'container' },
  { key: 'container', label: 'Container', type: 'select', options: ['sql1', 'sql2', 'sql3'], defaultValue: 'sql1' },
  { key: 'server', label: 'Server', type: 'text', defaultValue: 'localhost' },
  { key: 'port', label: 'Port', type: 'number', defaultValue: 1433 },
  { key: 'database', label: 'Database', type: 'text', defaultValue: 'master' },
  { key: 'login', label: 'Login', type: 'text', defaultValue: 'sa' },
  { key: 'password', label: 'Password', type: 'password', defaultValue: '' }
];

const SCRIPT_TARGET_OVERRIDES = {
  lab5: {
    '3.5.sql': 'sql3',
    'repser1.sql': 'sql1',
    'repser2.sql': 'sql3',
    '01_mirroringser_sql1_master_key.sql': 'sql1',
    '02_mirroringser_sql2_mirror.sql': 'sql2',
    '03_mirroringser_sql3_witness.sql': 'sql3',
    '04_mirroringser_sql1_backup_restore.sql': 'sql1',
    '05_mirroringser_sql2_restore_partner.sql': 'sql2',
    '06_mirroringser_sql1_final_witness.sql': 'sql1',
    '07_mirroring_stop_sql1.sql': 'sql1',
    '08_mirroring_stop_sql2.sql': 'sql2',
    '09_mirroring_stop_sql3.sql': 'sql3',
    'rep_test.sql': 'sql1',
    'rep_stop.sql': 'sql1'
  }
};

const HOST_PORT_BY_CONTAINER = {
  sql1: 14331,
  sql2: 14332,
  sql3: 14333
};

const HOST_SQLCMD_CANDIDATES = [
  'sqlcmd',
  'C:\\Program Files\\SqlCmd\\sqlcmd.exe',
  'C:\\Program Files\\Microsoft SQL Server\\Client SDK\\ODBC\\170\\Tools\\Binn\\sqlcmd.exe',
  'C:\\Program Files\\Microsoft SQL Server\\Client SDK\\ODBC\\180\\Tools\\Binn\\sqlcmd.exe'
];

function getDefaultTargetContainer(labName, fileName) {
  const explicitTarget = {
    'lab1|SQLFile2.sql': 'sql2',
    'lab1|типа связь.sql': 'sql2',
    'lab3|SQLQuery_secondser.sql': 'sql2'
  }[`${labName}|${fileName}`];
  if (explicitTarget) {
    return explicitTarget;
  }

  const byLab = SCRIPT_TARGET_OVERRIDES[labName];
  if (byLab && byLab[fileName]) {
    return byLab[fileName];
  }

  let m = fileName.match(/\(sql\s*([123])\)/i);
  if (m) {
    return `sql${m[1]}`;
  }
  m = fileName.match(/sql\s*([123])/i);
  if (m) {
    return `sql${m[1]}`;
  }
  m = fileName.match(/(?:ser|server|secondser)[_\-\s]*([123])/i);
  if (m) {
    return `sql${m[1]}`;
  }
  if (labName === 'lab7' && /(secondary|session_b)/i.test(fileName)) {
    return 'sql2';
  }
  return 'sql1';
}

function detectDefaultDatabase(sqlText) {
  const match = sqlText.match(/^\s*USE\s+\[?([a-zA-Z0-9_]+)\]?\s*;?/im);
  if (!match) {
    return 'master';
  }
  return match[1];
}

function extractTemplateParameters(text) {
  const params = new Set();
  const re = /\{\{\s*([a-zA-Z0-9_]+)\s*\}\}/g;
  for (;;) {
    const m = re.exec(text);
    if (!m) break;
    params.add(m[1]);
  }
  return [...params];
}

function ensureReportsDir() {
  if (!fs.existsSync(REPORTS_DIR)) {
    fs.mkdirSync(REPORTS_DIR, { recursive: true });
  }
}

function nowIso() {
  return new Date().toISOString();
}

function safeError(message, statusCode = 400) {
  const err = new Error(message);
  err.statusCode = statusCode;
  return err;
}

function sendJson(res, code, payload) {
  res.writeHead(code, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store'
  });
  res.end(JSON.stringify(payload));
}

function parseBody(req) {
  return new Promise((resolve, reject) => {
    let raw = '';
    req.on('data', (chunk) => {
      raw += chunk;
      if (raw.length > 1024 * 1024 * 5) {
        reject(safeError('Body too large', 413));
      }
    });
    req.on('end', () => {
      if (!raw) {
        resolve({});
        return;
      }
      try {
        resolve(JSON.parse(raw));
      } catch {
        reject(safeError('Invalid JSON body', 400));
      }
    });
    req.on('error', reject);
  });
}

function readComposePasswordFallback() {
  const composePath = path.join(APP_ROOT, 'docker-compose.yml');
  if (!fs.existsSync(composePath)) {
    return 'P@ssw0rd2026Str0ng!';
  }

  const content = fs.readFileSync(composePath, 'utf8');
  const match = content.match(/MSSQL_SA_PASSWORD\s*=\s*([^\r\n]+)/);
  if (!match) {
    return 'P@ssw0rd2026Str0ng!';
  }
  return match[1].trim();
}

function sanitizePath(p) {
  const resolved = path.resolve(APP_ROOT, p);
  if (!resolved.startsWith(APP_ROOT)) {
    throw safeError('Path is outside project root', 400);
  }
  return resolved;
}

function getAlternateLabDir(labName) {
  const match = /^lab(\d+)$/i.exec(labName);
  if (!match) {
    return null;
  }
  return path.join(APP_ROOT, 'скрипты', `скрипты лаба ${match[1]}`);
}

function resolveLabDir(labName) {
  const candidates = [path.join(APP_ROOT, labName)];
  const alt = getAlternateLabDir(labName);
  if (alt) {
    candidates.push(alt);
  }

  for (const candidate of candidates) {
    if (fs.existsSync(candidate)) {
      return candidate;
    }
  }

  return candidates[0];
}

function listAvailableLabNames() {
  const names = new Set();
  for (const entry of fs.readdirSync(APP_ROOT, { withFileTypes: true })) {
    if (entry.isDirectory() && /^lab\d+$/i.test(entry.name)) {
      names.add(entry.name.toLowerCase());
    }
  }

  const altRoot = path.join(APP_ROOT, 'скрипты');
  if (fs.existsSync(altRoot)) {
    for (const entry of fs.readdirSync(altRoot, { withFileTypes: true })) {
      if (!entry.isDirectory()) continue;
      const match = /^скрипты лаба\s+(\d+)$/i.exec(entry.name);
      if (match) {
        names.add(`lab${match[1]}`);
      }
    }
  }

  return [...names].sort((a, b) => a.localeCompare(b, 'en'));
}

function listLabsWithScripts() {
  const labDirs = listAvailableLabNames();

  return labDirs.map((labName) => {
    const abs = resolveLabDir(labName);
    const scripts = fs.readdirSync(abs, { withFileTypes: true })
      .filter((f) => f.isFile() && ['.sql', '.ps1'].includes(path.extname(f.name).toLowerCase()))
      .map((f) => {
        const ext = path.extname(f.name).toLowerCase();
        const fullPath = path.join(abs, f.name);
        const rawText = fs.readFileSync(fullPath, 'utf8');
        const targetContainer = getDefaultTargetContainer(labName, f.name);
        const defaultDatabase = ext === '.sql' ? detectDefaultDatabase(rawText) : 'master';
        const templateParameters = ext === '.sql' ? extractTemplateParameters(rawText) : [];
        return {
          name: f.name,
          extension: ext,
          relativePath: path.relative(APP_ROOT, fullPath).replace(/\\/g, '/'),
          targetContainer,
          defaultDatabase,
          templateParameters,
          suggestedFields: ext === '.sql' ? BASE_CONNECTION_FIELDS : []
        };
      })
      .sort((a, b) => a.name.localeCompare(b.name, 'en'));

    return {
      name: labName,
      parameters: LAB_PARAM_HINTS[labName] || [],
      scripts
    };
  });
}

function getContainerStatus() {
  const containers = ['sql1', 'sql2', 'sql3', 'mailhog'];
  return containers.map((name) => {
    const result = spawnSync('docker', ['ps', '-a', '--filter', `name=^/${name}$`, '--format', '{{.Names}}|{{.Status}}'], {
      cwd: APP_ROOT,
      encoding: 'utf8',
      timeout: 15000
    });

    if (result.status !== 0) {
      return { container: name, status: 'docker unavailable' };
    }

    const raw = (result.stdout || '').trim();
    if (!raw) {
      return { container: name, status: 'not found' };
    }

    const [container, status] = raw.split('|');
    return { container, status };
  });
}

function findScriptPath(relativePath) {
  if (typeof relativePath !== 'string' || !relativePath.trim()) {
    throw safeError('Field "relativePath" is required', 400);
  }
  const abs = sanitizePath(relativePath.trim());
  if (!fs.existsSync(abs)) {
    throw safeError('Script not found', 404);
  }
  return abs;
}

function applyTemplate(content, parameters) {
  if (!parameters || typeof parameters !== 'object') {
    return content;
  }

  return content.replace(/\{\{\s*([a-zA-Z0-9_]+)\s*\}\}/g, (match, key) => {
    if (parameters[key] === undefined || parameters[key] === null) {
      return match;
    }
    return String(parameters[key]);
  });
}

function isValidEmail(value) {
  if (typeof value !== 'string') return false;
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value.trim());
}

function isValidSqlPrincipalName(value) {
  if (typeof value !== 'string') return false;
  return /^[A-Za-z_][A-Za-z0-9_]{1,63}$/.test(value.trim());
}

function isValidTimeHHMM(value) {
  if (typeof value !== 'string') return false;
  return /^(?:[01]\d|2[0-3]):[0-5]\d$/.test(value.trim());
}

function normalizeConnection(connection = {}) {
  const mode = (connection.connectionMode || 'container').toLowerCase();
  const container = connection.container || 'sql1';
  const login = connection.login || 'sa';
  const password = connection.password || readComposePasswordFallback();
  const database = connection.database || 'master';
  const server = connection.server || (mode === 'host' ? '127.0.0.1' : 'localhost');

  const parsedPort = Number(connection.port);
  const defaultPort = mode === 'host'
    ? (HOST_PORT_BY_CONTAINER[container] || 14331)
    : 1433;
  const port = Number.isFinite(parsedPort) && parsedPort > 0 ? parsedPort : defaultPort;

  return {
    connectionMode: mode,
    container,
    server,
    port,
    login,
    password,
    database
  };
}

function buildSqlCommand(connection, sqlText) {
  const normalized = normalizeConnection(connection);
  const mode = normalized.connectionMode;
  const login = normalized.login;
  const password = normalized.password;
  const database = normalized.database;
  const port = normalized.port;
  const server = normalized.server;

  if (mode === 'container') {
    const container = normalized.container;
    const args = [
      'exec',
      '-i',
      container,
      '/opt/mssql-tools18/bin/sqlcmd',
      '-C',
      '-S',
      `${server},${port}`,
      '-U',
      login,
      '-P',
      password,
      '-d',
      database,
      '-f',
      '65001',
      '-b',
      '-r1'
    ];

    return {
      command: 'docker',
      args,
      stdinText: sqlText,
      env: {}
    };
  }

  const args = [
    '-S',
    `${server},${port}`,
    '-C',
    '-U',
    login,
    '-P',
    password,
    '-d',
    database,
    '-b'
  ];

  const hostSqlcmd = resolveHostSqlcmdCommand();
  if (!hostSqlcmd) {
    throw safeError('Host mode requires sqlcmd installed on host', 400);
  }

  return {
    command: hostSqlcmd,
    args,
    stdinText: sqlText,
    env: {}
  };
}

function getLabScriptPath(labName, fileName) {
  const labDir = resolveLabDir(labName);
  const filePath = path.join(labDir, fileName);
  if (!fs.existsSync(filePath)) {
    throw safeError(`Script not found: ${labName}/${fileName}`, 404);
  }
  return filePath;
}

function getLabScriptSpec(labName, fileName) {
  const filePath = getLabScriptPath(labName, fileName);
  const sqlText = fs.readFileSync(filePath, 'utf8');
  return {
    filePath,
    fileName,
    relativePath: path.relative(APP_ROOT, filePath).replace(/\\/g, '/'),
    sqlText,
    targetContainer: getDefaultTargetContainer(labName, fileName),
    defaultDatabase: detectDefaultDatabase(sqlText)
  };
}

function buildContainerConnection(container, database = 'master') {
  return {
    connectionMode: 'container',
    container,
    server: 'localhost',
    port: 1433,
    database,
    login: 'sa',
    password: readComposePasswordFallback()
  };
}

function delay(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function splitOutputLines(text) {
  return String(text || '')
    .replace(/\r/g, '')
    .split('\n')
    .map((line) => line.trimEnd())
    .filter((line) => line.length > 0);
}

function formatExecutionLines(title, result) {
  const lines = [`[${title}] exit=${result.exitCode}`];
  const stdoutLines = splitOutputLines(result.stdout);
  const stderrLines = splitOutputLines(result.stderr);
  if (stdoutLines.length) {
    lines.push(...stdoutLines);
  }
  if (stderrLines.length) {
    lines.push(...stderrLines);
  }
  if (!stdoutLines.length && !stderrLines.length) {
    lines.push('(no output)');
  }
  return lines;
}

function summarizeExecutionFailure(title, result) {
  const combined = [...splitOutputLines(result.stdout), ...splitOutputLines(result.stderr)];
  const excerpt = combined.slice(-12).join('\n') || 'No diagnostic output';
  return `${title} failed with exit code ${result.exitCode}.\n${excerpt}`;
}

function runProcessCapture(command, args, { stdinText = '', env = {} } = {}) {
  return new Promise((resolve, reject) => {
    const proc = spawn(command, args, {
      cwd: APP_ROOT,
      env: {
        ...process.env,
        SA_PASSWORD: process.env.SA_PASSWORD || readComposePasswordFallback(),
        ...env
      }
    });

    let stdout = '';
    let stderr = '';

    proc.stdout.on('data', (chunk) => {
      stdout += chunk.toString();
    });

    proc.stderr.on('data', (chunk) => {
      stderr += chunk.toString();
    });

    proc.on('error', reject);
    proc.on('close', (exitCode) => {
      resolve({
        exitCode: exitCode ?? -1,
        stdout,
        stderr
      });
    });

    if (stdinText && proc.stdin) {
      proc.stdin.write(stdinText);
      if (!stdinText.endsWith('\n')) {
        proc.stdin.write('\n');
      }
      proc.stdin.end();
    }
  });
}

async function executeSqlImmediate(connection, sqlText) {
  const runSpec = buildSqlCommand(connection, sqlText);
  const result = await runProcessCapture(runSpec.command, runSpec.args, {
    stdinText: runSpec.stdinText,
    env: runSpec.env
  });
  return {
    ...result,
    command: runSpec.command,
    args: runSpec.args
  };
}

async function executeLabSqlScript(labName, fileName) {
  const spec = getLabScriptSpec(labName, fileName);
  const result = await executeSqlImmediate(
    buildContainerConnection(spec.targetContainer, spec.defaultDatabase),
    spec.sqlText
  );
  return {
    ...spec,
    result
  };
}

function isSqlcmdAvailableOnHost() {
  return Boolean(resolveHostSqlcmdCommand());
}

function resolveHostSqlcmdCommand() {
  for (const candidate of HOST_SQLCMD_CANDIDATES) {
    const looksLikePath = candidate.includes('\\') || candidate.includes('/');
    if (looksLikePath && !fs.existsSync(candidate)) {
      continue;
    }

    const check = spawnSync(candidate, ['-?'], {
      cwd: APP_ROOT,
      encoding: 'utf8',
      timeout: 8000
    });
    if (check.status === 0) {
      return candidate;
    }
  }

  return null;
}

function buildControlArgs(action, extraArgs = []) {
  if (!fs.existsSync(CONTROL_SCRIPT)) {
    throw safeError('lab_control.ps1 not found', 500);
  }
  return ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', CONTROL_SCRIPT, '-Action', action, ...extraArgs];
}

function createJob({ title, command, args, env = {}, stdinText = '', metadata = {} }) {
  const id = `job-${Date.now()}-${idCounter++}`;
  const job = {
    id,
    title,
    command,
    args,
    env,
    stdinText,
    metadata,
    status: 'queued',
    createdAt: nowIso(),
    startedAt: null,
    endedAt: null,
    exitCode: null,
    logs: [],
    reportFile: null,
    reportPdfFile: null,
    subscribers: new Set()
  };

  jobs.set(id, job);
  runQueue.push(id);
  emitJobEvent(job, { type: 'queued', message: `Queued: ${title}` });
  pumpQueue();
  return job;
}

function appendLog(job, source, text) {
  const lines = text.replace(/\r/g, '').split('\n').filter((line) => line.length > 0);
  for (const line of lines) {
    const entry = `[${new Date().toLocaleTimeString('en-GB', { hour12: false })}] [${source}] ${line}`;
    job.logs.push(entry);
    if (job.logs.length > 5000) {
      job.logs.shift();
    }
    emitJobEvent(job, { type: 'log', line: entry });
  }
}

function emitJobEvent(job, event) {
  const payload = JSON.stringify({
    jobId: job.id,
    status: job.status,
    reportFile: job.reportFile,
    reportPdfFile: job.reportPdfFile,
    ...event
  });

  for (const sub of job.subscribers) {
    sub.write(`data: ${payload}\n\n`);
  }
}

function redactArgs(args = []) {
  const sanitized = [];
  let hideNext = false;
  for (const arg of args) {
    if (hideNext) {
      sanitized.push('***');
      hideNext = false;
      continue;
    }

    if (typeof arg === 'string' && /^(?:-P|-Password|-SqlPassword|-Lab3LoginPassword)$/i.test(arg)) {
      sanitized.push(arg);
      hideNext = true;
      continue;
    }

    if (typeof arg === 'string') {
      sanitized.push(arg.replace(/(password\s*=\s*)([^;\s]+)/ig, '$1***'));
    } else {
      sanitized.push(arg);
    }
  }
  return sanitized;
}

function redactSecrets(value, key = '') {
  if (value === null || value === undefined) return value;

  if (Array.isArray(value)) {
    return value.map((item) => redactSecrets(item, key));
  }

  if (typeof value === 'object') {
    const out = {};
    for (const [k, v] of Object.entries(value)) {
      if (/password|secret|token|pwd/i.test(k)) {
        out[k] = '***';
      } else {
        out[k] = redactSecrets(v, k);
      }
    }
    return out;
  }

  if (typeof value === 'string' && /password|secret|token|pwd/i.test(key)) {
    return '***';
  }
  return value;
}

function getDurationSeconds(job) {
  if (!job.startedAt || !job.endedAt) return null;
  const start = Date.parse(job.startedAt);
  const end = Date.parse(job.endedAt);
  if (!Number.isFinite(start) || !Number.isFinite(end) || end < start) return null;
  return Number(((end - start) / 1000).toFixed(3));
}

function detectLabName(job) {
  if (job.metadata && typeof job.metadata.lab === 'string') {
    return job.metadata.lab;
  }
  if (job.metadata && typeof job.metadata.relativePath === 'string') {
    const first = job.metadata.relativePath.replace(/\\/g, '/').split('/')[0];
    if (first) return first;
  }
  const m = job.title.match(/Run Lab:\s*([A-Za-z0-9_/-]+)/i);
  if (m) return m[1];
  return 'n/a';
}

function escapeHtml(text) {
  return String(text)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function escapePdfText(text) {
  return String(text)
    .replace(/\\/g, '\\\\')
    .replace(/\(/g, '\\(')
    .replace(/\)/g, '\\)')
    .replace(/[^\x20-\x7E]/g, '?');
}

function wrapTextLines(lines, maxLen = 110) {
  const wrapped = [];
  for (const raw of lines) {
    const line = raw == null ? '' : String(raw);
    if (line.length <= maxLen) {
      wrapped.push(line);
      continue;
    }
    let start = 0;
    while (start < line.length) {
      wrapped.push(line.slice(start, start + maxLen));
      start += maxLen;
    }
  }
  return wrapped;
}

function buildFallbackPdfBuffer(lines) {
  const wrapped = wrapTextLines(lines, 110);
  const maxLinesPerPage = 62;
  const pages = [];
  for (let i = 0; i < wrapped.length; i += maxLinesPerPage) {
    pages.push(wrapped.slice(i, i + maxLinesPerPage));
  }
  if (pages.length === 0) pages.push(['']);

  const pageCount = pages.length;
  const objectCount = 3 + pageCount * 2;
  let pdf = '%PDF-1.4\n';
  const offsets = new Array(objectCount + 1).fill(0);

  const addObj = (id, body) => {
    offsets[id] = Buffer.byteLength(pdf, 'binary');
    pdf += `${id} 0 obj\n${body}\nendobj\n`;
  };

  const pageIds = [];
  for (let i = 0; i < pageCount; i++) {
    pageIds.push(4 + i * 2);
  }

  addObj(1, '<< /Type /Catalog /Pages 2 0 R >>');
  addObj(2, `<< /Type /Pages /Count ${pageCount} /Kids [${pageIds.map((id) => `${id} 0 R`).join(' ')}] >>`);
  addObj(3, '<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>');

  for (let i = 0; i < pageCount; i++) {
    const pageObjId = 4 + i * 2;
    const contentObjId = pageObjId + 1;
    const linesForPage = pages[i];
    const streamLines = [
      'BT',
      '/F1 9 Tf',
      '11 TL',
      '40 760 Td'
    ];
    for (const line of linesForPage) {
      streamLines.push(`(${escapePdfText(line)}) Tj`);
      streamLines.push('T*');
    }
    streamLines.push('ET');
    const streamText = `${streamLines.join('\n')}\n`;
    const streamLen = Buffer.byteLength(streamText, 'binary');

    addObj(
      contentObjId,
      `<< /Length ${streamLen} >>\nstream\n${streamText}endstream`
    );
    addObj(
      pageObjId,
      `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R >> >> /Contents ${contentObjId} 0 R >>`
    );
  }

  const xrefOffset = Buffer.byteLength(pdf, 'binary');
  pdf += `xref\n0 ${objectCount + 1}\n`;
  pdf += '0000000000 65535 f \n';
  for (let i = 1; i <= objectCount; i++) {
    pdf += `${String(offsets[i]).padStart(10, '0')} 00000 n \n`;
  }
  pdf += `trailer\n<< /Size ${objectCount + 1} /Root 1 0 R >>\nstartxref\n${xrefOffset}\n%%EOF`;
  return Buffer.from(pdf, 'binary');
}

function resolvePdfBrowserCommand() {
  const candidates = [
    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
    'msedge',
    'chrome'
  ];

  for (const candidate of candidates) {
    const looksLikePath = candidate.includes('\\') || candidate.includes('/');
    if (looksLikePath) {
      if (!fs.existsSync(candidate)) {
        continue;
      }
      return candidate;
    }

    const check = spawnSync(candidate, ['--version'], {
      cwd: APP_ROOT,
      encoding: 'utf8',
      timeout: 8000
    });
    if (check.status === 0) {
      return candidate;
    }
  }

  return null;
}

function buildDetailedReport(job) {
  const metadata = redactSecrets(job.metadata || {});
  const duration = getDurationSeconds(job);
  const commandLine = [job.command, ...redactArgs(job.args || [])].join(' ');
  const labName = detectLabName(job);
  const errLines = job.logs.filter((line) => line.includes('[ERR]'));
  const stepLines = job.logs.filter((line) => line.includes('[STEP]'));
  const outLines = job.logs.filter((line) => line.includes('[OUT]'));
  const logTail = job.logs.slice(-900);

  const md = [];
  md.push(`# Detailed Job Report: ${job.title}`);
  md.push('');
  md.push('## Summary');
  md.push(`- Lab: ${labName}`);
  md.push(`- Job ID: ${job.id}`);
  md.push(`- Type: ${metadata.type || 'n/a'}`);
  md.push(`- Status: ${job.status}`);
  md.push(`- Exit Code: ${job.exitCode}`);
  md.push(`- Duration Seconds: ${duration == null ? 'n/a' : duration}`);
  md.push(`- Created At: ${job.createdAt}`);
  md.push(`- Started At: ${job.startedAt || '-'}`);
  md.push(`- Ended At: ${job.endedAt || '-'}`);
  md.push('');
  md.push('## Execution');
  md.push('```text');
  md.push(commandLine);
  md.push('```');
  md.push('');
  md.push('## Metrics');
  md.push(`- Total Log Lines: ${job.logs.length}`);
  md.push(`- OUT Lines: ${outLines.length}`);
  md.push(`- ERR Lines: ${errLines.length}`);
  md.push(`- STEP Lines: ${stepLines.length}`);
  md.push('');
  md.push('## Metadata');
  md.push('```json');
  md.push(JSON.stringify(metadata, null, 2));
  md.push('```');
  md.push('');
  md.push('## Error Excerpts');
  md.push('```text');
  if (errLines.length === 0) {
    md.push('(no error lines)');
  } else {
    for (const line of errLines.slice(-180)) {
      md.push(line);
    }
  }
  md.push('```');
  md.push('');
  md.push('## Last Logs');
  md.push('```text');
  for (const line of logTail) {
    md.push(line);
  }
  md.push('```');
  const markdown = md.join('\n');

  const html = `<!doctype html>
<html><head><meta charset="utf-8"><title>${escapeHtml(job.title)}</title>
<style>
body{font-family:Segoe UI,Arial,sans-serif;margin:24px;color:#111}
h1,h2{margin:0 0 10px}
section{margin:18px 0}
table{border-collapse:collapse;width:100%}
td,th{border:1px solid #ccd;padding:6px 8px;text-align:left;vertical-align:top}
pre{background:#0f172a;color:#e2e8f0;padding:10px;border-radius:6px;white-space:pre-wrap;word-break:break-word;font-size:12px}
.meta{font-size:13px}
</style></head><body>
<h1>Detailed Job Report</h1>
<section class="meta">
<table>
<tr><th>Title</th><td>${escapeHtml(job.title)}</td></tr>
<tr><th>Lab</th><td>${escapeHtml(labName)}</td></tr>
<tr><th>Job ID</th><td>${escapeHtml(job.id)}</td></tr>
<tr><th>Status</th><td>${escapeHtml(job.status)}</td></tr>
<tr><th>Exit Code</th><td>${escapeHtml(String(job.exitCode))}</td></tr>
<tr><th>Duration Seconds</th><td>${escapeHtml(duration == null ? 'n/a' : String(duration))}</td></tr>
<tr><th>Created At</th><td>${escapeHtml(job.createdAt)}</td></tr>
<tr><th>Started At</th><td>${escapeHtml(job.startedAt || '-')}</td></tr>
<tr><th>Ended At</th><td>${escapeHtml(job.endedAt || '-')}</td></tr>
<tr><th>Command</th><td>${escapeHtml(commandLine)}</td></tr>
</table>
</section>
<section><h2>Metrics</h2><pre>Total Log Lines: ${job.logs.length}
OUT Lines: ${outLines.length}
ERR Lines: ${errLines.length}
STEP Lines: ${stepLines.length}</pre></section>
<section><h2>Metadata (Redacted)</h2><pre>${escapeHtml(JSON.stringify(metadata, null, 2))}</pre></section>
<section><h2>Error Excerpts</h2><pre>${escapeHtml(errLines.slice(-180).join('\n') || '(no error lines)')}</pre></section>
<section><h2>Last Logs</h2><pre>${escapeHtml(logTail.join('\n'))}</pre></section>
</body></html>`;

  const plainLines = [
    `Detailed Job Report: ${job.title}`,
    `Lab: ${labName}`,
    `Job ID: ${job.id}`,
    `Status: ${job.status}`,
    `Exit Code: ${job.exitCode}`,
    `Duration Seconds: ${duration == null ? 'n/a' : duration}`,
    `Command: ${commandLine}`,
    '',
    'Metadata:',
    JSON.stringify(metadata, null, 2),
    '',
    'Error Excerpts:',
    ...(errLines.length ? errLines.slice(-120) : ['(no error lines)']),
    '',
    'Last Logs:',
    ...logTail
  ];

  return { markdown, html, plainLines };
}

function writePdfReportFile(filePath, html, plainLines) {
  if (ENABLE_BROWSER_PDF) {
    const browser = resolvePdfBrowserCommand();
    if (browser) {
      const tempHtmlName = `_tmp_report_${Date.now()}_${Math.random().toString(36).slice(2)}.html`;
      const tempHtmlPath = path.join(REPORTS_DIR, tempHtmlName);
      fs.writeFileSync(tempHtmlPath, html, 'utf8');
      const tempProfileDir = path.join(REPORTS_DIR, `_tmp_pdf_profile_${Date.now()}_${Math.random().toString(36).slice(2)}`);
      try {
        const fileUrl = `file:///${tempHtmlPath.replace(/\\/g, '/')}`;
        const attempts = [
          [
            '--headless=new',
            '--disable-gpu',
            '--no-first-run',
            '--no-default-browser-check',
            `--user-data-dir=${tempProfileDir}`,
            '--no-pdf-header-footer',
            `--print-to-pdf=${filePath}`,
            fileUrl
          ],
          [
            '--headless',
            '--disable-gpu',
            '--no-first-run',
            '--no-default-browser-check',
            `--user-data-dir=${tempProfileDir}`,
            '--no-pdf-header-footer',
            `--print-to-pdf=${filePath}`,
            fileUrl
          ]
        ];

        for (const args of attempts) {
          const render = spawnSync(browser, args, { cwd: APP_ROOT, encoding: 'utf8', timeout: 90000 });
          if (fs.existsSync(filePath)) {
            try {
              const stat = fs.statSync(filePath);
              if (stat.size > 2048) {
                return;
              }
            } catch {
            }
          }
          if (render.status === 0 && fs.existsSync(filePath)) {
            return;
          }
        }
      } finally {
        try {
          fs.unlinkSync(tempHtmlPath);
        } catch {
        }
        try {
          fs.rmSync(tempProfileDir, { recursive: true, force: true });
        } catch {
        }
      }
    }
  }

  const fallbackBuffer = buildFallbackPdfBuffer(plainLines);
  fs.writeFileSync(filePath, fallbackBuffer);
}

function writeJobReport(job) {
  ensureReportsDir();
  const stamp = job.endedAt ? job.endedAt.replace(/[:.]/g, '-') : nowIso().replace(/[:.]/g, '-');
  const safeTitle = job.title.replace(/[^a-zA-Z0-9_-]+/g, '_').slice(0, 40);
  const baseName = `${stamp}_${safeTitle}_${job.id}`;
  const mdName = `${baseName}.md`;
  const pdfName = `${baseName}.pdf`;
  const mdPath = path.join(REPORTS_DIR, mdName);
  const pdfPath = path.join(REPORTS_DIR, pdfName);
  const report = buildDetailedReport(job);

  fs.writeFileSync(mdPath, report.markdown, 'utf8');
  writePdfReportFile(pdfPath, report.html, report.plainLines);

  job.reportFile = mdName;
  job.reportPdfFile = pdfName;
}

function finalizeJob(job, status, exitCode = null) {
  job.status = status;
  job.exitCode = exitCode;
  job.endedAt = nowIso();
  try {
    writeJobReport(job);
  } catch (error) {
    appendLog(job, 'ERR', `Report creation failed: ${error.message}`);
  }
  emitJobEvent(job, { type: 'done', exitCode, reportFile: job.reportFile, reportPdfFile: job.reportPdfFile });
}

function runJob(job) {
  return new Promise((resolve) => {
    job.status = 'running';
    job.startedAt = nowIso();
    emitJobEvent(job, { type: 'start', message: `Started: ${job.title}` });

    const proc = spawn(job.command, job.args, {
      cwd: APP_ROOT,
      env: {
        ...process.env,
        SA_PASSWORD: process.env.SA_PASSWORD || readComposePasswordFallback(),
        ...job.env
      }
    });

    if (job.stdinText && proc.stdin) {
      proc.stdin.write(job.stdinText);
      if (!job.stdinText.endsWith('\n')) {
        proc.stdin.write('\n');
      }
      proc.stdin.end();
    }

    proc.stdout.on('data', (chunk) => appendLog(job, 'OUT', chunk.toString()));
    proc.stderr.on('data', (chunk) => appendLog(job, 'ERR', chunk.toString()));

    proc.on('error', (err) => {
      appendLog(job, 'ERR', `Failed to spawn process: ${err.message}`);
      finalizeJob(job, 'failed', -1);
      resolve();
    });

    proc.on('close', (code) => {
      if (code === 0) {
        finalizeJob(job, 'success', 0);
      } else {
        finalizeJob(job, 'failed', code ?? -1);
      }
      resolve();
    });
  });
}

function pumpQueue() {
  if (runningJobId) return;

  const nextId = runQueue.find((id) => {
    const job = jobs.get(id);
    return job && job.status === 'queued';
  });

  if (!nextId) return;

  runningJobId = nextId;
  const job = jobs.get(nextId);

  runJob(job)
    .catch((error) => {
      appendLog(job, 'ERR', `Unexpected runner error: ${error.message}`);
      finalizeJob(job, 'failed', -1);
    })
    .finally(() => {
      runningJobId = null;
      pumpQueue();
    });
}

function listJobs() {
  return [...jobs.values()]
    .sort((a, b) => b.createdAt.localeCompare(a.createdAt))
    .slice(0, 80)
    .map((job) => ({
      id: job.id,
      title: job.title,
      status: job.status,
      createdAt: job.createdAt,
      startedAt: job.startedAt,
      endedAt: job.endedAt,
      exitCode: job.exitCode,
      reportFile: job.reportFile,
      reportPdfFile: job.reportPdfFile
    }));
}

function listReports() {
  ensureReportsDir();
  return fs.readdirSync(REPORTS_DIR, { withFileTypes: true })
    .filter((entry) => {
      if (!entry.isFile()) return false;
      const lower = entry.name.toLowerCase();
      return lower.endsWith('.md') || lower.endsWith('.pdf');
    })
    .map((entry) => {
      const full = path.join(REPORTS_DIR, entry.name);
      const stat = fs.statSync(full);
      const ext = path.extname(entry.name).toLowerCase();
      return {
        name: entry.name,
        format: ext === '.pdf' ? 'pdf' : 'md',
        size: stat.size,
        modifiedAt: stat.mtime.toISOString()
      };
    })
    .sort((a, b) => b.modifiedAt.localeCompare(a.modifiedAt));
}

function serveStatic(res, pathname) {
  const requested = pathname === '/' ? '/index.html' : pathname;
  const filePath = path.resolve(PUBLIC_DIR, `.${requested}`);

  if (!filePath.startsWith(PUBLIC_DIR)) {
    sendJson(res, 403, { error: 'Forbidden path' });
    return;
  }

  if (!fs.existsSync(filePath)) {
    sendJson(res, 404, { error: 'Not found' });
    return;
  }

  const ext = path.extname(filePath).toLowerCase();
  const contentType = MIME[ext] || 'application/octet-stream';
  const data = fs.readFileSync(filePath);
  res.writeHead(200, { 'Content-Type': contentType, 'Cache-Control': 'no-store' });
  res.end(data);
}

function handleJobStream(req, res, job) {
  res.writeHead(200, {
    'Content-Type': 'text/event-stream; charset=utf-8',
    'Cache-Control': 'no-cache',
    Connection: 'keep-alive'
  });

  res.write(': connected\n\n');
  for (const line of job.logs.slice(-400)) {
    const payload = JSON.stringify({
      jobId: job.id,
      type: 'log',
      status: job.status,
      line,
      reportFile: job.reportFile,
      reportPdfFile: job.reportPdfFile
    });
    res.write(`data: ${payload}\n\n`);
  }

  if (job.status === 'success' || job.status === 'failed') {
    const payload = JSON.stringify({
      jobId: job.id,
      type: 'done',
      status: job.status,
      exitCode: job.exitCode,
      reportFile: job.reportFile,
      reportPdfFile: job.reportPdfFile
    });
    res.write(`data: ${payload}\n\n`);
  }

  job.subscribers.add(res);
  req.on('close', () => {
    job.subscribers.delete(res);
  });
}

function enqueueControlJob(title, action, extraArgs = [], metadata = {}) {
  const args = buildControlArgs(action, extraArgs);
  return createJob({
    title,
    command: 'powershell',
    args,
    metadata
  });
}

function getScriptPreview(relativePath) {
  const filePath = findScriptPath(relativePath);
  const ext = path.extname(filePath).toLowerCase();
  if (!['.sql', '.ps1'].includes(ext)) {
    throw safeError('Only .sql and .ps1 preview is supported', 400);
  }

  const content = fs.readFileSync(filePath, 'utf8');
  return { content, extension: ext };
}

async function runLab5ReplicationSetup() {
  const steps = ['repser1.sql', 'repser2.sql'];
  const lines = [];

  for (const fileName of steps) {
    const execution = await executeLabSqlScript('lab5', fileName);
    lines.push(`Step: ${fileName} -> ${execution.targetContainer}`);
    lines.push(...formatExecutionLines(fileName, execution.result));
    if (execution.result.exitCode !== 0) {
      throw safeError(summarizeExecutionFailure(fileName, execution.result), 500);
    }
    lines.push('');
  }

  lines.push('Replication setup finished.');
  return {
    message: 'Репликация настроена.',
    lines
  };
}

async function runLab5ReplicationTest() {
  const lines = [];
  const setupRun = await executeLabSqlScript('lab5', 'rep_test.sql');
  lines.push(`Step: rep_test.sql -> ${setupRun.targetContainer}`);
  lines.push(...formatExecutionLines('rep_test.sql', setupRun.result));
  if (setupRun.result.exitCode !== 0) {
    throw safeError(summarizeExecutionFailure('rep_test.sql', setupRun.result), 500);
  }

  await delay(2000);

  const verifySql = [
    'USE bookstore;',
    'GO',
    'SELECT TOP 3 * FROM books ORDER BY book_id DESC;',
    'GO'
  ].join('\n');

  const sql1Result = await executeSqlImmediate(buildContainerConnection('sql1', 'bookstore'), verifySql);
  if (sql1Result.exitCode !== 0) {
    throw safeError(summarizeExecutionFailure('sql1 verification', sql1Result), 500);
  }

  const sql3Result = await executeSqlImmediate(buildContainerConnection('sql3', 'bookstore'), verifySql);
  if (sql3Result.exitCode !== 0) {
    throw safeError(summarizeExecutionFailure('sql3 verification', sql3Result), 500);
  }

  lines.push('');
  lines.push('sql1: SELECT TOP 3 * FROM books ORDER BY book_id DESC');
  lines.push(...formatExecutionLines('sql1', sql1Result));
  lines.push('');
  lines.push('sql3: SELECT TOP 3 * FROM books ORDER BY book_id DESC');
  lines.push(...formatExecutionLines('sql3', sql3Result));

  return {
    message: 'Тест репликации завершён.',
    lines
  };
}

async function runLab5ReplicationStop() {
  const execution = await executeLabSqlScript('lab5', 'rep_stop.sql');
  const lines = [
    `Step: rep_stop.sql -> ${execution.targetContainer}`,
    ...formatExecutionLines('rep_stop.sql', execution.result)
  ];
  if (execution.result.exitCode !== 0) {
    throw safeError(summarizeExecutionFailure('rep_stop.sql', execution.result), 500);
  }
  return {
    message: 'Репликация остановлена.',
    lines
  };
}

function detectDeadlockVictimConnection(results) {
  for (const item of results) {
    const text = `${item.result.stdout}\n${item.result.stderr}`;
    if (/\b1205\b/.test(text) || /deadlock victim/i.test(text)) {
      return item.connection;
    }
  }
  return null;
}

async function runDeadlockDemo() {
  const sql1Text = [
    'USE bookstore;',
    'SET NOCOUNT ON;',
    'BEGIN TRY',
    '    BEGIN TRAN;',
    '    UPDATE books SET price = price + 1 WHERE book_id = 1;',
    "    WAITFOR DELAY '00:00:03';",
    '    UPDATE books SET price = price + 1 WHERE book_id = 2;',
    '    COMMIT TRAN;',
    "    PRINT 'Connection 1 committed';",
    'END TRY',
    'BEGIN CATCH',
    '    IF @@TRANCOUNT > 0 ROLLBACK TRAN;',
    '    THROW;',
    'END CATCH',
    'GO'
  ].join('\n');

  const sql2Text = [
    'USE bookstore;',
    'SET NOCOUNT ON;',
    'BEGIN TRY',
    '    BEGIN TRAN;',
    '    UPDATE books SET price = price + 1 WHERE book_id = 2;',
    "    WAITFOR DELAY '00:00:01';",
    '    UPDATE books SET price = price + 1 WHERE book_id = 1;',
    '    COMMIT TRAN;',
    "    PRINT 'Connection 2 committed';",
    'END TRY',
    'BEGIN CATCH',
    '    IF @@TRANCOUNT > 0 ROLLBACK TRAN;',
    '    THROW;',
    'END CATCH',
    'GO'
  ].join('\n');

  const connection = buildContainerConnection('sql1', 'bookstore');
  const results = await Promise.all([
    executeSqlImmediate(connection, sql1Text).then((result) => ({ connection: 1, result })),
    executeSqlImmediate(connection, sql2Text).then((result) => ({ connection: 2, result }))
  ]);

  const victim = detectDeadlockVictimConnection(results);
  const lines = [];
  for (const item of results) {
    lines.push(`Connection ${item.connection}:`);
    lines.push(...formatExecutionLines(`connection ${item.connection}`, item.result));
    lines.push('');
  }

  const summary = victim
    ? `Дедлок создан. Жертва: соединение ${victim}. Проверь алерты в MailHog.`
    : 'Дедлок завершился без явной жертвы 1205. Проверь вывод ниже и MailHog.';
  lines.push(summary);
  lines.push('MailHog: http://localhost:8025');

  return {
    message: summary,
    victim,
    lines
  };
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, `http://${req.headers.host}`);
  const pathname = decodeURIComponent(url.pathname);

  try {
    if (req.method === 'GET' && pathname === '/api/health') {
      sendJson(res, 200, {
        ok: true,
        time: nowIso(),
        app: 'ssms-lite',
        capabilities: {
          hostSqlcmdAvailable: isSqlcmdAvailableOnHost()
        },
        hostPortMap: HOST_PORT_BY_CONTAINER
      });
      return;
    }

    if (req.method === 'GET' && pathname === '/api/labs') {
      sendJson(res, 200, {
        labs: listLabsWithScripts(),
        baseConnectionFields: BASE_CONNECTION_FIELDS
      });
      return;
    }

    if (req.method === 'GET' && pathname === '/api/status') {
      sendJson(res, 200, {
        checkedAt: nowIso(),
        containers: getContainerStatus()
      });
      return;
    }

    if (req.method === 'GET' && pathname === '/api/jobs') {
      sendJson(res, 200, { runningJobId, jobs: listJobs() });
      return;
    }

    if (req.method === 'GET' && pathname === '/api/reports') {
      sendJson(res, 200, { reports: listReports() });
      return;
    }

    if (req.method === 'GET' && /^\/api\/reports\/[^/]+$/.test(pathname)) {
      const name = pathname.split('/').pop();
      const lower = String(name || '').toLowerCase();
      const isMd = lower.endsWith('.md');
      const isPdf = lower.endsWith('.pdf');
      if (!isMd && !isPdf) {
        throw safeError('Only .md and .pdf report files are supported', 400);
      }
      const reportPath = path.resolve(REPORTS_DIR, name);
      if (!reportPath.startsWith(REPORTS_DIR) || !fs.existsSync(reportPath)) {
        throw safeError('Report not found', 404);
      }

      if (isMd) {
        const content = fs.readFileSync(reportPath, 'utf8');
        sendJson(res, 200, { name, format: 'md', content });
        return;
      }

      const data = fs.readFileSync(reportPath);
      res.writeHead(200, {
        'Content-Type': 'application/pdf',
        'Content-Length': data.length,
        'Cache-Control': 'no-store',
        'Content-Disposition': `inline; filename="${path.basename(name)}"`
      });
      res.end(data);
      return;
    }

    if (req.method === 'GET' && /^\/api\/jobs\/[^/]+$/.test(pathname)) {
      const id = pathname.split('/').pop();
      const job = jobs.get(id);
      if (!job) {
        throw safeError('Job not found', 404);
      }

      sendJson(res, 200, {
        id: job.id,
        title: job.title,
        status: job.status,
        createdAt: job.createdAt,
        startedAt: job.startedAt,
        endedAt: job.endedAt,
        exitCode: job.exitCode,
        reportFile: job.reportFile,
        reportPdfFile: job.reportPdfFile,
        metadata: job.metadata,
        logs: job.logs.slice(-800)
      });
      return;
    }

    if (req.method === 'GET' && /^\/api\/jobs\/[^/]+\/stream$/.test(pathname)) {
      const id = pathname.split('/')[3];
      const job = jobs.get(id);
      if (!job) {
        throw safeError('Job not found', 404);
      }
      handleJobStream(req, res, job);
      return;
    }

    if (req.method === 'POST' && pathname === '/api/actions/preview-script') {
      const body = await parseBody(req);
      const relativePath = body.relativePath;
      const preview = getScriptPreview(relativePath);
      sendJson(res, 200, preview);
      return;
    }

    if (req.method === 'POST' && pathname === '/api/lab5/replication/setup') {
      const data = await runLab5ReplicationSetup();
      sendJson(res, 200, data);
      return;
    }

    if (req.method === 'POST' && pathname === '/api/lab5/replication/test') {
      const data = await runLab5ReplicationTest();
      sendJson(res, 200, data);
      return;
    }

    if (req.method === 'POST' && pathname === '/api/lab5/replication/stop') {
      const data = await runLab5ReplicationStop();
      sendJson(res, 200, data);
      return;
    }

    if (req.method === 'POST' && pathname === '/api/deadlock-demo') {
      const data = await runDeadlockDemo();
      sendJson(res, 200, data);
      return;
    }

    if (req.method === 'POST' && pathname === '/api/actions/run-lab') {
      const body = await parseBody(req);
      if (!body.lab || typeof body.lab !== 'string') {
        throw safeError('Field "lab" is required', 400);
      }

      const extraArgs = ['-Lab', body.lab];
      const params = body.parameters || {};
      let title = `Run Lab: ${body.lab}`;

      if (body.lab === 'lab5') {
        const modeRaw = typeof params.lab5Mode === 'string' ? params.lab5Mode.toLowerCase() : 'logshipping';
        const mode = modeRaw.replace(/[-\s]+/g, '_');
        const allowed = new Set(['logshipping', 'logshipping_sync', 'mirroring', 'replication']);
        if (!allowed.has(mode)) {
          throw safeError('Invalid lab5Mode', 400);
        }
        extraArgs.push('-Lab5Mode', mode);
        title += ` (${mode})`;
      }

      if (body.lab === 'lab8') {
        if (params.forceRecreate) extraArgs.push('-ForceRecreate');
        if (params.runPlannedFailover) extraArgs.push('-RunPlannedFailover');
        if (params.skipSnapshot) extraArgs.push('-SkipSnapshot');
        if (params.skipErrorDemo) extraArgs.push('-SkipErrorDemo');
      }

      if (body.lab === 'lab7') {
        const deadlockEmail = typeof params.deadlockEmail === 'string' ? params.deadlockEmail.trim() : '';
        if (deadlockEmail) {
          if (!isValidEmail(deadlockEmail)) {
            throw safeError('Invalid deadlockEmail format', 400);
          }
          extraArgs.push('-Lab7OperatorEmail', deadlockEmail);
        }
      }

      if (body.lab === 'lab6') {
        const fullBackupTime = typeof params.fullBackupTime === 'string' ? params.fullBackupTime.trim() : '02:00';
        const diffEveryHours = Number(params.diffEveryHours ?? 6);
        const logEveryMinutes = Number(params.logEveryMinutes ?? 15);

        if (!isValidTimeHHMM(fullBackupTime)) {
          throw safeError('Invalid fullBackupTime. Use HH:mm format.', 400);
        }
        if (!Number.isInteger(diffEveryHours) || diffEveryHours < 1 || diffEveryHours > 23) {
          throw safeError('diffEveryHours must be an integer in range 1..23', 400);
        }
        if (!Number.isInteger(logEveryMinutes) || logEveryMinutes < 1 || logEveryMinutes > 59) {
          throw safeError('logEveryMinutes must be an integer in range 1..59', 400);
        }

        extraArgs.push(
          '-Lab6FullBackupTime', fullBackupTime,
          '-Lab6DiffIntervalHours', String(diffEveryHours),
          '-Lab6LogIntervalMinutes', String(logEveryMinutes)
        );
      }

      if (body.lab === 'lab3') {
        const loginName = typeof params.loginName === 'string' ? params.loginName.trim() : 'lab_user';
        const loginPassword = typeof params.loginPassword === 'string' ? params.loginPassword : '';
        const roleName = typeof params.roleName === 'string' ? params.roleName.trim() : 'lab_reader';

        if (!isValidSqlPrincipalName(loginName)) {
          throw safeError('Invalid loginName. Use letters/numbers/underscore and start with a letter/underscore.', 400);
        }
        if (!isValidSqlPrincipalName(roleName)) {
          throw safeError('Invalid roleName. Use letters/numbers/underscore and start with a letter/underscore.', 400);
        }
        if (loginPassword.length < 8) {
          throw safeError('loginPassword must be at least 8 characters', 400);
        }

        extraArgs.push('-Lab3LoginName', loginName, '-Lab3LoginPassword', loginPassword, '-Lab3RoleName', roleName);
      }

      const job = enqueueControlJob(title, 'run-lab', extraArgs, {
        type: 'run-lab',
        lab: body.lab,
        parameters: params
      });

      sendJson(res, 202, { jobId: job.id });
      return;
    }

    if (req.method === 'POST' && pathname === '/api/actions/run-script') {
      const body = await parseBody(req);
      const scriptPath = findScriptPath(body.relativePath);
      const relativePath = path.relative(APP_ROOT, scriptPath).replace(/\\/g, '/');
      const ext = path.extname(scriptPath).toLowerCase();

      if (ext === '.sql') {
        const connection = body.connection || {};
        const mode = (connection.connectionMode || 'container').toLowerCase();
        if (mode === 'host' && !isSqlcmdAvailableOnHost()) {
          throw safeError('Host mode requires sqlcmd installed on host', 400);
        }
        const parameters = body.parameters || {};
        const sqlTemplate = typeof body.sqlText === 'string' && body.sqlText.trim()
          ? body.sqlText
          : fs.readFileSync(scriptPath, 'utf8');
        const sqlText = applyTemplate(sqlTemplate, parameters);
        const runSpec = buildSqlCommand(connection, sqlText);

        const job = createJob({
          title: `Run SQL: ${relativePath}`,
          command: runSpec.command,
          args: runSpec.args,
          stdinText: runSpec.stdinText,
          env: runSpec.env,
          metadata: {
            type: 'run-script-sql',
            relativePath,
            connection,
            parameters
          }
        });

        sendJson(res, 202, { jobId: job.id });
        return;
      }

      if (ext === '.ps1') {
        const job = enqueueControlJob(`Run Script: ${relativePath}`, 'run-file', ['-File', scriptPath], {
          type: 'run-script-ps1',
          relativePath
        });

        sendJson(res, 202, { jobId: job.id });
        return;
      }

      throw safeError('Unsupported script type', 400);
    }

    if (req.method === 'POST' && pathname === '/api/actions/run-query') {
      const body = await parseBody(req);
      const sqlText = typeof body.sqlText === 'string' ? body.sqlText.trim() : '';
      if (!sqlText) {
        throw safeError('Field "sqlText" is required', 400);
      }

      const connection = body.connection || {};
      const mode = (connection.connectionMode || 'container').toLowerCase();
      if (mode === 'host' && !isSqlcmdAvailableOnHost()) {
        throw safeError('Host mode requires sqlcmd installed on host', 400);
      }
      const parameters = body.parameters || {};
      const rendered = applyTemplate(sqlText, parameters);
      const runSpec = buildSqlCommand(connection, rendered);

      const job = createJob({
        title: `Ad-hoc Query: ${(body.queryName || 'untitled').slice(0, 50)}`,
        command: runSpec.command,
        args: runSpec.args,
        stdinText: runSpec.stdinText,
        env: runSpec.env,
        metadata: {
          type: 'run-query',
          queryName: body.queryName || 'untitled',
          connection,
          parameters
        }
      });

      sendJson(res, 202, { jobId: job.id });
      return;
    }

    if (req.method === 'POST' && pathname === '/api/actions/up') {
      const job = enqueueControlJob('Infrastructure Up', 'up', [], { type: 'up' });
      sendJson(res, 202, { jobId: job.id });
      return;
    }

    if (req.method === 'POST' && pathname === '/api/actions/down') {
      const job = enqueueControlJob('Infrastructure Down', 'down', [], { type: 'down' });
      sendJson(res, 202, { jobId: job.id });
      return;
    }

    if (req.method === 'POST' && pathname === '/api/actions/lab7-deadlock') {
      const job = enqueueControlJob('Lab7 Deadlock Demo', 'lab7-deadlock', [], { type: 'lab7-deadlock' });
      sendJson(res, 202, { jobId: job.id });
      return;
    }

    if (req.method === 'GET' && (pathname === '/' || /\.(css|js|html)$/.test(pathname))) {
      serveStatic(res, pathname);
      return;
    }

    sendJson(res, 404, { error: 'Not found' });
  } catch (error) {
    const statusCode = Number.isInteger(error.statusCode) ? error.statusCode : 500;
    sendJson(res, statusCode, { error: error.message || 'Server error' });
  }
});

ensureReportsDir();

server.listen(PORT, () => {
  process.stdout.write(`SSMS-lite Web App started: http://localhost:${PORT}\n`);
});
