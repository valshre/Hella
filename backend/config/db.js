// config/db.js  (ARCHIVO EDITADO - mismo export por defecto: pool)
import pg from 'pg';
import config from './env.js';

const { Pool } = pg;

const ssl = config.db.ssl
  ? { rejectUnauthorized: config.db.sslRechazarNoAutorizado, ...(config.db.sslCa ? { ca: config.db.sslCa } : {}) }
  : false;

const pool = new Pool({
  user: config.db.user,
  host: config.db.host,
  database: config.db.database,
  password: config.db.password,
  port: config.db.port,
  ssl,
  max: 10,
  idleTimeoutMillis: 30000,
  connectionTimeoutMillis: 10000,
  statement_timeout: 15000, // corta consultas colgadas (mitiga DoS)
  query_timeout: 20000,
});

// Un error en un cliente inactivo NO debe tumbar el proceso ni filtrar datos.
pool.on('error', (err) => {
  console.error(JSON.stringify({ nivel: 'error', evento: 'db_pool_error', codigo: err.code, mensaje: err.message }));
});

if (!config.esTest) {
  pool
    .query('SELECT 1')
    .then(() => console.log('Conexión exitosa a la base de datos PostgreSQL'))
    .catch((err) =>
      console.error(JSON.stringify({ nivel: 'error', evento: 'db_conexion', codigo: err.code, mensaje: err.message }))
    );
}

export default pool;
