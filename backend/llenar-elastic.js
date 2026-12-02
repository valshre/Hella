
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

async function llenarDatos() {
  const indice = 'hella-contenido';
  const datos = [
    { titulo: 'Inicio', contenido: 'Chefs privados a domicilio. Experiencias gastronómicas de lujo, hechas a tu medida.', descripcion: 'Página de inicio' },
    { titulo: 'Menú', contenido: 'Explora nuestros platillos de temporada, ingredientes frescos, cocina de autor, salmón, carnes, postres.', descripcion: 'Nuestro menú' },
    { titulo: 'Servicio', contenido: 'Eventos personalizados, chef en casa, cenas románticas, reuniones familiares.', descripcion: 'Detalles del servicio' },
    { titulo: 'Sobre Nosotros', contenido: 'Héctor Torres, experiencia culinaria, trayectoria, pasión por la cocina.', descripcion: 'Conócenos' },
    { titulo: 'Contacto', contenido: 'Agenda tu evento, cotizaciones, reserva, teléfono, correo electrónico.', descripcion: 'Contacto' }
  ];

  try {
    // Borrar índice previo si existe
    if (await client.indices.exists({ index: indice })) {
      await client.indices.delete({ index: indice });
    }
    // Crear nuevo
    await client.indices.create({ index: indice });
    
    // Subir datos
    const operations = datos.flatMap(doc => [{ index: { _index: indice } }, doc]);
    await client.bulk({ refresh: true, operations });
    
    console.log('✅ ¡Índice creado y datos cargados exitosamente!');
  } catch (err) {
    console.error('❌ Error al cargar datos:', err);
  }
}

llenarDatos();