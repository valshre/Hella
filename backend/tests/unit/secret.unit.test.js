import { jest } from '@jest/globals';
import express from 'express';
import request from 'supertest';

// En producción se define JWT_SECRET. routes.js lo lee; authRoutes.js tiene la llave fija.
process.env.JWT_SECRET = 'secreto-de-produccion-distinto';

const query = jest.fn();
const compare = jest.fn();
const connect = jest.fn();

jest.unstable_mockModule('../../config/db.js', () => ({ default: { query, connect } }));
jest.unstable_mockModule('bcrypt', () => ({ default: { hash: jest.fn(), compare } }));

const { default: authRoutes } = await import('../../authRoutes.js');
const { default: routes } = await import('../../routes.js');

const app = express();
app.use(express.json());
app.use('/api', authRoutes);
app.use('/sdk', routes);

beforeEach(() => {
  jest.spyOn(console, 'error').mockImplementation(() => {});
  query.mockResolvedValue({
    rows: [{ id: 5, password: 'h', nombre: 'Ana', email: 'ana@hella.com', rol: 'Usuario', deshabilitado_en: null }],
  });
  compare.mockResolvedValue(true);
  connect.mockResolvedValue({ query: jest.fn().mockResolvedValue({ rows: [] }), release: jest.fn() });
});

// BEGIN U-09
test('U-09 El token emitido por /login es aceptado por las rutas protegidas cuando JWT_SECRET está definido', async () => {
  const login = await request(app).post('/api/login').send({ email: 'ana@hella.com', password: 'Secreta123' });
  expect(login.status).toBe(200);

  const res = await request(app)
    .post('/sdk/cliente/pedidos')
    .set('Authorization', `Bearer ${login.body.token}`)
    .send({ zona_domicilio: 'Centro', numero_comensales: 2, items: [{ platillo_id: 1, cantidad: 1 }] });

  // Si ambas llaves difieren, verificarToken rechaza un token legítimo.
  expect(res.body.error).not.toBe('La sesión no es válida o ha expirado');
});
// END U-09
