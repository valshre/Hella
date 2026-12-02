// config/env.js  (ARCHIVO NUEVO)
// Carga y valida variables de entorno. Si falta algo crítico, el servidor NO arranca.
import dotenv from 'dotenv';

dotenv.config({ quiet: true });

const esProduccion = process.env.NODE_ENV === 'production';
const esTest = process.env.NODE_ENV === 'test' || !!process.env.JEST_WORKER_ID;

const lista = (valor, defecto = '') =>
  String(valor ?? defecto)
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);

const entero = (valor, defecto) => {
  const n = Number.parseInt(valor, 10);
  return Number.isInteger(n) && n > 0 ? n : defecto;
};

// ---- JWT_SECRET: obligatorio, largo y sin valores conocidos/filtrados ----
const SECRETOS_PROHIBIDOS = new Set(['clave_secreta_hella_2026', 'secret', 'changeme', 'cambiar']);
let jwtSecret = process.env.JWT_SECRET;

if (!jwtSecret && esTest) jwtSecret = 'secreto-solo-para-pruebas-automatizadas-0123456789';

if (!jwtSecret || jwtSecret.length < 32 || SECRETOS_PROHIBIDOS.has(jwtSecret)) {
  // Mensaje genérico en consola; nunca se imprime el valor del secreto.
  console.error(
    '[CONFIG] JWT_SECRET ausente, débil (<32 caracteres) o conocido. ' +
      'Genera uno con: node -e "console.log(require(\'crypto\').randomBytes(48).toString(\'hex\'))"'
  );
  process.exit(1);
}

const config = Object.freeze({
  esProduccion,
  esTest,
  puerto: entero(process.env.PORT, 3001),

  jwt: Object.freeze({
    secret: jwtSecret,
    expiraEn: process.env.JWT_EXPIRES_IN || '2h',
    algoritmo: 'HS256',
    emisor: 'hella-api',
    audiencia: 'hella-app',
  }),

  cors: Object.freeze({
    origenes: lista(process.env.CORS_ORIGINS, 'https://hella-cyan.vercel.app'),
    // localhost solo fuera de producción (o si se activa explícitamente)
    permitirLocalhost: process.env.ALLOW_LOCALHOST
      ? process.env.ALLOW_LOCALHOST === 'true'
      : !esProduccion,
  }),

  db: Object.freeze({
    user: process.env.DB_USER,
    host: process.env.DB_HOST,
    database: process.env.DB_NAME,
    password: process.env.DB_PASSWORD,
    port: entero(process.env.DB_PORT, 5432),
    ssl: process.env.DB_SSL !== 'false',
    // Verificación del certificado TLS activada por defecto. Solo desactívala
    // (DB_SSL_REJECT_UNAUTHORIZED=false) si tu proveedor lo exige y entiendes el riesgo.
    sslRechazarNoAutorizado: process.env.DB_SSL_REJECT_UNAUTHORIZED !== 'false',
    sslCa: process.env.DB_SSL_CA || undefined,
  }),

  elastic: Object.freeze({
    node: process.env.ELASTIC_NODE,
    apiKey: process.env.ELASTIC_API_KEY,
    indice: process.env.ELASTIC_INDEX || 'hella-todo-sitio',
  }),

  correo: Object.freeze({
    apiKey: process.env.RESEND_API_KEY,
    de: process.env.CONTACT_FROM || 'HELLA <onboarding@resend.dev>',
    para: lista(process.env.CONTACT_TO, 'valecorts6@gmail.com'),
  }),

  // Roles que cualquiera puede elegir al registrarse en /api/register.
  rolesRegistroPublico: lista(process.env.PUBLIC_REGISTER_ROLES, 'Usuario'),
});

// En producción exigimos las credenciales de BD.
if (esProduccion) {
  const faltan = ['DB_USER', 'DB_HOST', 'DB_NAME', 'DB_PASSWORD'].filter((k) => !process.env[k]);
  if (faltan.length) {
    console.error(`[CONFIG] Faltan variables de entorno: ${faltan.join(', ')}`);
    process.exit(1);
  }
}

export default config;
