// server.js  (ARCHIVO EDITADO - mismas rutas y respuestas; se añade seguridad)
import express from 'express';
import { Resend } from 'resend';
import { Client } from '@elastic/elasticsearch';

import config from './config/env.js';
import pool from './config/db.js';
import authRoutes from './authRoutes.js';
import routes from './routes.js';
import { verificarToken, verificarTokenOpcional, requerirRol, ROLES } from './middleware/auth.js';
import {
  cabecerasSeguras, corsEstricto, sinCache, cuerpoSeguro,
  limiteGlobal, limiteContacto, limiteBusqueda,
} from './middleware/seguridad.js';
import {
  AppError, asignarIdSolicitud, rutaNoEncontrada, manejadorErrores,
  peticionInvalida, noEncontrado, enviarError,
} from './middleware/errores.js';
import { cuerpoComoObjeto, texto, correo, idParametro, escaparHtml, unaLinea } from './utils/validar.js';
import { logError, logInfo, logSeguridad } from './utils/logger.js';

const app = express();

// ==========================
// SEGURIDAD BASE
// ==========================
app.disable('x-powered-by');
app.set('trust proxy', 1); // Render/Vercel/Nginx: necesario para que el rate-limit use la IP real
app.use(asignarIdSolicitud);
app.use(cabecerasSeguras);
app.use(corsEstricto);
app.use(limiteGlobal);
app.use(express.json({ limit: '100kb' })); // evita cuerpos gigantes (DoS)
app.use(cuerpoSeguro);
app.use(['/api', '/sdk'], sinCache);

// ==========================
// RUTAS DE AUTENTICACIÓN Y SDK
// ==========================
app.use('/api', authRoutes);
app.use('/sdk', routes);

// ==========================
// RESEND / ELASTICSEARCH (creación perezosa: si falta config no se cae el servidor)
// ==========================
let resend;
const obtenerResend = () => {
  if (!config.correo.apiKey) throw new AppError(503, 'El servicio de correo no está disponible por el momento', 'CORREO_NO_DISPONIBLE');
  resend ??= new Resend(config.correo.apiKey);
  return resend;
};

let elastic;
const obtenerElastic = () => {
  if (!config.elastic.node || !config.elastic.apiKey)
    throw new AppError(503, 'El buscador no está disponible por el momento', 'BUSCADOR_NO_DISPONIBLE');
  elastic ??= new Client({
    node: config.elastic.node,
    auth: { apiKey: config.elastic.apiKey },
    requestTimeout: 8000,
    maxRetries: 1,
  });
  return elastic;
};

// ==========================
// RUTA CONTACTO
// ==========================
app.post('/api/contacto', limiteContacto, verificarTokenOpcional, async (req, res) => {
  const body = cuerpoComoObjeto(req);
  let nombre;
  let email;

  if (req.usuario) {
    // Con sesión válida se usan los datos REALES de la BD, ignorando al frontend
    nombre = req.usuario.nombre;
    email = req.usuario.email;
  } else {
    nombre = texto(body.nombre, 'nombre', { min: 2, max: 100 });
    email = correo(body.correo, 'correo');
  }
  const asunto = texto(body.asunto, 'asunto', { max: 60 });
  const mensaje = texto(body.mensaje, 'mensaje', { min: 5, max: 5000, multilinea: true });
  const fecha = texto(body.fecha === undefined || body.fecha === null ? undefined : String(body.fecha), 'fecha', { requerido: false, max: 40 });
  const invitados = texto(
    body.invitados === undefined || body.invitados === null ? undefined : String(body.invitados),
    'invitados', { requerido: false, max: 10 }
  );

  // A03: todo dato del usuario se escapa antes de entrar al HTML del correo
  const e = escaparHtml;
  const html = `
    <div style="font-family: 'Helvetica Neue', Helvetica, Arial, sans-serif; max-width: 600px; margin: 0 auto; border: 1px solid #e5e7eb; border-radius: 12px; overflow: hidden; box-shadow: 0 4px 6px rgba(0, 0, 0, 0.05);">
      <div style="background-color: #E60000; padding: 25px; text-align: center;">
        <h1 style="color: #ffffff; margin: 0; font-size: 24px; letter-spacing: 1px; text-transform: uppercase;">Nueva ${e(asunto)}</h1>
      </div>
      <div style="padding: 30px; background-color: #ffffff;">
        <h3 style="color: #E60000; border-bottom: 2px solid #f3f4f6; padding-bottom: 8px; font-size: 18px;">👤 Datos del Cliente</h3>
        <p style="color: #374151; font-size: 15px; margin: 8px 0;"><strong>Nombre:</strong> ${e(nombre)}</p>
        <p style="color: #374151; font-size: 15px; margin: 8px 0;"><strong>Correo:</strong> ${e(email)}</p>
        ${asunto === 'Reservacion' ? `
          <h3 style="color: #E60000; border-bottom: 2px solid #f3f4f6; padding-bottom: 8px; font-size: 18px; margin-top: 25px;">📅 Detalles del Evento</h3>
          <p style="color: #374151; font-size: 15px; margin: 8px 0;"><strong>Fecha:</strong> ${e(fecha || 'No especificada')}</p>
          <p style="color: #374151; font-size: 15px; margin: 8px 0;"><strong>Nº de Invitados:</strong> ${e(invitados || 'No especificados')}</p>
        ` : ''}
        <h3 style="color: #E60000; border-bottom: 2px solid #f3f4f6; padding-bottom: 8px; font-size: 18px; margin-top: 25px;">📝 Mensaje / Detalles</h3>
        <div style="background-color: #f9fafb; border-left: 4px solid #E60000; padding: 15px; border-radius: 0 8px 8px 0; margin-top: 15px;">
          <p style="color: #4b5563; font-size: 15px; line-height: 1.6; margin: 0; white-space: pre-wrap;">${e(mensaje)}</p>
        </div>
      </div>
      <div style="background-color: #f3f4f6; padding: 15px; text-align: center;">
        <p style="color: #6b7280; font-size: 12px; margin: 0;">Este mensaje fue enviado automáticamente desde el formulario web de <strong>HELLA</strong>.</p>
      </div>
    </div>`;

  const { error } = await obtenerResend().emails.send({
    from: config.correo.de,
    to: config.correo.para,
    subject: unaLinea(`Nueva solicitud de ${asunto} - ${nombre}`).slice(0, 200),
    html,
  });

  if (error) {
    logError('resend_error', new Error(error.message || 'Error de Resend'), req);
    throw new AppError(502, 'No pudimos enviar tu mensaje. Intenta de nuevo más tarde.', 'CORREO_FALLIDO');
  }

  // Ya no se devuelve la respuesta cruda del proveedor (filtraba IDs internos).
  return res.status(200).json({ success: true, mensaje: 'Solicitud enviada correctamente.' });
});

// ==========================
// RUTA BUSCADOR
// ==========================
app.get('/api/buscar', limiteBusqueda, async (req, res) => {
  const { q } = req.query;
  if (typeof q !== 'string' || !q.trim()) throw peticionInvalida('Debes escribir algo para buscar');
  if (q.length > 100) throw peticionInvalida('La búsqueda es demasiado larga');

  // A03: se eliminan operadores de Lucene (: ( ) [ ] " \ ~ ^ * ? / AND OR ...). Solo letras y números.
  const palabras = (q.normalize('NFKC').match(/[\p{L}\p{N}]+/gu) || [])
    .filter((p) => !['AND', 'OR', 'NOT', 'TO'].includes(p))
    .slice(0, 5)
    .map((p) => p.slice(0, 30));
  if (palabras.length === 0) throw peticionInvalida('Debes escribir algo para buscar');

  const busquedaComodines = palabras.map((p) => `*${p}*`).join(' AND ');

  const result = await obtenerElastic().search({
    index: config.elastic.indice,
    size: 20,
    _source: ['titulo', 'descripcion', 'ruta'],
    query: {
      query_string: {
        query: busquedaComodines,
        fields: ['titulo^3', 'descripcion^2', 'contenido'],
        allow_leading_wildcard: true,
      },
    },
  });

  return res.json(
    result.hits.hits.map((hit) => ({
      id: hit._id,
      titulo: hit._source.titulo,
      descripcion: hit._source.descripcion,
      ruta: hit._source.ruta,
    }))
  );
});

// ==========================
// RUTAS ADMIN (sesión válida + rol Administrador, verificado contra la BD)
// ==========================
const soloAdmin = [verificarToken, requerirRol(ROLES.ADMIN)];

app.get('/api/admin/usuarios', ...soloAdmin, async (req, res) => {
  const resultado = await pool.query(`
    SELECT u.id, u.nombre, u.email, u.deshabilitado_en, r.nombre AS rol
    FROM usuarios u
    JOIN usuario_rol ur ON u.id = ur.usuario_id
    JOIN roles r ON ur.rol_id = r.id
    ORDER BY u.id ASC;
  `);
  res.status(200).json(resultado.rows);
});

app.put('/api/admin/usuarios/:id/toggle', ...soloAdmin, async (req, res) => {
  const usuarioId = idParametro(req.params.id);

  // Evita que el admin se bloquee a sí mismo y deje el sistema sin administradores
  if (usuarioId === req.usuario.id)
    throw new AppError(400, 'No puedes inhabilitar tu propia cuenta.', 'AUTO_INHABILITACION');

  // Un solo UPDATE atómico (sin condición de carrera entre leer y escribir)
  const r = await pool.query(
    `UPDATE usuarios
        SET deshabilitado_en = CASE WHEN deshabilitado_en IS NULL THEN CURRENT_TIMESTAMP ELSE NULL END
      WHERE id = $1
      RETURNING deshabilitado_en`,
    [usuarioId]
  );
  if (r.rows.length === 0) throw noEncontrado('Usuario no encontrado', 'USUARIO_NO_ENCONTRADO');

  logSeguridad('admin_toggle_usuario', req, { objetivoId: usuarioId, deshabilitado: r.rows[0].deshabilitado_en !== null });
  res.status(200).json({ mensaje: 'Estado del usuario actualizado correctamente.' });
});

app.get('/api/admin/stats', ...soloAdmin, async (req, res) => {
  const r = await pool.query(`
    SELECT r.nombre AS rol, COUNT(u.id) AS cantidad
    FROM roles r
    LEFT JOIN usuario_rol ur ON r.id = ur.rol_id
    LEFT JOIN usuarios u ON ur.usuario_id = u.id
    GROUP BY r.nombre;
  `);
  res.status(200).json({
    usuarios: r.rows.map((row) => ({ rol: row.rol, cantidad: parseInt(row.cantidad, 10) })),
  });
});

// ==========================
// RUTA TEST (health check)
// ==========================
app.get('/', (req, res) => {
  res.send('Backend funcionando correctamente');
});

// ==========================
// 404 Y MANEJO GLOBAL DE ERRORES (siempre al final)
// ==========================
app.use(rutaNoEncontrada);
app.use(manejadorErrores);

export default app;

// ==========================
// INICIAR SERVIDOR
// ==========================
if (!config.esTest) {
  const server = app.listen(config.puerto, () => {
    logInfo('servidor_iniciado', { puerto: config.puerto });
  });

  // Timeouts contra conexiones lentas (Slowloris)
  server.headersTimeout = 20000;
  server.requestTimeout = 30000;
  server.keepAliveTimeout = 5000;

  server.on('error', (err) => logError('servidor_error', err));

  const apagar = (motivo, codigo) => {
    logInfo('apagando', { motivo });
    server.close(() => pool.end().finally(() => process.exit(codigo)));
    setTimeout(() => process.exit(codigo), 10000).unref();
  };

  process.on('SIGTERM', () => apagar('SIGTERM', 0));
  process.on('SIGINT', () => apagar('SIGINT', 0));
  // Tras una excepción no capturada el estado del proceso es incierto: se reinicia limpiamente.
  process.on('uncaughtException', (err) => { logError('uncaughtException', err); apagar('uncaughtException', 1); });
  process.on('unhandledRejection', (reason) => {
    logError('unhandledRejection', reason instanceof Error ? reason : new Error(String(reason)));
  });
}
