import { jest } from '@jest/globals';
import request from 'supertest';
import bcrypt from 'bcrypt';
import jwt from 'jsonwebtoken';

// Usa una BD de PRUEBAS (nunca producción). Carga tests/security/schema.sql antes de ejecutar.
// Variables: RUN_DB_TESTS=true, TEST_DB_HOST, TEST_DB_PORT, TEST_DB_USER, TEST_DB_PASSWORD, TEST_DB_NAME, TEST_DB_SSL
const E = process.env;
E.DB_HOST = E.TEST_DB_HOST || 'localhost'; E.DB_PORT = E.TEST_DB_PORT || '5432';
E.DB_USER = E.TEST_DB_USER || 'postgres'; E.DB_PASSWORD = E.TEST_DB_PASSWORD || 'postgres';
E.DB_NAME = E.TEST_DB_NAME || 'hella_sec'; E.DB_SSL = E.TEST_DB_SSL || 'false';
E.ELASTIC_NODE = ''; E.RESEND_API_KEY = '';
const suite = E.RUN_DB_TESTS === 'true' ? describe : describe.skip;

const { default: app } = await import('../../server.js');
const { default: pool } = await import('../../config/db.js');
const config = (await import('../../config/env.js')).default;

let admin, chef, user;
const login = async (email) => (await request(app).post('/api/login').send({ email, password: 'Passw0rd!x' })).body.token;
const A = (t) => ({ Authorization: `Bearer ${t}` });

beforeAll(async () => {
  jest.spyOn(console, 'error').mockImplementation(() => {});
  jest.spyOn(console, 'log').mockImplementation(() => {});
  await pool.query('TRUNCATE detalle_pedido, historial_servicios, pedidos, usuario_rol, usuarios RESTART IDENTITY CASCADE');
  const h = await bcrypt.hash('Passw0rd!x', 10);
  for (const [n, e, r] of [['Ad', 'ad@h.com', 'Administrador'], ['Ch', 'ch@h.com', 'Chef'], ['Us', 'us@h.com', 'Usuario']]) {
    const u = await pool.query('INSERT INTO usuarios(nombre,email,password) VALUES($1,$2,$3) RETURNING id', [n, e, h]);
    await pool.query('INSERT INTO usuario_rol SELECT $1, id FROM roles WHERE nombre=$2', [u.rows[0].id, r]);
  }
  admin = await login('ad@h.com'); chef = await login('ch@h.com'); user = await login('us@h.com');
});
afterAll(() => pool.end());

suite('Autenticación y autorización', () => {
  test('login ok devuelve token/rol/nombre/email', async () => {
    const r = await request(app).post('/api/login').send({ email: 'ad@h.com', password: 'Passw0rd!x' });
    expect(r.status).toBe(200);
    expect(Object.keys(r.body).sort()).toEqual(['email', 'mensaje', 'nombre', 'rol', 'token']);
  });
  test('login incorrecto = 401 genérico, igual para correo inexistente', async () => {
    const a = await request(app).post('/api/login').send({ email: 'ad@h.com', password: 'mala' });
    const b = await request(app).post('/api/login').send({ email: 'no@h.com', password: 'mala' });
    expect(a.status).toBe(401); expect(b.status).toBe(401);
    expect(a.body.error).toBe(b.body.error);
  });
  test('login con body vacío / tipos raros no explota', async () => {
    expect((await request(app).post('/api/login')).status).toBe(401);
    expect((await request(app).post('/api/login').send({ email: { $ne: 1 }, password: [1] })).status).toBe(401);
  });
  test('JSON malformado = 400 sin detalles', async () => {
    const r = await request(app).post('/api/login').set('Content-Type', 'application/json').send('{"a":');
    expect(r.status).toBe(400); expect(r.body.codigo).toBe('JSON_INVALIDO');
    expect(JSON.stringify(r.body)).not.toMatch(/SyntaxError|at |node_modules/);
  });
  test('registro NO permite autoasignarse Administrador/Chef', async () => {
    for (const rol of ['Administrador', 'Chef']) {
      const r = await request(app).post('/api/register').send({ nombre: 'Hack', email: `h${rol}@x.com`, password: 'Abcdef12', rol });
      expect(r.status).toBe(403);
    }
  });
  test('registro como Usuario (y sin rol) ok; duplicado 400; password débil 400', async () => {
    expect((await request(app).post('/api/register').send({ nombre: 'Nuevo', email: 'n1@x.com', password: 'Abcdef12', rol: 'Usuario' })).status).toBe(201);
    expect((await request(app).post('/api/register').send({ nombre: 'Nuevo', email: 'n2@x.com', password: 'Abcdef12' })).status).toBe(201);
    const d = await request(app).post('/api/register').send({ nombre: 'Nuevo', email: 'n1@x.com', password: 'Abcdef12', rol: 'Usuario' });
    expect(d.status).toBe(400); expect(d.body.error).toMatch(/ya está registrado/);
    expect((await request(app).post('/api/register').send({ nombre: 'N', email: 'n3@x.com', password: '123' })).status).toBe(400);
  });
  test('Admin autenticado sí puede crear un Chef', async () => {
    const r = await request(app).post('/api/register').set(A(admin)).send({ nombre: 'Chef2', email: 'c2@x.com', password: 'Abcdef12', rol: 'Chef' });
    expect(r.status).toBe(201);
  });
  test('rutas admin: sin token 401, Usuario/Chef 403, Admin 200', async () => {
    expect((await request(app).get('/api/admin/usuarios')).status).toBe(401);
    expect((await request(app).get('/api/admin/usuarios').set(A(user))).status).toBe(403);
    expect((await request(app).get('/api/admin/stats').set(A(chef))).status).toBe(403);
    const r = await request(app).get('/api/admin/usuarios').set(A(admin));
    expect(r.status).toBe(200);
    expect(JSON.stringify(r.body)).not.toMatch(/password|\$2b\$/);
    expect((await request(app).get('/api/admin/stats').set(A(admin))).status).toBe(200);
  });
  test('Authorization: cualquier cosa rara = 401', async () => {
    for (const h of ['Bearer', 'Bearer x', 'Basic abc', 'Bearer a b']) {
      expect((await request(app).get('/api/admin/stats').set('Authorization', h)).status).toBe(401);
    }
  });
  test('token alg:none, firmado con otro secreto o sin issuer = 401', async () => {
    const none = Buffer.from('{"alg":"none","typ":"JWT"}').toString('base64url') + '.' + Buffer.from('{"id":1,"rol":"Administrador"}').toString('base64url') + '.';
    const falso = jwt.sign({ id: 1, rol: 'Administrador' }, 'clave_secreta_hella_2026');
    for (const t of [none, falso]) expect((await request(app).get('/api/admin/stats').set(A(t))).status).toBe(401);
  });
  test('token expirado = 401 TOKEN_EXPIRADO', async () => {
    const t = jwt.sign({ id: 1, rol: 'Administrador' }, config.jwt.secret, { algorithm: 'HS256', issuer: config.jwt.emisor, audience: config.jwt.audiencia, expiresIn: -10 });
    const r = await request(app).get('/api/admin/stats').set(A(t));
    expect(r.status).toBe(401); expect(r.body.codigo).toBe('TOKEN_EXPIRADO');
  });
  test('rol en el token se ignora: Usuario con token que dice Administrador sigue sin acceso', async () => {
    const u = await pool.query("SELECT id FROM usuarios WHERE email='us@h.com'");
    const t = jwt.sign({ id: u.rows[0].id, rol: 'Administrador' }, config.jwt.secret, { algorithm: 'HS256', issuer: config.jwt.emisor, audience: config.jwt.audiencia });
    expect((await request(app).get('/api/admin/stats').set(A(t))).status).toBe(403);
  });
  test('toggle: valida id, 404, no auto-inhabilitarse, y suspensión revoca token al instante', async () => {
    expect((await request(app).put('/api/admin/usuarios/abc/toggle').set(A(admin))).status).toBe(400);
    expect((await request(app).put('/api/admin/usuarios/99999/toggle').set(A(admin))).status).toBe(404);
    const me = await pool.query("SELECT id FROM usuarios WHERE email='ad@h.com'");
    expect((await request(app).put(`/api/admin/usuarios/${me.rows[0].id}/toggle`).set(A(admin))).status).toBe(400);
    const u = await pool.query("SELECT id FROM usuarios WHERE email='n1@x.com'");
    const tk = await (async () => (await request(app).post('/api/login').send({ email: 'n1@x.com', password: 'Abcdef12' })).body.token)();
    expect((await request(app).put(`/api/admin/usuarios/${u.rows[0].id}/toggle`).set(A(admin))).status).toBe(200);
    expect((await request(app).post('/sdk/cliente/pedidos').set(A(tk)).send({})).status).toBe(403);
    const l = await request(app).post('/api/login').send({ email: 'n1@x.com', password: 'Abcdef12' });
    expect(l.status).toBe(403);
    const l2 = await request(app).post('/api/login').send({ email: 'n1@x.com', password: 'incorrecta1' });
    expect(l2.status).toBe(401); // no revela suspensión sin contraseña
  });
});

suite('/sdk', () => {
  test('catálogo público', async () => {
    expect((await request(app).get('/sdk/categorias')).status).toBe(200);
    expect((await request(app).get('/sdk/platillos')).status).toBe(200);
    const m = await request(app).get('/sdk/cliente/menu'); expect(m.status).toBe(200); expect(m.body).toHaveLength(1);
  });
  test('KDS: sin token 401, Usuario 403, Chef/Admin 200', async () => {
    for (const p of ['/sdk/kds/pedidos', '/sdk/kds/historial', '/sdk/kds/configuracion', '/sdk/kds/receta/1']) {
      expect((await request(app).get(p)).status).toBe(401);
      expect((await request(app).get(p).set(A(user))).status).toBe(403);
      expect((await request(app).get(p).set(A(chef))).status).toBe(200);
    }
    expect((await request(app).get('/sdk/kds/pedidos').set(A(admin))).status).toBe(200);
    expect((await request(app).get('/sdk/kds/receta/abc').set(A(chef))).status).toBe(400);
    expect((await request(app).get('/sdk/kds/receta/2').set(A(chef))).status).toBe(404);
  });
  let pedidoId;
  test('pedido: precio real desde BD, usuario desde token, validaciones', async () => {
    const r = await request(app).post('/sdk/cliente/pedidos').set(A(user)).send({
      usuario_id: 1, zona_domicilio: 'Centro', numero_comensales: 4, prioridad: 'Alta',
      items: [{ platillo_id: 1, cantidad: 2, precio_unitario: 0.01 }],
    });
    expect(r.status).toBe(201); pedidoId = r.body.pedido.id;
    const us = await pool.query("SELECT id FROM usuarios WHERE email='us@h.com'");
    expect(r.body.pedido.usuario_id).toBe(us.rows[0].id);
    const d = await pool.query('SELECT precio_unitario FROM detalle_pedido WHERE pedido_id=$1', [pedidoId]);
    expect(Number(d.rows[0].precio_unitario)).toBe(250.5);
    const bad = [
      { zona_domicilio: 'Centro', numero_comensales: 4, items: [{ platillo_id: 2, cantidad: 1 }] }, // sin receta
      { zona_domicilio: 'Centro', numero_comensales: 0, items: [{ platillo_id: 1, cantidad: 1 }] },
      { zona_domicilio: 'Centro', numero_comensales: 2, items: [{ platillo_id: 1, cantidad: -5 }] },
      { zona_domicilio: 'Centro', numero_comensales: 2, prioridad: 'Hacker', items: [{ platillo_id: 1, cantidad: 1 }] },
      { zona_domicilio: 'Centro', numero_comensales: 2, items: [] },
      { zona_domicilio: 'Centro', numero_comensales: 2, items: [null] },
    ];
    for (const b of bad) { const x = await request(app).post('/sdk/cliente/pedidos').set(A(user)).send(b); expect(x.status).toBe(400); }
    expect((await request(app).post('/sdk/cliente/pedidos').send({})).status).toBe(401);
    expect((await request(app).post('/sdk/pedidos').send({})).status).toBe(401);
  });
  test('estado: Usuario 403; Chef ok; chef_id viene del token; historial idempotente', async () => {
    expect((await request(app).patch(`/sdk/kds/pedidos/${pedidoId}/estado`).set(A(user)).send({ estado: 'Listo' })).status).toBe(403);
    expect((await request(app).patch(`/sdk/kds/pedidos/${pedidoId}/estado`).set(A(chef)).send({ estado: 'Inventado' })).status).toBe(400);
    for (let i = 0; i < 2; i++) {
      const r = await request(app).patch(`/sdk/kds/pedidos/${pedidoId}/estado`).set(A(chef)).send({ estado: 'Completado', chef_id: 1 });
      expect(r.status).toBe(200);
    }
    const h = await pool.query('SELECT chef_id FROM historial_servicios WHERE pedido_id=$1', [pedidoId]);
    const c = await pool.query("SELECT id FROM usuarios WHERE email='ch@h.com'");
    expect(h.rows).toHaveLength(1); expect(h.rows[0].chef_id).toBe(c.rows[0].id);
    expect((await request(app).patch('/sdk/kds/pedidos/99999/estado').set(A(chef)).send({ estado: 'Listo' })).status).toBe(404);
  });
  test('toggle platillo valida boolean y existencia', async () => {
    expect((await request(app).patch('/sdk/kds/platillos/1/toggle').set(A(chef)).send({ disponible: 'x' })).status).toBe(400);
    expect((await request(app).patch('/sdk/kds/platillos/999/toggle').set(A(chef)).send({ disponible: true })).status).toBe(404);
    expect((await request(app).patch('/sdk/kds/platillos/1/toggle').set(A(chef)).send({ disponible: true })).status).toBe(200);
  });
});

suite('Contacto, búsqueda y errores', () => {
  test('contacto: validación y servicio de correo no configurado => 503 genérico', async () => {
    expect((await request(app).post('/api/contacto').send({})).status).toBe(400);
    const r = await request(app).post('/api/contacto').send({ nombre: 'Ana', correo: 'a@a.com', asunto: 'Reservacion', mensaje: '<script>alert(1)</script> hola' });
    expect(r.status).toBe(503);
    expect((await request(app).post('/api/contacto').set('Authorization', 'Bearer malo').send({})).status).toBe(401);
  });
  test('búsqueda: valida q y sin Elastic => 503 genérico', async () => {
    expect((await request(app).get('/api/buscar')).status).toBe(400);
    expect((await request(app).get('/api/buscar?q=a&q=b')).status).toBe(400);
    expect((await request(app).get('/api/buscar?q=' + 'a'.repeat(101))).status).toBe(400);
    expect((await request(app).get('/api/buscar?q=:*()')).status).toBe(400);
    expect((await request(app).get('/api/buscar?q=pan')).status).toBe(503);
  });
  test('404 JSON, sin cabecera x-powered-by, helmet, cache y request id', async () => {
    const r = await request(app).get('/api/no-existe');
    expect(r.status).toBe(404); expect(r.body.codigo).toBe('RUTA_NO_ENCONTRADA');
    const h = (await request(app).get('/')).headers;
    expect(h['x-powered-by']).toBeUndefined();
    expect(h['strict-transport-security']).toBeDefined();
    expect(h['x-content-type-options']).toBe('nosniff');
    expect(h['x-request-id']).toBeDefined();
    expect((await request(app).get('/api/admin/stats')).headers['cache-control']).toBe('no-store');
  });
  test('CORS: origen no permitido = 403; permitido ok', async () => {
    const mal = await request(app).get('/').set('Origin', 'https://evil.com');
    expect(mal.status).toBe(403); expect(mal.headers['access-control-allow-origin']).toBeUndefined();
    const ok = await request(app).get('/').set('Origin', 'https://hella-cyan.vercel.app');
    expect(ok.status).toBe(200); expect(ok.headers['access-control-allow-origin']).toBe('https://hella-cyan.vercel.app');
  });
  test('error interno de BD no filtra nada', async () => {
    const spy = jest.spyOn(pool, 'query').mockRejectedValueOnce(Object.assign(new Error('relation "platillos" does not exist at /app/routes.js:99'), { code: '42P01' }));
    const r = await request(app).get('/sdk/categorias');
    spy.mockRestore();
    expect(r.status).toBe(500);
    expect(JSON.stringify(r.body)).not.toMatch(/relation|platillos|routes\.js|42P01|stack/);
    expect(r.body.codigo).toBe('ERROR_INTERNO');
  });
  test('payload > 100kb = 413', async () => {
    const r = await request(app).post('/api/login').send({ email: 'a@a.com', password: 'x'.repeat(200000) });
    expect(r.status).toBe(413);
  });
});
