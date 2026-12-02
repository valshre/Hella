// middleware/errores.js  (ARCHIVO NUEVO)
// Respuestas de error uniformes. El cliente recibe un mensaje útil pero NUNCA
// stack traces, SQL, nombres de tablas, rutas de archivos ni versiones.
import { randomUUID } from 'node:crypto';
import { logError, logSeguridad } from '../utils/logger.js';

export class AppError extends Error {
  constructor(estado, mensaje, codigo = 'ERROR') {
    super(mensaje);
    this.name = 'AppError';
    this.estado = estado;
    this.codigo = codigo;
    this.esOperacional = true; // mensaje seguro para mostrar al usuario
  }
}

export const peticionInvalida = (m, c = 'VALIDACION') => new AppError(400, m, c);
export const noAutenticado = (m = 'Debes iniciar sesión para continuar', c = 'NO_AUTENTICADO') => new AppError(401, m, c);
export const prohibido = (m = 'No tienes permisos para realizar esta acción', c = 'SIN_PERMISO') => new AppError(403, m, c);
export const noEncontrado = (m = 'Recurso no encontrado', c = 'NO_ENCONTRADO') => new AppError(404, m, c);

// Formato único. Se mantienen las claves "error" (usada por el front) y "message".
export const enviarError = (res, estado, mensaje, codigo, extra = {}) =>
  res.status(estado).json({
    success: false,
    error: mensaje,
    message: mensaje,
    codigo,
    idSolicitud: res.req?.id,
    ...extra,
  });

// Asigna un ID a cada petición (sirve para que soporte localice el error en los logs).
export const asignarIdSolicitud = (req, res, next) => {
  req.id = randomUUID();
  res.setHeader('X-Request-Id', req.id);
  next();
};

export const rutaNoEncontrada = (req, res) =>
  enviarError(res, 404, 'La ruta solicitada no existe', 'RUTA_NO_ENCONTRADA');

// Traduce errores conocidos (parser JSON, CORS, PostgreSQL) a mensajes seguros.
const traducir = (err) => {
  if (err instanceof AppError) return { estado: err.estado, mensaje: err.message, codigo: err.codigo };

  if (err?.type === 'entity.parse.failed')
    return { estado: 400, mensaje: 'El cuerpo de la petición no es un JSON válido', codigo: 'JSON_INVALIDO' };
  if (err?.type === 'entity.too.large')
    return { estado: 413, mensaje: 'La petición es demasiado grande', codigo: 'PAYLOAD_GRANDE' };
  if (err?.type === 'encoding.unsupported' || err?.type === 'charset.unsupported')
    return { estado: 415, mensaje: 'Codificación no soportada', codigo: 'CODIFICACION_NO_SOPORTADA' };
  if (err?.codigo === 'CORS')
    return { estado: 403, mensaje: 'Origen no permitido', codigo: 'ORIGEN_NO_PERMITIDO' };

  // Errores PostgreSQL conocidos (el detalle real solo va a los logs)
  switch (err?.code) {
    case '23505':
      return { estado: 409, mensaje: 'El registro ya existe', codigo: 'DUPLICADO' };
    case '23503':
      return { estado: 400, mensaje: 'Una de las referencias indicadas no existe', codigo: 'REFERENCIA_INVALIDA' };
    case '22P02':
    case '22003':
    case '23502':
    case '23514':
      return { estado: 400, mensaje: 'Algún dato enviado no es válido', codigo: 'DATO_INVALIDO' };
    case '57014':
      return { estado: 503, mensaje: 'La operación tardó demasiado. Intenta de nuevo', codigo: 'TIEMPO_AGOTADO' };
    case '53300':
    case 'ECONNREFUSED':
    case 'ETIMEDOUT':
    case 'ENOTFOUND':
      return { estado: 503, mensaje: 'Servicio temporalmente no disponible. Intenta más tarde', codigo: 'SERVICIO_NO_DISPONIBLE' };
    default:
      return { estado: 500, mensaje: 'Ocurrió un error en el servidor. Intenta de nuevo más tarde', codigo: 'ERROR_INTERNO' };
  }
};

// Manejador global (debe ir al final). Firma de 4 argumentos obligatoria.
// eslint-disable-next-line no-unused-vars
export const manejadorErrores = (err, req, res, next) => {
  const { estado, mensaje, codigo } = traducir(err);

  if (err?.codigo === 'CORS') logSeguridad('cors_rechazado', req, { origen: req.headers.origin });
  else if (estado >= 500 || !(err instanceof AppError)) logError('error_solicitud', err, req);

  if (res.headersSent) return res.destroy(); // no se puede responder; cerramos el socket
  return enviarError(res, estado, mensaje, codigo);
};
