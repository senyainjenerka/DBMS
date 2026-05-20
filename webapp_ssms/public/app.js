const state = {
  labs: [],
  selectedLab: null,
  selectedScript: null,
  jobs: [],
  reports: [],
  activeJobId: null,
  eventSource: null,
  connectionFields: [],
  capabilities: { hostSqlcmdAvailable: false },
  hostPortMap: { sql1: 14331, sql2: 14332, sql3: 14333 },
  connectionValues: {},
  labParamValues: {}
};

const el = {
  statusLine: document.getElementById('statusLine'),
  labsList: document.getElementById('labsList'),
  scriptsList: document.getElementById('scriptsList'),
  workspaceTitle: document.getElementById('workspaceTitle'),
  kpiGrid: document.getElementById('kpiGrid'),
  connectionForm: document.getElementById('connectionForm'),
  labParamsForm: document.getElementById('labParamsForm'),
  labActions: document.getElementById('labActions'),
  btnUp: document.getElementById('btnUp'),
  btnDown: document.getElementById('btnDown'),
  btnRefreshAll: document.getElementById('btnRefreshAll'),
  btnRunLab: document.getElementById('btnRunLab'),
  btnLoadScript: document.getElementById('btnLoadScript'),
  btnRunScript: document.getElementById('btnRunScript'),
  btnRunQuery: document.getElementById('btnRunQuery'),
  btnRefreshJobs: document.getElementById('btnRefreshJobs'),
  btnRefreshReports: document.getElementById('btnRefreshReports'),
  sqlEditor: document.getElementById('sqlEditor'),
  jobsList: document.getElementById('jobsList'),
  reportsList: document.getElementById('reportsList'),
  logView: document.getElementById('logView'),
  reportView: document.getElementById('reportView'),
  reportPdfFrame: document.getElementById('reportPdfFrame'),
  reportOpenLink: document.getElementById('reportOpenLink'),
  reportDownloadLink: document.getElementById('reportDownloadLink'),
  toastHost: document.getElementById('toastHost')
};

let hostModeWarned = false;

function toast(message, kind = 'info') {
  const item = document.createElement('div');
  item.className = `toast toast-${kind}`;
  item.textContent = message;
  el.toastHost.appendChild(item);
  setTimeout(() => item.remove(), 3200);
}

async function apiGet(url) {
  const res = await fetch(url, { cache: 'no-store' });
  const data = await res.json();
  if (!res.ok) {
    throw new Error(data.error || `HTTP ${res.status}`);
  }
  return data;
}

async function apiPost(url, body = {}) {
  const res = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body)
  });
  const data = await res.json();
  if (!res.ok) {
    throw new Error(data.error || `HTTP ${res.status}`);
  }
  return data;
}

function createField(field, value, onChange) {
  if (field.type === 'action') {
    const wrap = document.createElement('div');
    wrap.className = 'field field-action';

    const label = document.createElement('span');
    label.className = 'field-label';
    label.textContent = field.label;
    wrap.appendChild(label);

    const button = document.createElement('button');
    button.type = 'button';
    button.className = `btn ${field.buttonKind || ''}`.trim();
    button.textContent = field.buttonText || field.label;
    button.onclick = () => {
      if (typeof field.action === 'function') {
        field.action();
      }
    };
    wrap.appendChild(button);
    return wrap;
  }

  const wrap = document.createElement('label');
  wrap.className = 'field';

  const label = document.createElement('span');
  label.className = 'field-label';
  label.textContent = field.label;
  wrap.appendChild(label);

  let input;
  if (field.type === 'boolean') {
    input = document.createElement('input');
    input.type = 'checkbox';
    input.checked = Boolean(value);
    input.onchange = () => onChange(input.checked);
  } else if (field.type === 'select') {
    input = document.createElement('select');
    for (const option of field.options || []) {
      const opt = document.createElement('option');
      opt.value = option;
      opt.textContent = option;
      input.appendChild(opt);
    }
    input.value = value ?? field.defaultValue ?? '';
    input.onchange = () => onChange(input.value);
  } else {
    input = document.createElement('input');
    input.type = field.type === 'number' ? 'number' : field.type === 'password' ? 'password' : 'text';
    input.value = value ?? field.defaultValue ?? '';
    input.oninput = () => {
      if (field.type === 'number') {
        onChange(Number(input.value || 0));
      } else {
        onChange(input.value);
      }
    };
  }

  input.className = 'field-input';
  wrap.appendChild(input);
  return wrap;
}

function renderStatus(statusRows, checkedAtIso = null) {
  const parts = statusRows.map((x) => `${x.container}: ${x.status}`);
  const checkedAt = checkedAtIso ? new Date(checkedAtIso).toLocaleTimeString() : new Date().toLocaleTimeString();
  el.statusLine.textContent = `${parts.join(' | ')}\nChecked at: ${checkedAt}`;
}

function renderLabs() {
  el.labsList.innerHTML = '';

  for (const lab of state.labs) {
    const btn = document.createElement('button');
    btn.className = 'lab-item';
    if (state.selectedLab && lab.name === state.selectedLab.name) {
      btn.classList.add('active');
    }
    btn.textContent = lab.name;
    btn.onclick = () => {
      state.selectedLab = lab;
      state.selectedScript = null;
      state.labParamValues = {};
      renderLabs();
      renderScripts();
      renderWorkspace();
    };
    el.labsList.appendChild(btn);
  }

  if (!state.selectedLab && state.labs.length > 0) {
    state.selectedLab = state.labs[0];
    renderLabs();
    renderScripts();
    renderWorkspace();
  }
}

function renderScripts() {
  el.scriptsList.innerHTML = '';

  const lab = state.selectedLab;
  if (!lab) return;

  for (const script of lab.scripts) {
    const row = document.createElement('button');
    row.className = 'script-item';
    if (state.selectedScript && state.selectedScript.relativePath === script.relativePath) {
      row.classList.add('active');
    }

    const left = document.createElement('span');
    left.textContent = script.name;
    const right = document.createElement('span');
    right.className = 'script-ext';
    right.textContent = script.extension;

    row.appendChild(left);
    row.appendChild(right);
    row.onclick = () => {
      state.selectedScript = script;
      if (script.targetContainer) {
        state.connectionValues.container = script.targetContainer;
        syncConnectionDefaults('container');
      }
      if (script.defaultDatabase) {
        state.connectionValues.database = script.defaultDatabase;
      }
      renderScripts();
      renderWorkspace();
    };
    el.scriptsList.appendChild(row);
  }

  el.btnRunScript.disabled = !state.selectedScript;
}

function renderForm(target, fields, values, onChange) {
  target.innerHTML = '';
  if (!fields.length) {
    const muted = document.createElement('div');
    muted.className = 'empty';
    muted.textContent = 'No parameters';
    target.appendChild(muted);
    return;
  }

  for (const field of fields) {
    if (field.type === 'action') {
      target.appendChild(createField(field, null, onChange));
      continue;
    }
    if (values[field.key] === undefined) {
      values[field.key] = field.defaultValue;
    }
    const node = createField(field, values[field.key], (nextVal) => {
      values[field.key] = nextVal;
      onChange(field.key, nextVal);
    });
    target.appendChild(node);
  }
}

function renderKpi() {
  const queued = state.jobs.filter((j) => j.status === 'queued').length;
  const running = state.jobs.filter((j) => j.status === 'running').length;
  const failed = state.jobs.filter((j) => j.status === 'failed').length;
  const success = state.jobs.filter((j) => j.status === 'success').length;

  const items = [
    { label: 'Queued', value: queued },
    { label: 'Running', value: running },
    { label: 'Success', value: success },
    { label: 'Failed', value: failed }
  ];

  el.kpiGrid.innerHTML = '';
  for (const item of items) {
    const box = document.createElement('div');
    box.className = 'kpi';
    box.innerHTML = `<span>${item.label}</span><strong>${item.value}</strong>`;
    el.kpiGrid.appendChild(box);
  }
}

function buildLabParameterFields(labName) {
  if (labName === 'lab5') {
    return [
      { key: 'lab5Mode', label: 'Lab5 Mode', type: 'select', options: ['logshipping', 'logshipping_sync', 'mirroring', 'replication'], defaultValue: 'logshipping' }
    ];
  }
  return state.selectedLab ? (state.selectedLab.parameters || []) : [];
}

function ensureHostModeAllowed() {
  if (state.connectionValues.connectionMode === 'host' && !state.capabilities.hostSqlcmdAvailable) {
    state.connectionValues.connectionMode = 'container';
    if (!hostModeWarned) {
      toast('Host mode unavailable: sqlcmd is not installed on host', 'error');
      hostModeWarned = true;
    }
  }
}
function syncConnectionDefaults(reason = '') {
  const mode = (state.connectionValues.connectionMode || 'container').toLowerCase();
  const container = state.connectionValues.container || 'sql1';
  const hostPort = state.hostPortMap[container] || 14331;
  const currentPort = Number(state.connectionValues.port || 0);
  if (mode === 'host') {
    if (!state.connectionValues.server || state.connectionValues.server === 'localhost') {
      state.connectionValues.server = '127.0.0.1';
    }
    const shouldSetHostPort = reason === 'connectionMode'
      || reason === 'container'
      || !currentPort
      || currentPort === 1433;
    if (shouldSetHostPort) {
      state.connectionValues.port = hostPort;
    }
    return;
  }
  if (!state.connectionValues.server || state.connectionValues.server === '127.0.0.1') {
    state.connectionValues.server = 'localhost';
  }
  const isKnownHostPort = Object.values(state.hostPortMap).includes(currentPort);
  const shouldSetContainerPort = reason === 'connectionMode'
    || !currentPort
    || isKnownHostPort;
  if (shouldSetContainerPort) {
    state.connectionValues.port = 1433;
  }
}

function closeActiveJobStream() {
  if (state.eventSource) {
    state.eventSource.close();
    state.eventSource = null;
  }
}

function showActionLog(title, lines = []) {
  closeActiveJobStream();
  state.activeJobId = null;
  renderJobs();
  el.logView.textContent = '';
  appendLog(`=== ${title} ===`);
  for (const line of lines) {
    appendLog(line);
  }
}

function getLabScriptByName(fileName) {
  const script = (state.selectedLab?.scripts || []).find((item) => item.name === fileName);
  if (!script) {
    throw new Error(`Script not found: ${fileName}`);
  }
  return script;
}

function buildConnectionForTarget(container, database = 'master') {
  const mode = (state.connectionValues.connectionMode || 'container').toLowerCase();
  const base = { ...getConnectionPayload(), container, database };

  if (mode === 'host') {
    base.server = '127.0.0.1';
    base.port = state.hostPortMap[container] || 14331;
  } else {
    base.server = 'localhost';
    base.port = 1433;
  }

  return base;
}

function createActionButton({ label, kind = '', action }) {
  const button = document.createElement('button');
  button.type = 'button';
  button.className = `btn ${kind}`.trim();
  button.textContent = label;
  button.onclick = () => Promise.resolve(action()).catch((error) => toast(error.message, 'error'));
  return button;
}

function createActionSection(title, note, buttons, withDividerAt = -1) {
  const section = document.createElement('section');
  section.className = 'action-section';

  const head = document.createElement('div');
  head.className = 'action-section-head';

  const header = document.createElement('h4');
  header.textContent = title;
  head.appendChild(header);
  section.appendChild(head);

  if (note) {
    const noteEl = document.createElement('p');
    noteEl.className = 'action-section-note';
    noteEl.textContent = note;
    section.appendChild(noteEl);
  }

  let grid = document.createElement('div');
  grid.className = 'action-button-grid';

  buttons.forEach((buttonConfig, index) => {
    if (withDividerAt === index) {
      section.appendChild(grid);
      const divider = document.createElement('hr');
      divider.className = 'action-divider';
      section.appendChild(divider);
      grid = document.createElement('div');
      grid.className = 'action-button-grid';
    }
    grid.appendChild(createActionButton(buttonConfig));
  });

  section.appendChild(grid);
  return section;
}

function renderLabActions(lab) {
  el.labActions.innerHTML = '';
  if (!lab) return;

  if (lab.name === 'lab5') {
    el.labActions.appendChild(createActionSection(
      'Репликация',
      'Запуск настройки, тест с выводом sql1/sql3 и отдельная остановка replication.',
      [
        {
          label: '▶ Настроить репликацию',
          kind: 'btn-accent',
          action: () => runLab5ReplicationSetup()
        },
        {
          label: '🧪 Тест репликации',
          kind: 'btn-primary',
          action: () => runLab5ReplicationTest()
        },
        {
          label: '⏹ Остановить репликацию',
          kind: 'btn-danger',
          action: () => runLab5ReplicationStop()
        }
      ]
    ));

    el.labActions.appendChild(createActionSection(
      'Зеркалирование',
      'Порядок шагов фиксирован; кнопки сброса ниже требуют подтверждения.',
      [
        { label: '01 sql1: Master Key + Cert + Endpoint', action: () => runNamedLabScript('01_mirroringser_sql1_master_key.sql') },
        { label: '02 sql2: Import Cert + Endpoint', action: () => runNamedLabScript('02_mirroringser_sql2_mirror.sql') },
        { label: '03 sql3: Witness Endpoint', action: () => runNamedLabScript('03_mirroringser_sql3_witness.sql') },
        { label: '04 sql1: Backup + Restore БД', action: () => runNamedLabScript('04_mirroringser_sql1_backup_restore.sql') },
        { label: '05 sql2: Restore + SET PARTNER', action: () => runNamedLabScript('05_mirroringser_sql2_restore_partner.sql') },
        { label: '06 sql1: SET PARTNER + WITNESS', action: () => runNamedLabScript('06_mirroringser_sql1_final_witness.sql') },
        {
          label: '🔴 Сброс sql1',
          kind: 'btn-danger',
          action: () => runNamedLabScript('07_mirroring_stop_sql1.sql', {
            confirmMessage: 'Сбросить mirroring на sql1?'
          })
        },
        {
          label: '🔴 Сброс sql2',
          kind: 'btn-danger',
          action: () => runNamedLabScript('08_mirroring_stop_sql2.sql', {
            confirmMessage: 'Сбросить mirroring на sql2?'
          })
        },
        {
          label: '🔴 Сброс sql3',
          kind: 'btn-danger',
          action: () => runNamedLabScript('09_mirroring_stop_sql3.sql', {
            confirmMessage: 'Сбросить mirroring на sql3?'
          })
        }
      ],
      6
    ));
    return;
  }

  if (lab.name === 'lab7') {
    el.labActions.appendChild(createActionSection(
      'Дедлок',
      'Запускает две конкурентные транзакции на sql1 и подсказывает проверить MailHog.',
      [
        {
          label: '💀 Симулировать дедлок',
          kind: 'btn-danger',
          action: () => runLab7DeadlockDemo()
        }
      ]
    ));
  }
}

function renderWorkspace() {
  const lab = state.selectedLab;
  const script = state.selectedScript;

  ensureHostModeAllowed();
  syncConnectionDefaults();

  el.workspaceTitle.textContent = lab
    ? `Execution Workspace: ${lab.name}${script ? ` / ${script.name}` : ''}`
    : 'Execution Workspace';

  el.btnRunLab.disabled = !lab;
  el.btnRunScript.disabled = !script;

  renderForm(el.connectionForm, state.connectionFields, state.connectionValues, (key) => {
    const prevMode = state.connectionValues.connectionMode;
    ensureHostModeAllowed();
    syncConnectionDefaults(key);

    // Repaint connection inputs when mode/container changes, so auto-filled
    // server/port are reflected immediately in UI.
    const modeChangedByGuard = prevMode !== state.connectionValues.connectionMode;
    if (key === 'connectionMode' || key === 'container' || modeChangedByGuard) {
      renderWorkspace();
    }
  });
  renderForm(el.labParamsForm, lab ? buildLabParameterFields(lab.name) : [], state.labParamValues, () => {});
  renderLabActions(lab);
}

function jobStateClass(status) {
  if (status === 'running') return 'running';
  if (status === 'success') return 'success';
  if (status === 'failed') return 'failed';
  return 'queued';
}

function renderJobs() {
  el.jobsList.innerHTML = '';

  for (const job of state.jobs) {
    const row = document.createElement('button');
    row.className = `job-item ${jobStateClass(job.status)}`;
    if (state.activeJobId === job.id) {
      row.classList.add('active');
    }
    row.innerHTML = `
      <strong>${job.title}</strong>
      <span>${job.status}${job.exitCode !== null ? ` | code=${job.exitCode}` : ''}</span>
      <small>${job.id}</small>
    `;
    row.onclick = () => openJob(job.id);
    el.jobsList.appendChild(row);
  }

  renderKpi();
}

function renderReports() {
  el.reportsList.innerHTML = '';

  for (const report of state.reports) {
    const row = document.createElement('button');
    row.className = 'report-item';
    const fmt = (report.format || '').toUpperCase();
    row.innerHTML = `<strong>${report.name}</strong><span>${new Date(report.modifiedAt).toLocaleString()}${fmt ? ` | ${fmt}` : ''}</span>`;
    row.onclick = async () => {
      try {
        if ((report.format || '').toLowerCase() === 'pdf' || report.name.toLowerCase().endsWith('.pdf')) {
          showPdfReport(report.name);
          return;
        }
        const data = await apiGet(`/api/reports/${encodeURIComponent(report.name)}`);
        showMarkdownReport(data.content);
      } catch (error) {
        toast(error.message, 'error');
      }
    };
    el.reportsList.appendChild(row);
  }
}

function appendLog(line) {
  el.logView.textContent += `${line}\n`;
  el.logView.scrollTop = el.logView.scrollHeight;
}

function showMarkdownReport(content) {
  el.reportPdfFrame.classList.add('hidden');
  el.reportPdfFrame.removeAttribute('src');
  el.reportOpenLink.classList.add('hidden');
  el.reportOpenLink.removeAttribute('href');
  el.reportDownloadLink.classList.add('hidden');
  el.reportDownloadLink.removeAttribute('href');
  el.reportDownloadLink.removeAttribute('download');
  el.reportView.classList.remove('hidden');
  el.reportView.textContent = content;
}

function showPdfReport(reportName) {
  const url = `/api/reports/${encodeURIComponent(reportName)}`;
  el.reportView.classList.add('hidden');
  el.reportPdfFrame.classList.remove('hidden');
  el.reportPdfFrame.src = url;
  el.reportOpenLink.classList.remove('hidden');
  el.reportOpenLink.href = url;
  el.reportDownloadLink.classList.remove('hidden');
  el.reportDownloadLink.href = url;
  el.reportDownloadLink.download = reportName;
}

async function openJob(jobId) {
  state.activeJobId = jobId;
  renderJobs();

  if (state.eventSource) {
    state.eventSource.close();
    state.eventSource = null;
  }

  const job = await apiGet(`/api/jobs/${encodeURIComponent(jobId)}`);
  el.logView.textContent = '';
  for (const line of job.logs || []) {
    appendLog(line);
  }

  if (job.reportPdfFile) {
    showPdfReport(job.reportPdfFile);
  } else if (job.reportFile) {
    try {
      const report = await apiGet(`/api/reports/${encodeURIComponent(job.reportFile)}`);
      showMarkdownReport(report.content);
    } catch {
      showMarkdownReport('Report not available');
    }
  }

  if (job.status === 'running' || job.status === 'queued') {
    const es = new EventSource(`/api/jobs/${encodeURIComponent(jobId)}/stream`);
    state.eventSource = es;

    es.onmessage = async (event) => {
      const data = JSON.parse(event.data);
      if (data.type === 'log' && data.line) {
        appendLog(data.line);
      }

      if (data.type === 'done') {
        await refreshJobs(jobId);
        await refreshReports();
      }
    };

    es.onerror = () => {
      es.close();
      state.eventSource = null;
    };
  }
}

async function refreshLabs() {
  const data = await apiGet('/api/labs');
  state.labs = (data.labs || []).filter((lab) => /^lab\d+$/i.test(lab.name || ''));
  state.connectionFields = data.baseConnectionFields || [];
  syncConnectionDefaults();

  if (!state.selectedLab || !state.labs.some((x) => x.name === state.selectedLab.name)) {
    state.selectedLab = state.labs[0] || null;
    state.selectedScript = null;
  } else if (state.selectedScript && state.selectedLab) {
    const freshLab = state.labs.find((x) => x.name === state.selectedLab.name);
    const freshScript = freshLab.scripts.find((x) => x.relativePath === state.selectedScript.relativePath);
    state.selectedLab = freshLab;
    state.selectedScript = freshScript || null;
  }

  renderLabs();
  renderScripts();
  renderWorkspace();
}

async function refreshStatus() {
  const data = await apiGet('/api/status');
  renderStatus(data.containers || [], data.checkedAt || null);
}

async function refreshJobs(preferred = null) {
  const data = await apiGet('/api/jobs');
  state.jobs = data.jobs || [];
  renderJobs();

  if (preferred) {
    await openJob(preferred);
  }
}

async function refreshReports() {
  const data = await apiGet('/api/reports');
  state.reports = data.reports || [];
  renderReports();
}

async function loadSelectedScriptToEditor() {
  if (!state.selectedScript) {
    toast('Select script first', 'error');
    return;
  }
  const data = await apiPost('/api/actions/preview-script', { relativePath: state.selectedScript.relativePath });
  el.sqlEditor.value = data.content;
  toast('Script loaded to editor', 'success');
}

function cleanParameters(raw) {
  const out = {};
  for (const [key, value] of Object.entries(raw || {})) {
    if (value === '' || value === null || value === undefined) continue;
    out[key] = value;
  }
  return out;
}

function getConnectionPayload() {
  ensureHostModeAllowed();
  syncConnectionDefaults();
  const payload = { ...state.connectionValues };
  if (!payload.password) {
    delete payload.password;
  }
  return payload;
}

async function runSelectedLab() {
  if (!state.selectedLab) return;
  const body = {
    lab: state.selectedLab.name,
    parameters: cleanParameters(state.labParamValues)
  };
  const data = await apiPost('/api/actions/run-lab', body);
  toast(`Lab queued: ${state.selectedLab.name}`, 'success');
  await refreshJobs(data.jobId);
}

async function runLab7DeadlockDemo() {
  showActionLog('Lab7 / Deadlock Demo', ['Создаю дедлок и жду результат от сервера...']);
  const data = await apiPost('/api/deadlock-demo');
  showActionLog('Lab7 / Deadlock Demo', data.lines || []);
  toast(data.message || 'Deadlock demo finished', 'success');
}

async function runNamedLabScript(fileName, options = {}) {
  if (options.confirmMessage && !confirm(options.confirmMessage)) {
    return;
  }

  const script = getLabScriptByName(fileName);
  const body = {
    relativePath: script.relativePath,
    connection: buildConnectionForTarget(script.targetContainer || 'sql1', script.defaultDatabase || 'master')
  };

  const data = await apiPost('/api/actions/run-script', body);
  toast(`Script queued: ${script.name}`, 'success');
  await refreshJobs(data.jobId);
}

async function runLab5ReplicationSetup() {
  showActionLog('Lab5 / Репликация / Настройка', ['Запускаю repser1.sql и repser2.sql последовательно...']);
  const data = await apiPost('/api/lab5/replication/setup');
  showActionLog('Lab5 / Репликация / Настройка', data.lines || []);
  toast(data.message || 'Replication setup finished', 'success');
}

async function runLab5ReplicationTest() {
  showActionLog('Lab5 / Репликация / Тест', ['Выполняю вставку на publisher и проверяю обе стороны...']);
  const data = await apiPost('/api/lab5/replication/test');
  showActionLog('Lab5 / Репликация / Тест', data.lines || []);
  toast(data.message || 'Replication test finished', 'success');
}

async function runLab5ReplicationStop() {
  if (!confirm('Остановить replication на sql1?')) {
    return;
  }
  showActionLog('Lab5 / Репликация / Остановка', ['Останавливаю replication на sql1...']);
  const data = await apiPost('/api/lab5/replication/stop');
  showActionLog('Lab5 / Репликация / Остановка', data.lines || []);
  toast(data.message || 'Replication stopped', 'success');
}

async function runSelectedScript() {
  if (!state.selectedScript) return;

  const body = {
    relativePath: state.selectedScript.relativePath,
    connection: getConnectionPayload(),
    sqlText: el.sqlEditor.value
  };

  const data = await apiPost('/api/actions/run-script', body);
  toast(`Script queued: ${state.selectedScript.name}`, 'success');
  await refreshJobs(data.jobId);
}

async function runAdHocQuery() {
  const text = el.sqlEditor.value.trim();
  if (!text) {
    toast('SQL editor is empty', 'error');
    return;
  }

  const data = await apiPost('/api/actions/run-query', {
    queryName: state.selectedScript ? state.selectedScript.name : 'ad-hoc',
    sqlText: text,
    connection: getConnectionPayload()
  });

  toast('Query queued', 'success');
  await refreshJobs(data.jobId);
}

async function boot() {
  const health = await apiGet('/api/health');
  state.capabilities = health.capabilities || state.capabilities;
  state.hostPortMap = health.hostPortMap || state.hostPortMap;
  syncConnectionDefaults();

  await Promise.all([refreshLabs(), refreshStatus(), refreshJobs(), refreshReports()]);

  el.btnUp.onclick = async () => {
    try {
      const data = await apiPost('/api/actions/up');
      toast('Infrastructure up queued', 'success');
      await refreshJobs(data.jobId);
    } catch (error) {
      toast(error.message, 'error');
    }
  };

  el.btnDown.onclick = async () => {
    if (!confirm('⚠️ This will stop ALL containers (sql1, sql2, sql3, mailhog). Continue?')) {
      return;
    }
    try {
      const data = await apiPost('/api/actions/down');
      toast('Infrastructure down queued', 'info');
      await refreshJobs(data.jobId);
    } catch (error) {
      toast(error.message, 'error');
    }
  };

  el.btnRefreshAll.onclick = () => Promise.all([refreshLabs(), refreshStatus(), refreshJobs(), refreshReports()]).catch((e) => toast(e.message, 'error'));
  el.btnRefreshJobs.onclick = () => refreshJobs().catch((e) => toast(e.message, 'error'));
  el.btnRefreshReports.onclick = () => refreshReports().catch((e) => toast(e.message, 'error'));
  el.btnRunLab.onclick = () => runSelectedLab().catch((e) => toast(e.message, 'error'));
  el.btnLoadScript.onclick = () => loadSelectedScriptToEditor().catch((e) => toast(e.message, 'error'));
  el.btnRunScript.onclick = () => runSelectedScript().catch((e) => toast(e.message, 'error'));
  el.btnRunQuery.onclick = () => runAdHocQuery().catch((e) => toast(e.message, 'error'));

  setInterval(() => {
    refreshJobs().catch(() => {});
    refreshStatus().catch(() => {});
  }, 12000);
}

boot().catch((error) => {
  toast(`Startup failed: ${error.message}`, 'error');
});
