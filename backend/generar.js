// generar.js  (ARCHIVO EDITADO - mismo nombre)
// Uso: node generar.js "MiContraseñaSegura1"
// La contraseña ya no está escrita en el código: se recibe por argumento.
import bcrypt from 'bcrypt';

const password = process.argv[2];
if (!password) {
  console.error('Uso: node generar.js "<contraseña>"');
  process.exit(1);
}

const hash = await bcrypt.hash(password, 12);
console.log('Copia este hash e insértalo en tu base de datos:');
console.log(hash);
