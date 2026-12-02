import { jest } from '@jest/globals';
import express from 'express';
import request from 'supertest';
import jwt from 'jsonwebtoken';

// ── Dobles de prueba: la BD y bcrypt se simulan, así se prueba SOLO la lógica de authRoutes.js ──
const query = jest.fn();
const hash = jest.fn();
const compare = jest.fn();

jest.unstable_mockModule('../../config/db.js', () => ({ default: { query } }));
jest.unstable_mockModule('bcrypt', () => ({ default: { hash, compare } }));

const { default: authRoutes } = await import('../../authRoutes.js');

const app = express();
app.use(express.json());
app.use('/api', authRoutes);

const SECRET = 'clave_secreta_hella_2026'; // la misma que está fija en authRoutes.js

const usuarioBD = (extra = {}) => ({
  id: 5,
  password: '$2b$10$hashguardado',
  nombre: 'Chef Ana',
  email: 'ana@hella.com',
  rol: 'Chef',
  deshabilitado_en: null,
  ...extra,
});

// Simula la BD para el flujo de /register
function bdRegistro({ rolExiste = true } = {}) {
  query.mockImplementation(async (sql) => {
    if (/FROM usuarios WHERE email/.test(sql)) return { rows: [] };
    if (/INSERT INTO usuarios\b/.test(sql)) return { rows: [{ id: 9 }] };
    if (/FROM roles/.test(sql)) return { rows: rolExiste ? [{ id: 2 }] : [] };
    if (/INSERT INTO usuario_rol/.test(sql)) return { rows: [] };
    throw new Error(`SQL inesperado: ${sql}`);
  });
}

beforeEach(() => {
  query.mockReset();
  hash.mockReset();
  compare.mockReset();
  jest.spyOn(console, 'error').mockImplementation(() => {});
});

afterEach(() => {
  jest.restoreAllMocks();
});

describe('authRoutes.js — pruebas unitarias', () => {
  // BEGIN U-01
  test('U-01 Login con correo inexistente responde 401 y no compara contraseñas', async () => {
    query.mockResolvedValue({ rows: [] });

    const res = await request(app).post('/api/login').send({ email: 'nadie@hella.com', password: 'x' });

    expect(res.status).toBe(401);
    expect(res.body.error).toBe('El correo o la contraseña son incorrectos.');
    expect(compare).not.toHaveBeenCalled();
  });
  // END U-01

  // BEGIN U-02
  test('U-02 Login con cuenta deshabilitada responde 403 sin emitir token', async () => {
    query.mockResolvedValue({ rows: [usuarioBD({ deshabilitado_en: new Date() })] });

    const res = await request(app).post('/api/login').send({ email: 'ana@hella.com', password: 'Secreta123' });

    expect(res.status).toBe(403);
    expect(res.body.error).toMatch(/suspendida/i);
    expect(res.body.token).toBeUndefined();
    expect(compare).not.toHaveBeenCalled();
  });
  // END U-02

  // BEGIN U-03
  test('U-03 Login con contraseña incorrecta responde 401 sin token', async () => {
    query.mockResolvedValue({ rows: [usuarioBD()] });
    compare.mockResolvedValue(false);

    const res = await request(app).post('/api/login').send({ email: 'ana@hella.com', password: 'mala' });

    expect(res.status).toBe(401);
    expect(res.body.error).toBe('El correo o la contraseña son incorrectos.');
    expect(res.body.token).toBeUndefined();
  });
  // END U-03

  // BEGIN U-04
  test('U-04 Login válido devuelve token JWT (id, rol, 2 h) y los datos que usa la app', async () => {
    query.mockResolvedValue({ rows: [usuarioBD()] });
    compare.mockResolvedValue(true);

    const res = await request(app).post('/api/login').send({ email: 'ana@hella.com', password: 'Secreta123' });

    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ rol: 'Chef', nombre: 'Chef Ana', email: 'ana@hella.com' });
    expect(res.body.password).toBeUndefined();

    const payload = jwt.verify(res.body.token, SECRET);
    expect(payload.id).toBe(5);
    expect(payload.rol).toBe('Chef');
    expect(payload.exp - payload.iat).toBe(2 * 60 * 60);
  });
  // END U-04

  // BEGIN U-05
  test('U-05 Login con la BD caída responde 500 con mensaje genérico', async () => {
    query.mockRejectedValue(new Error('connection refused'));

    const res = await request(app).post('/api/login').send({ email: 'ana@hella.com', password: 'Secreta123' });

    expect(res.status).toBe(500);
    expect(res.body.error).toBe('Hubo un problema en el servidor.');
    expect(JSON.stringify(res.body)).not.toMatch(/connection refused/);
  });
  // END U-05

  // BEGIN U-06
  test('U-06 Registro con correo ya existente responde 400 y no inserta nada', async () => {
    query.mockResolvedValue({ rows: [{ id: 1 }] });

    const res = await request(app)
      .post('/api/register')
      .send({ nombre: 'Ana', email: 'ana@hella.com', password: 'Secreta123', rol: 'Usuario' });

    expect(res.status).toBe(400);
    expect(res.body.error).toBe('Este correo ya está registrado.');
    expect(hash).not.toHaveBeenCalled();
    expect(query).toHaveBeenCalledTimes(1); // solo el SELECT de verificación
  });
  // END U-06

  // BEGIN U-07
  test('U-07 Registro válido responde 201 y guarda la contraseña cifrada (nunca en texto plano)', async () => {
    bdRegistro();
    hash.mockResolvedValue('$2b$10$hashfalso');

    const res = await request(app)
      .post('/api/register')
      .send({ nombre: 'Ana', email: 'ana@hella.com', password: 'Secreta123', rol: 'Usuario' });

    expect(res.status).toBe(201);
    expect(hash).toHaveBeenCalledWith('Secreta123', 10);

    const insertUsuario = query.mock.calls.find(([sql]) => /INSERT INTO usuarios\b/.test(sql));
    expect(insertUsuario[1]).toEqual(['Ana', 'ana@hella.com', '$2b$10$hashfalso']);
    expect(insertUsuario[1]).not.toContain('Secreta123');
  });
  // END U-07

  // BEGIN U-08
  test('U-08 Registro con un rol inexistente responde 4xx y no deja un usuario huérfano', async () => {
    bdRegistro({ rolExiste: false });
    hash.mockResolvedValue('$2b$10$hashfalso');

    const res = await request(app)
      .post('/api/register')
      .send({ nombre: 'Ana', email: 'ana@hella.com', password: 'Secreta123', rol: 'RolQueNoExiste' });

    // Esperado: error del cliente (400) y NO haber creado el usuario antes de validar el rol.
    expect(res.status).toBeGreaterThanOrEqual(400);
    expect(res.status).toBeLessThan(500);
    const seCreoUsuario = query.mock.calls.some(([sql]) => /INSERT INTO usuarios\b/.test(sql));
    expect(seCreoUsuario).toBe(false);
  });
  // END U-08
});
