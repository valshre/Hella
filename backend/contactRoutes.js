// contactRoutes.js  (ARCHIVO EDITADO - mismo nombre y ruta)
// NOTA: server.js ya implementa POST /api/contacto con envío real de correo;
// este router no está montado. Se deja endurecido por si lo reutilizas.
import express from 'express';
import pool from './config/db.js';
import { verificarTokenOpcional } from './middleware/auth.js';
import { limiteContacto } from './middleware/seguridad.js';
import { cuerpoComoObjeto, texto, correo } from './utils/validar.js';

const router = express.Router();

router.post('/api/contacto', limiteContacto, verificarTokenOpcional, async (req, res) => {
  const body = cuerpoComoObjeto(req);
  let nombre; let email;

  if (req.usuario) {
    // Sesión válida: se usan los datos reales de la BD, ignorando lo que mande el front
    const r = await pool.query('SELECT nombre, email FROM usuarios WHERE id = $1', [req.usuario.id]);
    ({ nombre, email } = r.rows[0]);
  } else {
    nombre = texto(body.nombre, 'nombre', { min: 2, max: 100 });
    email = correo(body.correo, 'correo');
  }
  texto(body.asunto, 'asunto', { max: 60 });
  texto(body.mensaje, 'mensaje', { min: 5, max: 5000, multilinea: true });

  res.status(200).json({ mensaje: 'Solicitud enviada correctamente.' });
});

export default router;
