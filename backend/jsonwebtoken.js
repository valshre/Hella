// jsonwebtoken.js  (ARCHIVO EDITADO - mismo nombre)
// El archivo original no importaba jwt ni exportaba nada y duplicaba el secreto.
// Ahora solo reexporta el middleware centralizado.
export { verificarToken, verificarTokenOpcional, requerirRol } from './middleware/auth.js';
