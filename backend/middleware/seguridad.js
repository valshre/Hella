// middleware/seguridad.js  (ARCHIVO NUEVO)
// Cabeceras seguras, CORS estricto, límites de peticiones y utilidades (A05, A04, A07).
import helmet from 'helmet';
import cors from 'cors';
import rateLimit, { ipKeyGenerator } from 'express-rate-limit';
import config from '../config/env.js';
import { enviarError } from './errores.js';
import { logSeguridad } from '../utils/logger.js';

export const cabecerasSeguras = helmet({
  contentSecurityPolicy: { directives: { defaultSrc: ["'none'"], frameAncestors: ["'none'"] } },
  crossOriginResourcePolicy: { policy: 'cross-origin' }, // el front está en otro dominio
  hsts: { maxAge: 63072000, includeSubDomains: true, preload: true },
  referrerPolicy: { policy: 'no-referrer' },
});

// Las respuestas de la API contienen datos personales: que no se guarden en caché.
export const sinCache = (req, res, next) => {
  res.setHeader('Cache-Control', 'no-store');
  res.setHeader('Pragma', 'no-cache');
  next();
};

const regexLocalhost = /^http:\/\/(localhost|127\.0\.0\.1):\d+$/;

export const corsEstricto = cors({
  origin: (origin, callback) => {
    if (!origin) return callback(null, true); // Postman, apps nativas, health checks
    const permitido =
      config.cors.origenes.includes(origin) || (config.cors.permitirLocalhost && regexLocalhost.test(origin));
    if (permitido) return callback(null, true);
    const err = new Error('Origen no permitido');
    err.codigo = 'CORS';
    return callback(err);
  },
  methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
  allowedHeaders: ['Content-Type', 'Authorization'],
  credentials: true,
  maxAge: 600,
});

// Garantiza que req.body exista (Express 5 lo deja undefined sin cuerpo).
export const cuerpoSeguro = (req, res, next) => {
  if (req.body === undefined || req.body === null) req.body = {};
  next();
};

// Fábrica de limitadores. Responde con el mismo formato de error de la API.
const crearLimitador = ({ ventanaMin, max, mensaje, clave, omitirExitosas = false }) =>
  rateLimit({
    windowMs: ventanaMin * 60 * 1000,
    limit: max,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    skipSuccessfulRequests: omitirExitosas,
    keyGenerator: clave ?? ((req) => ipKeyGenerator(req.ip)),
    skip: () => config.esTest,
    handler: (req, res) => {
      logSeguridad('rate_limit', req);
      enviarError(res, 429, mensaje, 'LIMITE_PETICIONES');
    },
  });

export const limiteGlobal = crearLimitador({
  ventanaMin: 15, max: 600, mensaje: 'Demasiadas peticiones. Espera unos minutos e intenta de nuevo.',
});

// Fuerza bruta de login: por IP y, además, por correo (evita ataques distribuidos a una cuenta).
export const limiteLoginIp = crearLimitador({
  ventanaMin: 15, max: 20, omitirExitosas: true,
  mensaje: 'Demasiados intentos de inicio de sesión. Intenta de nuevo en 15 minutos.',
});
export const limiteLoginCorreo = crearLimitador({
  ventanaMin: 15, max: 8, omitirExitosas: true,
  mensaje: 'Demasiados intentos para esta cuenta. Intenta de nuevo en 15 minutos.',
  clave: (req) => `login:${String(req.body?.email ?? '').toLowerCase().slice(0, 150)}`,
});

export const limiteRegistro = crearLimitador({
  ventanaMin: 60, max: 10, mensaje: 'Demasiados registros desde esta red. Intenta más tarde.',
});
export const limiteContacto = crearLimitador({
  ventanaMin: 15, max: 5, mensaje: 'Has enviado demasiados mensajes. Intenta de nuevo en unos minutos.',
});
export const limiteBusqueda = crearLimitador({
  ventanaMin: 1, max: 60, mensaje: 'Demasiadas búsquedas. Espera un momento.',
});
