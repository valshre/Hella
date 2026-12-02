// Carga las variables de .env.test (si existe) antes de correr cualquier prueba.
require('dotenv').config({ path: '.env.test', quiet: true });
// config/env.js exige JWT_SECRET; en pruebas usamos uno fijo y de longitud válida.
process.env.JWT_SECRET = process.env.JWT_SECRET || 'secreto-solo-para-pruebas-automatizadas-0123456789';
process.env.NODE_ENV = process.env.NODE_ENV || 'test';
