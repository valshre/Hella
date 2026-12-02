// authRoutes.js  (ARCHIVO EDITADO - mismas rutas: POST /register y POST /login, montadas en /api)
import express from 'express';
import bcrypt from 'bcrypt';
import { randomBytes } from 'node:crypto';
import pool from './config/db.js';
import config from './config/env.js';
import { firmarToken, verificarTokenOpcional, ROLES } from './middleware/auth.js';
import { limiteLoginIp, limiteLoginCorreo, limiteRegistro } from './middleware/seguridad.js';
import { AppError, peticionInvalida, prohibido } from './middleware/errores.js';
import { cuerpoComoObjeto, texto, correo, contrasena, contrasenaLogin } from './utils/validar.js';
import { logSeguridad } from './utils/logger.js';

const router = express.Router();

const COSTO_BCRYPT = 12;
const MSG_CREDENCIALES = 'El correo o la contraseña son incorrectos.';

// Hash "señuelo": si el correo no existe igualmente gastamos el mismo tiempo de bcrypt,
// para que no se pueda adivinar qué correos están registrados midiendo la respuesta.
let hashSenuelo;
const obtenerHashSenuelo = async () => {
  hashSenuelo ??= await bcrypt.hash(randomBytes(16).toString('hex'), 10);
  return hashSenuelo;
};

// ---------------------------------------------------------------------------
// POST /api/register
// ---------------------------------------------------------------------------
router.post('/register', limiteRegistro, verificarTokenOpcional, async (req, res) => {
  const body = cuerpoComoObjeto(req);

  const nombre = texto(body.nombre, 'nombre', { min: 2, max: 100 });
  const email = correo(body.email, 'email');
  const password = contrasena(body.password, { email });
  const rolSolicitado = texto(body.rol ?? ROLES.USUARIO, 'rol', { max: 50 });

  // A01: el cliente NO puede autoasignarse Administrador/Chef. Solo un Administrador
  // autenticado puede crear cuentas con roles privilegiados.
  const esAdmin = req.usuario?.roles?.includes(ROLES.ADMIN) === true;
  if (!config.rolesRegistroPublico.includes(rolSolicitado) && !esAdmin) {
    logSeguridad('registro_rol_no_permitido', req, { rolSolicitado });
    throw prohibido('No tienes permiso para registrar una cuenta con ese rol.', 'ROL_NO_PERMITIDO');
  }

  const client = await pool.connect();
  try {
    await client.query('BEGIN');

    const existente = await client.query('SELECT 1 FROM usuarios WHERE email = $1', [email]);
    if (existente.rows.length > 0) {
      await client.query('ROLLBACK');
      throw peticionInvalida('Este correo ya está registrado.', 'CORREO_DUPLICADO');
    }

    const rolQuery = await client.query('SELECT id FROM roles WHERE nombre = $1', [rolSolicitado]);
    if (rolQuery.rows.length === 0) {
      await client.query('ROLLBACK');
      throw peticionInvalida('El rol seleccionado no es válido.', 'ROL_INVALIDO');
    }

    const hashedPassword = await bcrypt.hash(password, COSTO_BCRYPT);

    const nuevo = await client.query(
      'INSERT INTO usuarios (nombre, email, password) VALUES ($1, $2, $3) RETURNING id',
      [nombre, email, hashedPassword]
    );
    await client.query('INSERT INTO usuario_rol (usuario_id, rol_id) VALUES ($1, $2)', [
      nuevo.rows[0].id,
      rolQuery.rows[0].id,
    ]);

    await client.query('COMMIT');
    logSeguridad('registro_exitoso', req, { nuevoUsuarioId: nuevo.rows[0].id, rol: rolSolicitado });
    return res.status(201).json({ mensaje: 'Usuario registrado con éxito.' });
  } catch (err) {
    if (!(err instanceof AppError)) await client.query('ROLLBACK').catch(() => {});
    // Carrera: dos registros simultáneos con el mismo correo
    if (err?.code === '23505') throw peticionInvalida('Este correo ya está registrado.', 'CORREO_DUPLICADO');
    throw err;
  } finally {
    client.release();
  }
});

// ---------------------------------------------------------------------------
// POST /api/login
// ---------------------------------------------------------------------------
router.post('/login', limiteLoginIp, limiteLoginCorreo, async (req, res) => {
  const body = cuerpoComoObjeto(req);

  if (typeof body.email !== 'string' || body.email.length > 150)
    throw new AppError(401, MSG_CREDENCIALES, 'CREDENCIALES_INVALIDAS');
  const email = body.email.trim();
  const password = contrasenaLogin(body.password);

  const { rows } = await pool.query(
    `SELECT u.id, u.password, u.nombre, u.email, r.nombre AS rol, u.deshabilitado_en
       FROM usuarios u
       JOIN usuario_rol ur ON u.id = ur.usuario_id
       JOIN roles r ON ur.rol_id = r.id
      WHERE u.email = $1`,
    [email]
  );
  const usuario = rows[0];

  // Siempre ejecutamos bcrypt.compare (con señuelo si no existe) -> tiempo constante.
  const hash = usuario?.password ?? (await obtenerHashSenuelo());
  const passwordValida = await bcrypt.compare(password, hash);

  if (!usuario || !passwordValida) {
    logSeguridad('login_fallido', req);
    throw new AppError(401, MSG_CREDENCIALES, 'CREDENCIALES_INVALIDAS');
  }

  // La suspensión solo se informa a quien demostró conocer la contraseña
  // (antes se revelaba sin autenticar, permitiendo enumerar cuentas).
  if (usuario.deshabilitado_en !== null) {
    logSeguridad('login_cuenta_suspendida', req, { usuarioId: usuario.id });
    throw new AppError(403, 'Tu cuenta ha sido suspendida. Contacta a un administrador.', 'CUENTA_SUSPENDIDA');
  }

  const token = firmarToken({ id: usuario.id, rol: usuario.rol });
  logSeguridad('login_exitoso', req, { usuarioId: usuario.id });

  return res.status(200).json({
    mensaje: 'Inicio de sesión exitoso',
    token,
    rol: usuario.rol,
    nombre: usuario.nombre,
    email: usuario.email,
  });
});

export default router;
