import request from 'supertest';
import jwt from 'jsonwebtoken';
import pool from '../../config/db.js';
import { buildApp, AUTH_PREFIX, SDK_PREFIX } from '../helpers/app.js';

// ⚠️ Estas pruebas ESCRIBEN en la BD. Úsalas solo con una BD de pruebas y RUN_DB_TESTS=true.
const RUN = process.env.RUN_DB_TESTS === 'true';
const suite = RUN ? describe : describe.skip;

const ROL_CLIENTE = process.env.TEST_ROL_CLIENTE || 'Usuario';
const ROL_CHEF = process.env.TEST_ROL_CHEF || 'Chef';
const PASSWORD = 'Prueba#12345';
const sufijo = Date.now();

suite('Integración con BD real (Express + PostgreSQL)', () => {
  const app = buildApp();
  const creados = { usuarios: [], pedidos: [] };
  let platillo; // un platillo disponible con receta, tomado de la BD
  let cliente;
  let chef;

  async function registrarYLogin(rol, etiqueta) {
    const nombre = `${etiqueta} Test ${sufijo}`;
    const email = `${etiqueta.toLowerCase()}_${sufijo}@hella.test`;
    const reg = await request(app).post(`${AUTH_PREFIX}/register`).send({ nombre, email, password: PASSWORD, rol });
    expect(reg.status).toBe(201);
    const login = await request(app).post(`${AUTH_PREFIX}/login`).send({ email, password: PASSWORD });
    expect(login.status).toBe(200);
    const id = jwt.decode(login.body.token).id;
    creados.usuarios.push(id);
    return { id, nombre, email, token: login.body.token };
  }

  async function crearPedido(extra = {}) {
    const res = await request(app)
      .post(`${SDK_PREFIX}/cliente/pedidos`)
      .set('Authorization', `Bearer ${cliente.token}`)
      .send({
        zona_domicilio: 'Zona Test',
        numero_comensales: 2,
        prioridad: 'Normal',
        items: [{ platillo_id: platillo.id, cantidad: 2, precio_unitario: 0.01 }],
        ...extra,
      });
    expect(res.status).toBe(201);
    creados.pedidos.push(res.body.pedido.id);
    return res.body.pedido.id;
  }

  beforeAll(async () => {
    const r = await pool.query(`
      SELECT p.id, p.precio FROM public.platillos p
      WHERE p.disponible = true
        AND EXISTS (SELECT 1 FROM public.recetas r WHERE r.platillo_id = p.id)
      LIMIT 1`);
    if (r.rows.length === 0) {
      throw new Error('La BD de pruebas necesita al menos un platillo disponible con receta.');
    }
    platillo = r.rows[0];
    cliente = await registrarYLogin(ROL_CLIENTE, 'Cliente');
    chef = await registrarYLogin(ROL_CHEF, 'Chef');
  });

  afterAll(async () => {
    // Limpieza acotada: solo las filas creadas por estas pruebas.
    if (creados.pedidos.length) {
      await pool.query('DELETE FROM public.historial_servicios WHERE pedido_id = ANY($1::bigint[])', [creados.pedidos]);
      await pool.query('DELETE FROM public.detalle_pedido WHERE pedido_id = ANY($1::bigint[])', [creados.pedidos]);
      await pool.query('DELETE FROM public.pedidos WHERE id = ANY($1::bigint[])', [creados.pedidos]);
    }
    if (creados.usuarios.length) {
      await pool.query('DELETE FROM public.pedidos WHERE usuario_id = ANY($1::bigint[])', [creados.usuarios]);
      await pool.query('DELETE FROM public.usuario_rol WHERE usuario_id = ANY($1::bigint[])', [creados.usuarios]);
      await pool.query('DELETE FROM public.usuarios WHERE id = ANY($1::bigint[])', [creados.usuarios]);
    }
    await pool.end();
  });

  // BEGIN I-01
  test('I-01 Crear pedido guarda el precio real de la BD e ignora el precio enviado por el cliente', async () => {
    const pedidoId = await crearPedido(); // el cliente envía precio_unitario = 0.01

    const det = await pool.query(
      'SELECT cantidad, precio_unitario FROM public.detalle_pedido WHERE pedido_id = $1',
      [pedidoId]
    );
    expect(det.rows).toHaveLength(1);
    expect(det.rows[0].cantidad).toBe(2);
    expect(Number(det.rows[0].precio_unitario)).toBe(Number(platillo.precio));
  });
  // END I-01

  // BEGIN I-02
  test('I-02 Completar un pedido fija hora_finalizacion y registra el servicio en el historial', async () => {
    const pedidoId = await crearPedido();

    const res = await request(app)
      .patch(`${SDK_PREFIX}/kds/pedidos/${pedidoId}/estado`)
      .send({ estado: 'Completado', chef_id: chef.id });
    expect(res.status).toBe(200);

    const ped = await pool.query('SELECT estado, hora_finalizacion FROM public.pedidos WHERE id = $1', [pedidoId]);
    expect(ped.rows[0].estado).toBe('Completado');
    expect(ped.rows[0].hora_finalizacion).not.toBeNull();

    const hist = await pool.query('SELECT chef_id FROM public.historial_servicios WHERE pedido_id = $1', [pedidoId]);
    expect(hist.rows).toHaveLength(1);
    expect(Number(hist.rows[0].chef_id)).toBe(chef.id);
  });
  // END I-02

  // BEGIN I-03
  test('I-03 Un pedido con un platillo inexistente hace ROLLBACK y no deja un pedido huérfano', async () => {
    const contar = async () =>
      (await pool.query('SELECT COUNT(*)::int AS n FROM public.pedidos WHERE usuario_id = $1', [cliente.id])).rows[0].n;
    const antes = await contar();

    const res = await request(app)
      .post(`${SDK_PREFIX}/cliente/pedidos`)
      .set('Authorization', `Bearer ${cliente.token}`)
      .send({
        zona_domicilio: 'Zona Rollback',
        numero_comensales: 1,
        items: [
          { platillo_id: platillo.id, cantidad: 1 },
          { platillo_id: 2147483647, cantidad: 1 }, // no existe
        ],
      });

    expect(res.status).toBe(400);
    expect(await contar()).toBe(antes);
  });
  // END I-03

  // BEGIN I-04
  test('I-04 Cambiar la disponibilidad de un platillo inexistente responde 404', async () => {
    const res = await request(app)
      .patch(`${SDK_PREFIX}/kds/platillos/2147483647/toggle`)
      .send({ disponible: false });

    expect(res.status).toBe(404);
  });
  // END I-04

  // BEGIN I-05
  test('I-05 El historial une pedido, cliente y chef del servicio completado', async () => {
    const pedidoId = await crearPedido();
    await request(app)
      .patch(`${SDK_PREFIX}/kds/pedidos/${pedidoId}/estado`)
      .send({ estado: 'Completado', chef_id: chef.id });

    const res = await request(app).get(`${SDK_PREFIX}/kds/historial`);
    expect(res.status).toBe(200);

    const fila = res.body.find((h) => h.pedido_id === pedidoId);
    expect(fila).toBeDefined();
    expect(fila.cliente_nombre).toBe(cliente.nombre);
    expect(fila.chef_nombre).toBe(chef.nombre);
    expect(fila.estado).toBe('Completado');
  });
  // END I-05
});
