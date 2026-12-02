// routes.js  (ARCHIVO EDITADO - mismas rutas, montadas en /sdk)
import { Router } from 'express';
import pool from './config/db.js';
import { verificarToken, requerirRol, ROLES } from './middleware/auth.js';
import { peticionInvalida, noEncontrado } from './middleware/errores.js';
import { cuerpoComoObjeto, texto, entero, idParametro, booleano } from './utils/validar.js';
import { logSeguridad } from './utils/logger.js';

const router = Router();

const PRIORIDADES = ['Normal', 'Alta', 'Urgente'];
const ESTADOS_PEDIDO = ['Pendiente', 'En preparación', 'Listo', 'Completado'];
const MAX_ITEMS = 50;
const MAX_CANTIDAD = 99;
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

// ---------------------------------------------------------------------------
// Utilidad compartida: crea un pedido de forma transaccional.
//  - usuario_id SIEMPRE viene del token (nunca del body)  -> evita IDOR
//  - precio_unitario SIEMPRE viene de la BD (nunca del cliente) -> evita manipulación de precios
// ---------------------------------------------------------------------------
const registrarPedido = async (usuario, body) => {
  const zona = texto(body.zona_domicilio, 'zona_domicilio', { min: 3, max: 200 });
  const comensales = entero(body.numero_comensales, 'numero_comensales', { min: 1, max: 1000 });
  const notas = texto(body.notas_especiales, 'notas_especiales', { requerido: false, max: 1000, multilinea: true });
  const prioridad = body.prioridad === undefined || body.prioridad === null || body.prioridad === ''
    ? 'Normal'
    : body.prioridad;
  if (!PRIORIDADES.includes(prioridad)) throw peticionInvalida('La prioridad seleccionada no es válida');

  const { items } = body;
  if (!Array.isArray(items) || items.length === 0)
    throw peticionInvalida('Completa los datos del pedido y selecciona al menos un platillo');
  if (items.length > MAX_ITEMS) throw peticionInvalida(`Un pedido no puede tener más de ${MAX_ITEMS} platillos`);

  const lineas = items.map((item) => {
    if (!item || typeof item !== 'object' || Array.isArray(item))
      throw peticionInvalida('Uno de los platillos o sus cantidades no es válido');
    return {
      platilloId: entero(item.platillo_id, 'platillo_id'),
      cantidad: entero(item.cantidad, 'cantidad', { min: 1, max: MAX_CANTIDAD }),
    };
  });

  const client = await pool.connect();
  try {
    await client.query('BEGIN');

    const ids = [...new Set(lineas.map((l) => l.platilloId))];
    const { rows: platillos } = await client.query(
      `SELECT p.id, p.precio
         FROM public.platillos p
        WHERE p.id = ANY($1::int[])
          AND p.disponible = true
          AND EXISTS (SELECT 1 FROM public.recetas r WHERE r.platillo_id = p.id)`,
      [ids]
    );
    const precios = new Map(platillos.map((p) => [String(p.id), p.precio]));
    for (const id of ids) {
      if (!precios.has(String(id)))
        throw peticionInvalida(`El platillo ${id} no existe, no está disponible o no tiene receta`, 'PLATILLO_NO_DISPONIBLE');
    }

    const { rows } = await client.query(
      `INSERT INTO public.pedidos (usuario_id, zona_domicilio, numero_comensales, notas_especiales, prioridad)
       VALUES ($1, $2, $3, $4, $5)
       RETURNING *`,
      [usuario.id, zona, comensales, notas, prioridad]
    );
    const pedido = rows[0];

    for (const l of lineas) {
      await client.query(
        `INSERT INTO public.detalle_pedido (pedido_id, platillo_id, cantidad, precio_unitario)
         VALUES ($1, $2, $3, $4)`,
        [pedido.id, l.platilloId, l.cantidad, precios.get(String(l.platilloId))]
      );
    }

    await client.query('COMMIT');
    return pedido;
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    throw err;
  } finally {
    client.release();
  }
};

// ==========================================
// 1. MÓDULO DEL CLIENTE (WEB / APP)
// ==========================================

// Catálogo público (no requiere sesión)
router.get('/categorias', async (req, res) => {
  const result = await pool.query('SELECT * FROM public.categorias WHERE activo = true');
  res.json(result.rows);
});

router.get('/platillos', async (req, res) => {
  const result = await pool.query(`
    SELECT p.*, c.nombre as categoria_nombre
    FROM public.platillos p
    LEFT JOIN public.categorias c ON p.categoria_id = c.id
    WHERE p.eliminado_en IS NULL
    ORDER BY p.id ASC;
  `);
  res.json(result.rows);
});

// Crear un nuevo pedido (ahora exige sesión; el usuario sale del token)
router.post('/pedidos', verificarToken, async (req, res) => {
  const pedido = await registrarPedido(req.usuario, cuerpoComoObjeto(req));
  res.status(201).json({ message: 'Pedido programado exitosamente', pedido });
});

// Menú para clientes (sin mostrar la preparación) - público
router.get('/cliente/menu', async (req, res) => {
  const result = await pool.query(`
    SELECT
      p.id AS platillo_id, p.nombre, p.descripcion, p.precio, p.imagen_url,
      c.nombre AS categoria_nombre, r.tiempo_estimado_min
    FROM public.platillos p
    JOIN public.recetas r ON r.platillo_id = p.id
    LEFT JOIN public.categorias c ON c.id = p.categoria_id
    WHERE p.disponible = true AND c.activo = true
    ORDER BY c.nombre, p.nombre;
  `);
  res.json(result.rows);
});

// Registrar un nuevo pedido del cliente autenticado
router.post('/cliente/pedidos', verificarToken, async (req, res) => {
  const pedido = await registrarPedido(req.usuario, cuerpoComoObjeto(req));
  res.status(201).json({
    mensaje: 'Pedido registrado correctamente',
    cliente: { id: req.usuario.id, nombre: req.usuario.nombre },
    pedido,
  });
});

// NUEVO: Historial de pedidos del cliente autenticado.
//  - usuario_id SIEMPRE viene del token (nunca de la URL ni del body), así que
//    cada cliente solo puede ver SUS pedidos.
//  - El total se calcula en la BD con los precios guardados en detalle_pedido.
router.get('/cliente/pedidos', verificarToken, async (req, res) => {
  const result = await pool.query(
    `SELECT
       p.id AS pedido_id,
       p.estado,
       p.hora_recepcion,
       p.hora_finalizacion,
       COALESCE(SUM(dp.cantidad * dp.precio_unitario), 0) AS total,
       COALESCE(
         json_agg(
           json_build_object(
             'platillo_nombre', pl.nombre,
             'cantidad', dp.cantidad,
             'precio_unitario', dp.precio_unitario
           )
         ) FILTER (WHERE dp.id IS NOT NULL),
         '[]'::json
       ) AS platillos
     FROM public.pedidos p
     LEFT JOIN public.detalle_pedido dp ON dp.pedido_id = p.id
     LEFT JOIN public.platillos pl ON pl.id = dp.platillo_id
     WHERE p.usuario_id = $1
     GROUP BY p.id
     ORDER BY p.hora_recepcion DESC;`,
    [req.usuario.id]
  );
  res.json(result.rows);
});

// ==========================================
// 2. MÓDULO DEL CHEF (SDK / PANTALLA INTELIGENTE KDS)
//    Todo /kds/* exige sesión válida y rol Chef o Administrador.
// ==========================================
router.use('/kds', verificarToken, requerirRol(ROLES.CHEF, ROLES.ADMIN));

// Comandas activas
router.get('/kds/pedidos', async (req, res) => {
  const result = await pool.query(`
    SELECT
      p.id as pedido_id, p.estado, p.prioridad, p.zona_domicilio, p.numero_comensales,
      p.notas_especiales, p.hora_recepcion, u.nombre as cliente_nombre,
      json_agg(
        json_build_object(
          'detalle_id', dp.id,
          'platillo_id', pl.id,
          'platillo_nombre', pl.nombre,
          'cantidad', dp.cantidad,
          'precio_unitario', dp.precio_unitario
        )
      ) AS platillos
    FROM public.pedidos p
    JOIN public.usuarios u ON p.usuario_id = u.id
    LEFT JOIN public.detalle_pedido dp ON p.id = dp.pedido_id
    LEFT JOIN public.platillos pl ON dp.platillo_id = pl.id
    WHERE p.estado != 'Completado'
    GROUP BY p.id, u.nombre
    ORDER BY
      CASE WHEN p.prioridad = 'Urgente' THEN 1 WHEN p.prioridad = 'Alta' THEN 2 ELSE 3 END,
      p.hora_recepcion ASC;
  `);
  res.json(result.rows);
});

// Receta / ficha técnica
router.get('/kds/receta/:platillo_id', async (req, res) => {
  const platilloId = idParametro(req.params.platillo_id, 'platillo_id');
  const result = await pool.query(
    `SELECT r.*, p.nombre as platillo_nombre, p.imagen_url
       FROM public.recetas r
       JOIN public.platillos p ON r.platillo_id = p.id
      WHERE r.platillo_id = $1;`,
    [platilloId]
  );
  if (result.rows.length === 0) throw noEncontrado('Receta no encontrada para este platillo', 'RECETA_NO_ENCONTRADA');
  res.json(result.rows[0]);
});

// Cambiar disponibilidad de un platillo
router.patch('/kds/platillos/:id/toggle', async (req, res) => {
  const id = idParametro(req.params.id);
  const disponible = booleano(cuerpoComoObjeto(req).disponible, 'disponible');

  const result = await pool.query(
     'UPDATE public.platillos SET disponible = $1 WHERE id = $2 AND eliminado_en IS NULL RETURNING *',
    [disponible, id]
  );
  if (result.rows.length === 0) throw noEncontrado('Platillo no encontrado', 'PLATILLO_NO_ENCONTRADO');

  logSeguridad('platillo_disponibilidad', req, { platilloId: id, disponible });
  res.json({ message: 'Estado del platillo actualizado', platillo: result.rows[0] });
});

// Cambiar estado de un pedido
router.patch('/kds/pedidos/:id/estado', async (req, res) => {
  const id = idParametro(req.params.id);
  const { estado } = cuerpoComoObjeto(req);
  if (typeof estado !== 'string' || !ESTADOS_PEDIDO.includes(estado)) throw peticionInvalida('Estado no válido', 'ESTADO_INVALIDO');

  // chef_id se toma de la sesión (no del body): el historial no se puede falsificar.
  const chefId = req.usuario.id;

  const client = await pool.connect();
  try {
    await client.query('BEGIN');

    const result = await client.query(
      `UPDATE public.pedidos
          SET estado = $1::varchar,
              hora_finalizacion = CASE WHEN $1::varchar = 'Completado' THEN CURRENT_TIMESTAMP ELSE hora_finalizacion END
        WHERE id = $2
        RETURNING *;`,
      [estado, id]
    );
    if (result.rows.length === 0) throw noEncontrado('Pedido no encontrado', 'PEDIDO_NO_ENCONTRADO');

    if (estado === 'Completado') {
      // Idempotente: no duplica el historial si se completa dos veces (doble clic).
      await client.query(
        `INSERT INTO public.historial_servicios (pedido_id, chef_id, resumen_platillos, completado_en)
         SELECT $1::int, $2::int, $3::text, CURRENT_TIMESTAMP
          WHERE NOT EXISTS (SELECT 1 FROM public.historial_servicios WHERE pedido_id = $1::int)`,
        [id, chefId, `Pedido #${id} completado con éxito`]
      );
    }

    await client.query('COMMIT');
    res.json({ message: 'Estado del pedido actualizado', pedido: result.rows[0] });
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    throw err;
  } finally {
    client.release();
  }
});

// Perfil del usuario autenticado
router.get('/perfil', verificarToken, async (req, res) => {
  const { rows } = await pool.query(
    'SELECT id, nombre, email FROM public.usuarios WHERE id = $1',
    [req.usuario.id]
  );
  if (rows.length === 0) throw noEncontrado('Usuario no encontrado', 'USUARIO_NO_ENCONTRADO');
  res.json({ ...rows[0], rol: req.usuario.rol, roles: req.usuario.roles });
});

// Editar perfil (nombre y/o correo)
router.patch('/perfil', verificarToken, async (req, res) => {
  const body = cuerpoComoObjeto(req);

  const nombre = body.nombre === undefined ? null : texto(body.nombre, 'nombre', { min: 2, max: 100 });
  let email = null;
  if (body.email !== undefined) {
    email = texto(body.email, 'email', { min: 5, max: 254 }).toLowerCase();
    if (!EMAIL_RE.test(email)) throw peticionInvalida('Ingresa un correo válido', 'EMAIL_INVALIDO');
  }
  if (nombre === null && email === null) throw peticionInvalida('No hay cambios que guardar');

  if (email !== null) {
    const dup = await pool.query(
      'SELECT 1 FROM public.usuarios WHERE lower(email) = $1 AND id <> $2',
      [email, req.usuario.id]
    );
    if (dup.rows.length) throw peticionInvalida('Ese correo ya está en uso', 'EMAIL_EN_USO');
  }

  try {
    const { rows } = await pool.query(
      `UPDATE public.usuarios
          SET nombre = COALESCE($1, nombre),
              email  = COALESCE($2, email)
        WHERE id = $3
        RETURNING id, nombre, email`,
      [nombre, email, req.usuario.id]
    );
    logSeguridad('perfil_actualizado', req, { campos: [nombre !== null && 'nombre', email !== null && 'email'].filter(Boolean) });
    res.json({ message: 'Perfil actualizado', perfil: { ...rows[0], rol: req.usuario.rol } });
  } catch (err) {
    if (err.code === '23505') throw peticionInvalida('Ese correo ya está en uso', 'EMAIL_EN_USO');
    throw err;
  }
});

// Historial: TODOS los pedidos de TODOS los usuarios (solo Chef/Admin por router.use('/kds')).
// Filtros opcionales: ?estado=Completado&limit=200&offset=0
router.get('/kds/historial', async (req, res) => {
  const limit = Math.min(Math.max(parseInt(req.query.limit, 10) || 200, 1), 500);
  const offset = Math.max(parseInt(req.query.offset, 10) || 0, 0);
  const estado = typeof req.query.estado === 'string' && req.query.estado !== '' ? req.query.estado : null;
  if (estado !== null && !ESTADOS_PEDIDO.includes(estado)) throw peticionInvalida('Estado no válido', 'ESTADO_INVALIDO');

  const result = await pool.query(
    `SELECT
       p.id AS pedido_id, p.estado, p.prioridad, p.zona_domicilio, p.numero_comensales,
       p.notas_especiales, p.hora_recepcion, p.hora_finalizacion,
       u_cliente.id AS cliente_id, u_cliente.nombre AS cliente_nombre,
       hs.id AS historial_id, hs.chef_id, u_chef.nombre AS chef_nombre,
       hs.resumen_platillos, hs.completado_en,
       COALESCE(SUM(dp.cantidad), 0)::int AS total_platillos,
       COALESCE(SUM(dp.cantidad * dp.precio_unitario), 0) AS total
     FROM public.pedidos p
     JOIN public.usuarios u_cliente ON u_cliente.id = p.usuario_id
     LEFT JOIN public.historial_servicios hs ON hs.pedido_id = p.id
     LEFT JOIN public.usuarios u_chef ON u_chef.id = hs.chef_id
     LEFT JOIN public.detalle_pedido dp ON dp.pedido_id = p.id
     WHERE ($1::text IS NULL OR p.estado = $1::text)
     GROUP BY p.id, u_cliente.id, hs.id, u_chef.id
     ORDER BY COALESCE(hs.completado_en, p.hora_recepcion) DESC
     LIMIT $2 OFFSET $3;`,
    [estado, limit, offset]
  );
  res.json(result.rows);

});

// ==========================================
// 3. GESTIÓN DE PLATILLOS Y RECETAS (WEB DEL CHEF)
//    Todo /chef/* exige sesión válida y rol Chef o Administrador.
// ==========================================
router.use('/chef', verificarToken, requerirRol(ROLES.CHEF, ROLES.ADMIN));

const precioValido = (v) => {
  const n = typeof v === 'string' ? Number(v.replace(',', '.')) : v;
  if (typeof n !== 'number' || !Number.isFinite(n) || n < 0 || n > 100000)
    throw peticionInvalida('El precio no es válido', 'PRECIO_INVALIDO');
  return Math.round(n * 100) / 100;
};

const urlOpcional = (v) => {
  if (v === undefined || v === null || v === '') return null;
  const s = texto(v, 'imagen_url', { max: 500 });
  let u;
  try {
    u = new URL(s);
  } catch {
    throw peticionInvalida('La URL de la imagen no es válida', 'URL_INVALIDA');
  }
  if (!['http:', 'https:'].includes(u.protocol))
    throw peticionInvalida('La URL de la imagen debe ser http o https', 'URL_INVALIDA');
  return s;
};

const leerPlatillo = (b) => ({
  nombre: texto(b.nombre, 'nombre', { min: 2, max: 120 }),
  descripcion:
    texto(b.descripcion, 'descripcion', { requerido: false, max: 500, multilinea: true }) || null,
  precio: precioValido(b.precio),
  categoriaId: entero(b.categoria_id, 'categoria_id'),
  disponible: b.disponible === undefined ? true : booleano(b.disponible, 'disponible'),
  imagenUrl: urlOpcional(b.imagen_url),
});

const leerReceta = (r) => {
  if (!r || typeof r !== 'object' || Array.isArray(r))
    throw peticionInvalida('La receta no es válida');
  return {
    ingredientes: texto(r.ingredientes, 'ingredientes', { min: 3, max: 4000, multilinea: true }),
    pasos: texto(r.pasos_elaboracion, 'pasos_elaboracion', { min: 3, max: 8000, multilinea: true }),
    minutos: entero(r.tiempo_estimado_min, 'tiempo_estimado_min', { min: 1, max: 1000 }),
  };
};

// Upsert sin depender de un UNIQUE en recetas.platillo_id.
const guardarReceta = async (client, platilloId, r) => {
  const upd = await client.query(
    `UPDATE public.recetas
        SET ingredientes = $2, pasos_elaboracion = $3, tiempo_estimado_min = $4
      WHERE platillo_id = $1`,
    [platilloId, r.ingredientes, r.pasos, r.minutos]
  );
  if (upd.rowCount === 0) {
    await client.query(
      `INSERT INTO public.recetas (platillo_id, ingredientes, pasos_elaboracion, tiempo_estimado_min)
       VALUES ($1, $2, $3, $4)`,
      [platilloId, r.ingredientes, r.pasos, r.minutos]
    );
  }
};

const categoriaActiva = async (client, id) => {
  const { rows } = await client.query(
    'SELECT 1 FROM public.categorias WHERE id = $1 AND activo = true',
    [id]
  );
  if (rows.length === 0)
    throw peticionInvalida('La categoría no existe o está inactiva', 'CATEGORIA_INVALIDA');
};

const conTransaccion = async (fn) => {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const out = await fn(client);
    await client.query('COMMIT');
    return out;
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    throw err;
  } finally {
    client.release();
  }
};

// Lista platillos con su receta. ?incluir_baja=true muestra también los dados de baja.
router.get('/chef/platillos', async (req, res) => {
  const incluirBaja = req.query.incluir_baja === 'true';
  const { rows } = await pool.query(
    `SELECT p.id, p.categoria_id, c.nombre AS categoria_nombre, p.nombre, p.descripcion,
            p.precio, p.disponible, p.imagen_url, p.eliminado_en,
            (r.id IS NOT NULL) AS tiene_receta,
            r.ingredientes, r.pasos_elaboracion, r.tiempo_estimado_min
       FROM public.platillos p
       LEFT JOIN public.categorias c ON c.id = p.categoria_id
       LEFT JOIN public.recetas r ON r.platillo_id = p.id
      WHERE ($1::boolean OR p.eliminado_en IS NULL)
      ORDER BY (p.eliminado_en IS NOT NULL), c.nombre, p.nombre`,
    [incluirBaja]
  );
  res.json(rows);
});

// Crear platillo (y, opcionalmente, su receta en la misma transacción).
router.post('/chef/platillos', async (req, res) => {
  const body = cuerpoComoObjeto(req);
  const p = leerPlatillo(body);
  const receta = body.receta == null ? null : leerReceta(body.receta);

  const platillo = await conTransaccion(async (client) => {
    await categoriaActiva(client, p.categoriaId);
    const { rows } = await client.query(
      `INSERT INTO public.platillos (categoria_id, nombre, descripcion, precio, disponible, imagen_url)
       VALUES ($1, $2, $3, $4, $5, $6)
       RETURNING *`,
      [p.categoriaId, p.nombre, p.descripcion, p.precio, p.disponible, p.imagenUrl]
    );
    if (receta) await guardarReceta(client, rows[0].id, receta);
    return rows[0];
  });

  logSeguridad('platillo_creado', req, { platilloId: platillo.id, conReceta: receta !== null });
  res.status(201).json({ message: 'Platillo creado', platillo });
});

// Editar platillo (y su receta si viene en el body).
router.put('/chef/platillos/:id', async (req, res) => {
  const id = idParametro(req.params.id);
  const body = cuerpoComoObjeto(req);
  const p = leerPlatillo(body);
  const receta = body.receta == null ? null : leerReceta(body.receta);

  const platillo = await conTransaccion(async (client) => {
    await categoriaActiva(client, p.categoriaId);
    const { rows } = await client.query(
      `UPDATE public.platillos
          SET categoria_id = $1, nombre = $2, descripcion = $3, precio = $4,
              disponible = $5, imagen_url = $6
        WHERE id = $7 AND eliminado_en IS NULL
        RETURNING *`,
      [p.categoriaId, p.nombre, p.descripcion, p.precio, p.disponible, p.imagenUrl, id]
    );
    if (rows.length === 0) throw noEncontrado('Platillo no encontrado', 'PLATILLO_NO_ENCONTRADO');
    if (receta) await guardarReceta(client, id, receta);
    return rows[0];
  });

  logSeguridad('platillo_editado', req, { platilloId: id });
  res.json({ message: 'Platillo actualizado', platillo });
});

// Dar de baja un platillo (no se borra: conserva el historial de pedidos).
router.delete('/chef/platillos/:id', async (req, res) => {
  const id = idParametro(req.params.id);
  const { rows } = await pool.query(
    `UPDATE public.platillos
        SET disponible = false, eliminado_en = CURRENT_TIMESTAMP
      WHERE id = $1 AND eliminado_en IS NULL
      RETURNING id`,
    [id]
  );
  if (rows.length === 0) throw noEncontrado('Platillo no encontrado', 'PLATILLO_NO_ENCONTRADO');
  logSeguridad('platillo_baja', req, { platilloId: id });
  res.json({ message: 'Platillo dado de baja' });
});

// Restaurar un platillo dado de baja (queda NO disponible hasta activarlo).
router.post('/chef/platillos/:id/restaurar', async (req, res) => {
  const id = idParametro(req.params.id);
  const { rows } = await pool.query(
    `UPDATE public.platillos SET eliminado_en = NULL
      WHERE id = $1 AND eliminado_en IS NOT NULL
      RETURNING *`,
    [id]
  );
  if (rows.length === 0) throw noEncontrado('Platillo no encontrado', 'PLATILLO_NO_ENCONTRADO');
  logSeguridad('platillo_restaurado', req, { platilloId: id });
  res.json({ message: 'Platillo restaurado', platillo: rows[0] });
});

// Crear o editar solo la receta de un platillo.
router.put('/chef/recetas/:platillo_id', async (req, res) => {
  const platilloId = idParametro(req.params.platillo_id, 'platillo_id');
  const receta = leerReceta(cuerpoComoObjeto(req));

  await conTransaccion(async (client) => {
    const { rows } = await client.query(
      'SELECT 1 FROM public.platillos WHERE id = $1 AND eliminado_en IS NULL',
      [platilloId]
    );
    if (rows.length === 0) throw noEncontrado('Platillo no encontrado', 'PLATILLO_NO_ENCONTRADO');
    await guardarReceta(client, platilloId, receta);
  });

  logSeguridad('receta_guardada', req, { platilloId });
  res.json({ message: 'Receta guardada' });
});

// Dar de baja la receta. Sin receta el platillo deja de poder pedirse.
router.delete('/chef/recetas/:platillo_id', async (req, res) => {
  const platilloId = idParametro(req.params.platillo_id, 'platillo_id');
  const result = await pool.query('DELETE FROM public.recetas WHERE platillo_id = $1', [platilloId]);
  if (result.rowCount === 0) throw noEncontrado('Receta no encontrada', 'RECETA_NO_ENCONTRADA');
  logSeguridad('receta_baja', req, { platilloId });
  res.json({ message: 'Receta dada de baja' });
});

export default router;