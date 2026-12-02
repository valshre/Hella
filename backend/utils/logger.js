// utils/logger.js  (ARCHIVO NUEVO)
// Log estructurado SOLO para el servidor. Nunca se envía al cliente.
// No registra contraseñas, tokens ni cuerpos de petición.
const escribir = (nivel, evento, datos = {}) => {
  const linea = JSON.stringify({ t: new Date().toISOString(), nivel, evento, ...datos });
  (nivel === 'error' ? console.error : console.log)(linea);
};

export const logInfo = (evento, datos) => escribir('info', evento, datos);
export const logAviso = (evento, datos) => escribir('aviso', evento, datos);

export const logError = (evento, err, req) =>
  escribir('error', evento, {
    idSolicitud: req?.id,
    metodo: req?.method,
    ruta: req?.originalUrl?.split('?')[0],
    ip: req?.ip,
    usuarioId: req?.usuario?.id,
    nombreError: err?.name,
    mensaje: err?.message,
    codigoDb: err?.code,
    stack: err?.stack,
  });

// Eventos de seguridad (A09): login fallido, acceso denegado, rate-limit, etc.
export const logSeguridad = (evento, req, extra = {}) =>
  escribir('seguridad', evento, {
    idSolicitud: req?.id,
    metodo: req?.method,
    ruta: req?.originalUrl?.split('?')[0],
    ip: req?.ip,
    usuarioId: req?.usuario?.id,
    ...extra,
  });
