// middleware/auth.js  (ARCHIVO NUEVO)
// Autenticación y autorización centralizadas (A01 Broken Access Control, A07 Auth failures).
import jwt from 'jsonwebtoken';
import pool from '../config/db.js';
import config from '../config/env.js';
import { noAutenticado, prohibido } from './errores.js';
import { logSeguridad } from '../utils/logger.js';

export const ROLES = Object.freeze({ ADMIN: 'Administrador', CHEF: 'Chef', USUARIO: 'Usuario' });

export const firmarToken = (usuario) =>
  jwt.sign({ id: usuario.id, rol: usuario.rol }, config.jwt.secret, {
    algorithm: config.jwt.algoritmo,
    expiresIn: config.jwt.expiraEn,
    issuer: config.jwt.emisor,
    audience: config.jwt.audiencia,
  });

const extraerToken = (req) => {
  const h = req.headers.authorization;
  if (typeof h !== 'string') return null;
  const [esquema, token, ...resto] = h.trim().split(/\s+/);
  if (!/^Bearer$/i.test(esquema) || !token || resto.length) return null;
  return token;
};

// Verifica firma/expiración Y vuelve a consultar la BD: así una cuenta suspendida
// o un rol cambiado surten efecto de inmediato (no hay que esperar a que expire el token).
const resolverUsuario = async (req, token) => {
  let payload;
  try {
    payload = jwt.verify(token, config.jwt.secret, {
      algorithms: [config.jwt.algoritmo], // evita ataques "alg: none" / confusión de algoritmo
      issuer: config.jwt.emisor,
      audience: config.jwt.audiencia,
    });
  } catch (err) {
    logSeguridad('token_invalido', req, { motivo: err.name });
    const expirado = err.name === 'TokenExpiredError';
    throw noAutenticado(
      expirado ? 'Tu sesión ha expirado. Vuelve a iniciar sesión.' : 'La sesión no es válida o ha expirado',
      expirado ? 'TOKEN_EXPIRADO' : 'TOKEN_INVALIDO'
    );
  }

  const id = Number(payload.id);
  if (!Number.isInteger(id) || id < 1) throw noAutenticado('La sesión no es válida o ha expirado', 'TOKEN_INVALIDO');

  const { rows } = await pool.query(
    `SELECT u.id, u.nombre, u.email, u.deshabilitado_en, r.nombre AS rol
       FROM usuarios u
       LEFT JOIN usuario_rol ur ON ur.usuario_id = u.id
       LEFT JOIN roles r ON r.id = ur.rol_id
      WHERE u.id = $1`,
    [id]
  );

  if (rows.length === 0) throw noAutenticado('La sesión no es válida o ha expirado', 'TOKEN_INVALIDO');
  if (rows[0].deshabilitado_en !== null) {
    logSeguridad('cuenta_suspendida_con_token', req, { usuarioId: id });
    throw prohibido('Tu cuenta está suspendida. Contacta a un administrador.', 'CUENTA_SUSPENDIDA');
  }

  const roles = rows.map((r) => r.rol).filter(Boolean);
  return { id: rows[0].id, nombre: rows[0].nombre, email: rows[0].email, rol: roles[0] ?? null, roles };
};

// Exige sesión válida.
export const verificarToken = async (req, res, next) => {
  const token = extraerToken(req);
  if (!token) return next(noAutenticado('Debes iniciar sesión para continuar'));
  try {
    req.usuario = await resolverUsuario(req, token);
    return next();
  } catch (err) {
    return next(err);
  }
};

// Sesión opcional: sin cabecera continúa anónimo; con cabecera inválida responde 401.
export const verificarTokenOpcional = async (req, res, next) => {
  if (req.headers.authorization === undefined) return next();
  return verificarToken(req, res, next);
};

// Exige uno de los roles indicados (usar SIEMPRE después de verificarToken).
export const requerirRol =
  (...permitidos) =>
  (req, res, next) => {
    const tiene = req.usuario?.roles?.some((r) => permitidos.includes(r));
    if (!tiene) {
      logSeguridad('acceso_denegado_rol', req, { requeridos: permitidos, roles: req.usuario?.roles });
      return next(prohibido());
    }
    return next();
  };
