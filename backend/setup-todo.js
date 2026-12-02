
import 'dotenv/config';
import { Client } from '@elastic/elasticsearch';

if (!process.env.ELASTIC_NODE || !process.env.ELASTIC_API_KEY) {
  console.error('Define ELASTIC_NODE y ELASTIC_API_KEY en tu .env antes de ejecutar este script.');
  process.exit(1);
}
const client = new Client({
  node: process.env.ELASTIC_NODE,
  auth: { apiKey: process.env.ELASTIC_API_KEY }
});

async function run() {
  try {
    // 1. Eliminar índice viejo si existe para evitar errores
    if (await client.indices.exists({ index: 'hella-contenido' })) {
      await client.indices.delete({ index: 'hella-contenido' });
    }

    // 2. Crear índice nuevo
    await client.indices.create({ index: 'hella-contenido' });

    // 3. Subir datos
    const docs = [
      { titulo: 'Inicio', descripcion: 'Chefs privados a domicilio.', ruta: '/', contenido: 'chef privado a domicilio querétaro' },
      { titulo: 'Menú', descripcion: 'Platillos de temporada.', ruta: '/menu', contenido: 'salmón res carne vegano platillos' },
      { titulo: 'Servicios', descripcion: 'Eventos personalizados.', ruta: '/servicio', contenido: 'bodas eventos catering banquetes' }
    ];

    const operations = docs.flatMap(doc => [{ index: { _index: 'hella-contenido' } }, doc]);
    await client.bulk({ refresh: true, operations });

    console.log('✅ Base de datos lista. El buscador ya debería funcionar.');
  } catch (e) {
    console.error('❌ Error crítico:', e);
  }
}
run();