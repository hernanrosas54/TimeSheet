/**
 * Prueba de humo del cliente (temporal): ejecuta los parciales HTML en Node
 * con un DOM simulado, un fetch falso que enruta las RPC de Supabase a un
 * backend falso y un localStorage en memoria.
 */
const fs = require('fs');
const vm = require('vm');
const path = require('path');

const ROOT = path.join(__dirname, '..');

class FakeClassList {
  constructor() { this.set = new Set(); }
  add(...names) { names.forEach((n) => this.set.add(n)); }
  remove(...names) { names.forEach((n) => this.set.delete(n)); }
  contains(name) { return this.set.has(name); }
  toggle(name, force) {
    const on = force === undefined ? !this.set.has(name) : !!force;
    if (on) this.set.add(name); else this.set.delete(name);
    return on;
  }
}

class FakeElement {
  constructor(id, tag) {
    this.id = id || '';
    this.tagName = (tag || 'div').toUpperCase();
    this.value = '';
    this.textContent = '';
    this._innerHTML = '';
    this.dataset = {};
    this.style = {};
    this.attributes = {};
    this.children = [];
    this.classList = new FakeClassList();
    this.listeners = {};
    this.disabled = false;
    this.checked = false;
  }
  // Como en el navegador: asignar innerHTML reemplaza los hijos, así que los
  // elementos que devolvió querySelector dejan de valer (y sus listeners con
  // ellos). Sin esto, dos editores seguidos compartían el mismo #rowForm.
  get innerHTML() { return this._innerHTML; }
  set innerHTML(html) {
    this._innerHTML = String(html == null ? '' : html);
    this._stubs = new Map();
    this.children = [];
  }
  addEventListener(type, fn) { (this.listeners[type] = this.listeners[type] || []).push(fn); }
  removeEventListener(type, fn) {
    this.listeners[type] = (this.listeners[type] || []).filter((item) => item !== fn);
  }
  dispatch(type, event) {
    (this.listeners[type] || []).forEach((fn) => fn(Object.assign({ preventDefault() {}, target: this }, event)));
  }
  setAttribute(name, value) { this.attributes[name] = String(value); }
  getAttribute(name) { return this.attributes[name] === undefined ? null : this.attributes[name]; }
  appendChild(child) { this.children.push(child); return child; }
  insertAdjacentHTML(position, html) {
    if (position === 'beforeend') this.innerHTML += html;
  }
  remove() {}
  focus() {}
  blur() {}
  scrollIntoView() {}
  getBoundingClientRect() { return { top: 0, bottom: 0, left: 0, right: 0 }; }
  closest() { return null; }
  get firstElementChild() {
    if (!this._firstChild) this._firstChild = new FakeElement('', 'div');
    return this._firstChild;
  }
  querySelector(selector) {
    this._stubs = this._stubs || new Map();
    if (!this._stubs.has(selector)) this._stubs.set(selector, new FakeElement('', 'div'));
    return this._stubs.get(selector);
  }
  querySelectorAll() { return []; }
}

const elements = new Map();
// Ids que se simulan ausentes (HTML servido de otra versión).
const missing = new Set();

function makeDocument() {
  return {
    title: '',
    getElementById(id) {
      if (missing.has(id)) return null;
      if (!elements.has(id)) elements.set(id, new FakeElement(id));
      return elements.get(id);
    },
    createElement(tag) { return new FakeElement('', tag); },
    querySelector() { return null; },
    querySelectorAll() { return []; },
    addEventListener() {},
    removeEventListener() {}
  };
}

const document = makeDocument();

/* ---------------------------------------------------------- Backend falso */
const calls = [];

function entry(overrides) {
  return Object.assign({
    _row: 10, codigoUsuario: 'JP', proyecto: '15', proyectoNombre: 'Sitio web',
    cliente: 'Acme', tipoActividad: 'Programacion', actividad: 'Maquetado',
    observaciones: '', fecha: '2026-11-04', horaInicio: '08:00', horaFin: '09:30', minutos: 90
  }, overrides || {});
}

function bootstrapData() {
  return {
    // En Supabase no hay hoja de cálculo: el enlace queda oculto.
    app: { title: 'Control de Tiempo', today: '2026-11-04', roundMinutes: 10, spreadsheetUrl: '' },
    identity: { email: 'jp@example.com', emailVisible: true, user: { codigo: 'JP', nombre: 'Juan Perez' }, source: 'email', reason: '', availableUsers: [], hasUsers: true },
    schemas: {
      Proyectos: {
        name: 'Proyectos', key: 'numero', autoKey: true, labelField: 'nombre',
        computedFields: ['minutosMes', 'minutosMesAnterior', 'minutosAnio'],
        columns: [
          { field: 'numero', label: 'Numero', type: 'text', input: 'text', required: true, readOnlyOnEdit: true, computed: false, sortable: false, hint: '' },
          { field: 'nombre', label: 'Nombre', type: 'text', input: 'text', required: true, readOnlyOnEdit: false, computed: false, sortable: false, hint: '' },
          { field: 'numeroCliente', label: 'Numero Cliente', type: 'text', input: 'select', options: 'clients', required: false, readOnlyOnEdit: false, computed: false, sortable: false, hint: '' },
          { field: 'activo', label: 'Activo', type: 'boolean', input: 'checkbox', required: false, readOnlyOnEdit: false, computed: false, sortable: false, hint: '' },
          { field: 'fechaCreacion', label: 'Fecha Creacion', type: 'text', input: 'date', required: false, readOnlyOnEdit: false, computed: false, sortable: false, hint: '' },
          { field: 'minutosMes', label: 'Horas Mes', type: 'number', input: 'none', computed: true, sortable: true, readOnlyOnEdit: true, title: 'Horas dedicadas en noviembre 2026' },
          { field: 'minutosMesAnterior', label: 'Horas Mes Anterior', type: 'number', input: 'none', computed: true, sortable: true, readOnlyOnEdit: true, title: 'Horas dedicadas en octubre 2026' },
          { field: 'minutosAnio', label: 'Horas Año', type: 'number', input: 'none', computed: true, sortable: true, readOnlyOnEdit: true, title: 'Horas dedicadas en el año 2026' }
        ]
      },
      // Tipos de actividad: como en 0006_horas_tipos.sql, las tres columnas de
      // horas llevan "percent": true (el cliente pinta el % y el pie con totales).
      TiposActividad: {
        name: 'TiposActividad', key: 'tipo', autoKey: false, labelField: 'tipo',
        computedFields: ['minutosMes', 'minutosMesAnterior', 'minutosAnio'],
        columns: [
          { field: 'tipo', label: 'Tipo de Actividad', type: 'text', input: 'text', required: true, readOnlyOnEdit: false, computed: false, sortable: false, hint: '' },
          { field: 'minutosMes', label: 'Horas Mes', type: 'number', input: 'none', computed: true, sortable: true, readOnlyOnEdit: true, percent: true, title: 'Horas dedicadas en noviembre 2026' },
          { field: 'minutosMesAnterior', label: 'Horas Mes Anterior', type: 'number', input: 'none', computed: true, sortable: true, readOnlyOnEdit: true, percent: true, title: 'Horas dedicadas en octubre 2026' },
          { field: 'minutosAnio', label: 'Horas Año', type: 'number', input: 'none', computed: true, sortable: true, readOnlyOnEdit: true, percent: true, title: 'Horas dedicadas en el año 2026' }
        ]
      }
    },
    clients: [{ numero: '1', nombre: 'Acme' }],
    projects: [
      { numero: '15', nombre: 'Sitio web', cliente: 'Acme', activo: true },
      { numero: '16', nombre: 'Viejo', cliente: '', activo: false }
    ],
    activityTypes: ['Programacion', 'Analisis'],
    // Atajos de la pestaña Recurrentes: nombre, proyecto, tipo y actividad.
    recurrentes: [
      { nombre: 'Revisión semanal', proyecto: '15', proyectoNombre: 'Sitio web', tipoActividad: 'Programacion', actividad: 'Revisión de sprint' },
      { nombre: 'Soporte interno', proyecto: '16', proyectoNombre: 'Viejo', tipoActividad: 'Analisis', actividad: '' }
    ],
    users: [{ codigo: 'JP', nombre: 'Juan Perez' }],
    defaults: { fecha: '2026-11-04', horaInicio: '09:30' }
  };
}


/**
 * Identidad como la arma 0005_auth.sql: el código llega en la cabecera
 * "x-codigo-usuario"; si no hay usuario, el arranque trae solo app, identity
 * y schemas (sin catálogos), igual que bootstrap_json(null).
 */
function identityJson(code) {
  const base = bootstrapData();
  if (code === 'JP') return base;
  return {
    app: base.app,
    identity: {
      email: '', emailVisible: false, user: null, source: '', reason: 'IDENTIFY',
      availableUsers: [{ codigo: 'JP', nombre: 'Juan Perez' }], hasUsers: true
    },
    schemas: base.schemas
  };
}

const backend = {
  apiBootstrap() {
    calls.push(['apiBootstrap', []]);
    return { ok: true, data: identityJson(requestHeaders['x-codigo-usuario']) };
  },
  apiDayEntries(fecha) {
    calls.push(['apiDayEntries', [fecha]]);
    return {
      ok: true,
      data: {
        fecha: fecha,
        // El servidor devuelve los registros de menor a mayor hora de inicio;
        // el panel del día debe mostrarlos al revés.
        entries: [
          entry({
            _row: 9, horaInicio: '07:00', horaFin: '07:30', minutos: 30,
            tipoActividad: 'Analisis', actividad: 'Revisión de backlog'
          }),
          entry()
        ],
        totalMinutos: 120,
        count: 2
      }
    };
  },
  apiSaveTimeEntry(payload) {
    calls.push(['apiSaveTimeEntry', [payload]]);
    const saved = entry({
      _row: Number(payload._row) || 11,
      proyecto: payload.proyecto,
      tipoActividad: payload.tipoActividad,
      actividad: payload.actividad,
      observaciones: payload.observaciones || '',
      horaInicio: payload.horaInicio,
      horaFin: payload.horaFin || '10:00',
      minutos: 60,
      fecha: payload.fecha
    });
    return {
      ok: true,
      data: {
        entry: saved,
        dayEntries: { fecha: payload.fecha, entries: [saved], totalMinutos: 60, count: 1 },
        // El servidor marca "updated" cuando el payload traia "_row".
        updated: !!payload._row
      }
    };
  },
  apiListTable(table) {
    calls.push(['apiListTable', [table]]);
    const schemas = bootstrapData().schemas;
    if (String(table) === 'TiposActividad') {
      // Igual que 0006_horas_tipos.sql: cada tipo con sus minutos del mes, del
      // mes anterior y del año (el total y el % los calcula el cliente).
      return {
        ok: true,
        data: {
          table: table,
          schema: schemas.TiposActividad,
          rows: [
            { _row: 2, tipo: 'Programacion', minutosMes: 90, minutosMesAnterior: 0, minutosAnio: 300 },
            { _row: 3, tipo: 'Analisis', minutosMes: 30, minutosMesAnterior: 60, minutosAnio: 60 },
            { _row: 4, tipo: 'Soporte', minutosMes: 0, minutosMesAnterior: 15, minutosAnio: 45 }
          ],
          clients: []
        }
      };
    }
    return {
      ok: true,
      data: {
        table: table,
        schema: schemas.Proyectos,
        rows: [
          { _row: 2, numero: '15', nombre: 'Sitio web', numeroCliente: '1', clienteNombre: 'Acme', activo: true, fechaCreacion: '2026-01-05', minutosMes: 90, minutosMesAnterior: 0, minutosAnio: 300 },
          { _row: 3, numero: '7', nombre: 'App móvil', numeroCliente: '1', clienteNombre: 'Acme', activo: true, fechaCreacion: '2026-02-10', minutosMes: 240, minutosMesAnterior: 30, minutosAnio: 600 },
          { _row: 4, numero: '9', nombre: 'Soporte', numeroCliente: '0', clienteNombre: '', activo: false, fechaCreacion: '2026-03-01', minutosMes: 0, minutosMesAnterior: 15, minutosAnio: 45 }
        ],
        clients: [{ numero: '1', nombre: 'Acme' }]
      }
    };
  },
  apiListEntries(filters) {
    calls.push(['apiListEntries', [filters]]);
    return { ok: true, data: { desde: filters.desde, hasta: filters.hasta, entries: [entry()], totalMinutos: 90, count: 1, truncated: false } };
  },
  apiDeleteTimeEntry(row) {
    calls.push(['apiDeleteTimeEntry', [row]]);
    return { ok: true, data: { deleted: true, row: row } };
  },
  apiDeleteTableRow(table, key) {
    calls.push(['apiDeleteTableRow', [table, key]]);
    return { ok: true, data: { deleted: true, table: table, key: key } };
  },
  apiSaveTableRow(table, payload) {
    calls.push(['apiSaveTableRow', [table, payload]]);
    return { ok: true, data: { table: table, row: Object.assign({ _row: 7 }, payload), created: !payload._row } };
  },
  /**
   * Detalle de un proyecto (drill down). El proyecto 9 no tiene registros.
   * El mock no reproduce el orden ni la paginacion del servidor: entrega dos
   * paginas ya armadas para comprobar que el cliente las pide y las pinta.
   */
  apiProjectDetail(numero, page) {
    calls.push(['apiProjectDetail', [numero, page]]);
    const p = Math.max(1, Number(page) || 1);
    const vacio = String(numero) === '9';

    const octubre = {
      monthKey: '2026-10',
      label: 'Octubre 2026',
      count: 1,
      totalMinutos: 60,
      monthCount: 1,
      monthMinutos: 60,
      entries: [
        entry({
          _row: 13, fecha: '2026-10-05', horaInicio: '09:00', horaFin: '10:00', minutos: 60,
          tipoActividad: 'Analisis', actividad: 'De octubre', observaciones: 'Cierre del mes'
        })
      ]
    };

    const noviembre = {
      monthKey: '2026-11',
      label: 'Noviembre 2026',
      count: 2,
      totalMinutos: 90,
      monthCount: 2,
      monthMinutos: 90,
      entries: [
        entry({
          _row: 10, fecha: '2026-11-01', horaInicio: '08:00', horaFin: '09:00', minutos: 60,
          actividad: 'Primera del mes'
        }),
        entry({
          _row: 11, fecha: '2026-11-02', horaInicio: '08:00', horaFin: '08:30', minutos: 30,
          actividad: 'Segunda del mes'
        })
      ]
    };

    return {
      ok: true,
      data: {
        proyecto: {
          numero: String(numero), nombre: 'Sitio web', cliente: 'Acme',
          activo: true, fechaCreacion: '2026-01-05'
        },
        periods: {
          monthLabel: 'noviembre 2026', previousMonthLabel: 'octubre 2026', yearLabel: 'año 2026'
        },
        totals: vacio
          ? { minutosMes: 0, minutosMesAnterior: 0, minutosAnio: 0, totalMinutos: 0, count: 0 }
          : { minutosMes: 90, minutosMesAnterior: 60, minutosAnio: 300, totalMinutos: 150, count: 150 },
        rango: vacio ? { desde: '', hasta: '' } : { desde: '2026-10-05', hasta: '2026-11-02' },
        page: vacio ? 1 : p,
        pageSize: 100,
        pageCount: vacio ? 1 : 2,
        months: vacio ? [] : (p === 1 ? [noviembre] : [octubre])
      }
    };
  },
  apiIdentifyUser(codigo) {
    calls.push(['apiIdentifyUser', [codigo]]);
    const code = String(codigo || '').trim().toUpperCase();
    if (!code) return { ok: false, error: 'Selecciona un usuario.' };
    if (code !== 'JP') {
      return { ok: false, error: 'El código de usuario "' + code + '" no existe en la tabla Usuarios.' };
    }
    return { ok: true, data: bootstrapData() };
  },
  apiForgetIdentity() {
    calls.push(['apiForgetIdentity', []]);
    return { ok: true, data: identityJson('') };
  }
};

/* ---------------------------------------------------------- Supabase falso */
// Parámetros de cada función RPC, en el orden en que el cliente los manda.
const RPC_PARAMS = {
  api_bootstrap: [],
  api_identify_user: ['codigo'],
  api_forget_identity: [],
  api_day_entries: ['fecha'],
  api_save_time_entry: ['payload'],
  api_list_entries: ['filtros'],
  api_delete_time_entry: ['p_row'],
  api_list_table: ['tabla'],
  api_save_table_row: ['p_tabla', 'p_fila'],
  api_delete_table_row: ['p_tabla', 'p_clave'],
  api_project_detail: ['numero', 'page']
};

// Función RPC -> método del backend falso (los mismos nombres de Api.gs).
const RPC_METHOD = {
  api_bootstrap: 'apiBootstrap',
  api_identify_user: 'apiIdentifyUser',
  api_forget_identity: 'apiForgetIdentity',
  api_day_entries: 'apiDayEntries',
  api_save_time_entry: 'apiSaveTimeEntry',
  api_list_entries: 'apiListEntries',
  api_delete_time_entry: 'apiDeleteTimeEntry',
  api_list_table: 'apiListTable',
  api_save_table_row: 'apiSaveTableRow',
  api_delete_table_row: 'apiDeleteTableRow',
  api_project_detail: 'apiProjectDetail'
};

// Peticiones HTTP que hace el cliente: { url, fn, headers, body }.
const requests = [];
// Cabeceras de la petición en curso (el backend falso las consulta).
let requestHeaders = {};

function fakeResponse(status, payload) {
  const text = JSON.stringify(payload === undefined ? null : payload);
  return {
    ok: status >= 200 && status < 300,
    status: status,
    text: () => Promise.resolve(text),
    json: () => Promise.resolve(JSON.parse(text))
  };
}

/**
 * fetch falso: POST {url}/rest/v1/rpc/{fn} con los parámetros con nombre,
 * igual que PostgREST. Un error del backend responde HTTP 400 con { message },
 * que es lo que devuelve public.exigir() en Supabase.
 */
function fakeFetch(url, options) {
  return new Promise((resolve) => setTimeout(() => {
    const target = String(url);
    const fn = target.split('/rest/v1/rpc/')[1] || '';
    const body = (options && options.body) ? JSON.parse(options.body) : {};
    const headers = (options && options.headers) || {};

    requests.push({ url: target, fn: fn, headers: headers, body: body });
    requestHeaders = headers;

    const method = RPC_METHOD[fn];
    const args = (RPC_PARAMS[fn] || []).map((name) => body[name]);

    let status = 200;
    let payload = null;
    try {
      if (!method) throw new Error('RPC inexistente: ' + fn);
      const result = backend[method].apply(backend, args);
      if (result && result.ok === false) {
        status = 400;
        payload = { message: result.error || 'Error del servidor.' };
      } else {
        payload = result && result.data !== undefined ? result.data : result;
      }
    } catch (error) {
      status = 400;
      payload = { message: error.message };
    }

    resolve(fakeResponse(status, payload));
  }, 0));
}


/* ---------------------------------------------------------- Contexto */
const storage = new Map();
const localStorage = {
  getItem(key) { return storage.has(key) ? storage.get(key) : null; },
  setItem(key, value) { storage.set(key, String(value)); },
  removeItem(key) { storage.delete(key); }
};

// Navegador que ya recordaba su usuario (tras identificarse una vez).
storage.set('timesheet.codigoUsuario', 'JP');

const sandbox = {
  console: console,
  setTimeout: setTimeout,
  clearTimeout: clearTimeout,
  document: document,
  fetch: fakeFetch,
  localStorage: localStorage,
  // Clave de ejemplo con el formato nuevo (publishable). La anon clásica (JWT)
  // se prueba en el smoke test cambiando SUPABASE_CONFIG.anonKey.
  SUPABASE_CONFIG: { url: 'https://demo.supabase.co', anonKey: 'sb_publishable_demo' }
};
const context = vm.createContext(sandbox);
sandbox.window = context;
sandbox.location = { reload() {} };

function loadPartial(file) {
  const html = fs.readFileSync(path.join(ROOT, file), 'utf8');
  const match = html.match(/<script>([\s\S]*)<\/script>/);
  if (!match) throw new Error('No se encontro <script> en ' + file);
  vm.runInContext(match[1], context, { filename: file });
}

['ClientCore.html', 'ClientTime.html', 'ClientBulk.html', 'ClientTables.html', 'ClientApp.html'].forEach(loadPartial);

const tick = (ms) => new Promise((resolve) => setTimeout(resolve, ms || 60));
const evalIn = (code) => vm.runInContext(code, context, { filename: 'eval' });
const get = (id) => document.getElementById(id);

/** Simula que el HTML no trae ciertos ids (por ejemplo, una versión anterior). */
function setMissing(ids) {
  missing.clear();
  (ids || []).forEach((id) => missing.add(id));
}

const failures = [];

function check(label, condition, detail) {
  if (condition) {
    console.log('OK   ' + label);
  } else {
    failures.push(label + (detail ? ' :: ' + detail : ''));
    console.log('FAIL ' + label + (detail ? ' :: ' + detail : ''));
  }
}

module.exports = {
  context, get, calls, requests, storage, check, failures, tick, sandbox, elements, backend, evalIn, setMissing
};

