// utils/validar.js  (ARCHIVO NUEVO)
// Validación y saneamiento de entradas (A03 Inyección / A04 Diseño inseguro).
import { peticionInvalida } from '../middleware/errores.js';

const CONTROL = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g; // conserva \t \n \r
const EMAIL_RE = /^[^\s@<>()[\]\\,;:"]+@[^\s@<>()[\]\\,;:"]+\.[^\s@<>()[\]\\,;:"]{2,}$/;
const INT_MAX = 2147483647;

export const escaparHtml = (valor) =>
  String(valor ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');

// Elimina saltos de línea (previene inyección de cabeceras en asuntos de correo)
export const unaLinea = (valor) => String(valor ?? '').replace(/[\r\n]+/g, ' ').replace(CONTROL, '').trim();

export const cuerpoComoObjeto = (req) => {
  const b = req.body;
  return b && typeof b === 'object' && !Array.isArray(b) ? b : {};
};

export const texto = (valor, campo, { min = 1, max = 255, requerido = true, multilinea = false } = {}) => {
  if (valor === undefined || valor === null || valor === '') {
    if (requerido) throw peticionInvalida(`El campo "${campo}" es obligatorio`);
    return null;
  }
  if (typeof valor !== 'string') throw peticionInvalida(`El campo "${campo}" debe ser texto`);
  const limpio = (multilinea ? valor.replace(CONTROL, '') : unaLinea(valor)).trim();
  if (limpio.length < min) {
    if (!requerido && limpio.length === 0) return null;
    throw peticionInvalida(`El campo "${campo}" debe tener al menos ${min} caracteres`);
  }
  if (limpio.length > max) throw peticionInvalida(`El campo "${campo}" no puede exceder ${max} caracteres`);
  return limpio;
};

export const correo = (valor, campo = 'correo') => {
  const v = texto(valor, campo, { min: 5, max: 150 });
  if (!EMAIL_RE.test(v)) throw peticionInvalida('El correo electrónico no tiene un formato válido');
  return v;
};

export const entero = (valor, campo, { min = 1, max = INT_MAX } = {}) => {
  const n = typeof valor === 'string' && /^-?\d+$/.test(valor.trim()) ? Number(valor) : valor;
  if (!Number.isInteger(n) || n < min || n > max)
    throw peticionInvalida(`El campo "${campo}" debe ser un número entero entre ${min} y ${max}`);
  return n;
};

export const idParametro = (valor, campo = 'id') => entero(valor, campo, { min: 1, max: INT_MAX });

export const booleano = (valor, campo) => {
  if (typeof valor === 'boolean') return valor;
  if (valor === 'true') return true;
  if (valor === 'false') return false;
  throw peticionInvalida(`El campo "${campo}" debe ser verdadero o falso`);
};

const COMUNES = new Set([
  'password', 'password1', 'password123', '12345678', '123456789', '1234567890', 'qwerty123',
  'contraseña1', 'contrasena1', 'abcd1234', 'admin123', 'hella123', 'iloveyou1', 'letmein123',
]);

export const contrasena = (valor, { email } = {}) => {
  if (typeof valor !== 'string' || valor.length === 0) throw peticionInvalida('La contraseña es obligatoria');
  if (valor.length < 8) throw peticionInvalida('La contraseña debe tener al menos 8 caracteres');
  // bcrypt solo procesa 72 bytes: más largo se truncaría en silencio
  if (Buffer.byteLength(valor, 'utf8') > 72) throw peticionInvalida('La contraseña no puede exceder 72 caracteres');
  if (!/[A-Za-zÁÉÍÓÚÜÑáéíóúüñ]/.test(valor) || !/\d/.test(valor))
    throw peticionInvalida('La contraseña debe incluir al menos una letra y un número');
  if (COMUNES.has(valor.toLowerCase())) throw peticionInvalida('La contraseña es demasiado común. Elige otra');
  if (email && valor.toLowerCase() === String(email).toLowerCase())
    throw peticionInvalida('La contraseña no puede ser igual al correo');
  return valor;
};

// Para el login NO se aplican reglas de complejidad (solo tipo/longitud) para no
// revelar la política ni romper cuentas antiguas.
export const contrasenaLogin = (valor) => {
  if (typeof valor !== 'string' || valor.length === 0 || Buffer.byteLength(valor, 'utf8') > 72)
    throw peticionInvalida('El correo o la contraseña son incorrectos.', 'CREDENCIALES_INVALIDAS');
  return valor;
};
