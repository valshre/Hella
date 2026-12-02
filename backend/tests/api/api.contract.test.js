import { jest } from '@jest/globals';

// Pruebas por API contra el servidor DESPLEGADO (o local): verifican el contrato que usa la app Flutter.
// Render (plan gratis) duerme el servidor: la primera petición puede tardar ~50 s.
jest.setTimeout(90000);

const BASE = (process.env.API_URL || 'https://hella-i3o7.onrender.com').replace(/\/$/, '');
const AUTH = process.env.AUTH_PREFIX || '/api';
const SDK = process.env.SDK_PREFIX || '/sdk';
const { CHEF_EMAIL, CHEF_PASSWORD } = process.env;

const suite = CHEF_EMAIL && CHEF_PASSWORD ? describe : describe.skip;

async function http(method, path, { token, body } = {}) {
  const res = await fetch(`${BASE}${path}`, {
    method,
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  let json = null;
  try {
    json = await res.json();
  } catch {
    /* sin cuerpo JSON */
  }
  return { status: res.status, body: json };
}

suite('Integración por API (contrato back ↔ app Flutter)', () => {
  let token;

  beforeAll(async () => {
    const r = await http('POST', `${AUTH}/login`, { body: { email: CHEF_EMAIL, password: CHEF_PASSWORD } });
    expect(r.status).toBe(200);
    token = r.body.token;
  });

  // BEGIN A-01
  test('A-01 POST /login del Chef devuelve token, rol, nombre y email (lo que lee AuthService)', async () => {
    const r = await http('POST', `${AUTH}/login`, { body: { email: CHEF_EMAIL, password: CHEF_PASSWORD } });

    expect(r.status).toBe(200);
    expect(typeof r.body.token).toBe('string');
    expect(r.body.rol).toBe('Chef');
    expect(typeof r.body.nombre).toBe('string');
    expect(r.body.email).toBe(CHEF_EMAIL);
  });
  // END A-01

  // BEGIN A-02
  test('A-02 GET /kds/pedidos devuelve los campos que consume el tablero de comandas', async () => {
    const r = await http('GET', `${SDK}/kds/pedidos`, { token });

    expect(r.status).toBe(200);
    expect(Array.isArray(r.body)).toBe(true);
    for (const p of r.body.slice(0, 5)) {
      expect(p).toEqual(
        expect.objectContaining({
          pedido_id: expect.anything(),
          estado: expect.any(String),
          prioridad: expect.any(String),
          hora_recepcion: expect.anything(),
          cliente_nombre: expect.any(String),
          platillos: expect.any(Array),
        })
      );
    }
  });
  // END A-02

  // BEGIN A-03
  test('A-03 El token emitido por /login es aceptado por las rutas protegidas (/cliente/pedidos)', async () => {
    const r = await http('POST', `${SDK}/cliente/pedidos`, { token, body: {} });

    // Cuerpo vacío → debe fallar por VALIDACIÓN (400), no por autenticación (401).
    expect(r.status).toBe(400);
  });
  // END A-03

  // BEGIN A-04
  test('A-04 GET /kds/pedidos sin token responde 401', async () => {
    const r = await http('GET', `${SDK}/kds/pedidos`);

    expect(r.status).toBe(401);
  });
  // END A-04

  // BEGIN A-05
  test('A-05 GET /kds/historial incluye total_platillos (campo que muestra la columna PLATILLOS)', async () => {
    const r = await http('GET', `${SDK}/kds/historial`, { token });

    expect(r.status).toBe(200);
    expect(r.body.length).toBeGreaterThan(0); // requiere al menos un pedido completado
    for (const h of r.body.slice(0, 5)) {
      expect(typeof h.total_platillos).toBe('number');
    }
  });
  // END A-05
});
