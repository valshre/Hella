import { useState, useEffect } from 'react'
import { ClipboardList, Clock, CheckCircle2, ChefHat, PackageCheck } from 'lucide-react'
import PageHero from '../components/PageHero.jsx'

// Estilo e ícono por estado del pedido
const ESTADOS = {
  'Pendiente': { clase: 'bg-amber-50 text-amber-700 ring-amber-200', Icono: Clock },
  'En preparación': { clase: 'bg-blue-50 text-blue-700 ring-blue-200', Icono: ChefHat },
  'Listo': { clase: 'bg-green-50 text-green-700 ring-green-200', Icono: PackageCheck },
  'Completado': { clase: 'bg-stone-100 text-stone-700 ring-stone-200', Icono: CheckCircle2 },
}

const formatearFecha = (fecha) =>
  fecha
    ? new Date(fecha).toLocaleString('es-MX', { dateStyle: 'medium', timeStyle: 'short' })
    : '—'

export default function HistorialCliente() {
  const [pedidos, setPedidos] = useState([])
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')

  const token = localStorage.getItem('token')
  const isLoggedIn = !!token

  useEffect(() => {
    if (!isLoggedIn) {
      setLoading(false)
      return
    }

    const fetchHistorial = async () => {
      try {
        // El backend filtra por el usuario del token: solo se reciben los pedidos propios
        const respuesta = await fetch('https://hella-i3o7.onrender.com/sdk/cliente/pedidos', {
          headers: {
            'Content-Type': 'application/json',
            'Authorization': `Bearer ${token}`
          }
        })

        if (respuesta.ok) {
          setPedidos(await respuesta.json())
        } else {
          const datos = await respuesta.json().catch(() => ({}))
          setError(datos.error || 'No se pudo cargar tu historial.')
        }
      } catch (err) {
        console.error('Error de red al obtener el historial:', err)
        setError('No se pudo conectar con el servidor.')
      } finally {
        setLoading(false)
      }
    }

    fetchHistorial()
  }, [token, isLoggedIn])

  return (
    <>
      <PageHero
        eyebrow="Mi historial"
        title="Tus pedidos HELLA"
        description="Consulta el estado y el total de cada uno de tus pedidos."
        image="/images/evento.png"
      />

      <section className="px-4 py-20 md:px-8 md:py-28">
        <div className="mx-auto max-w-4xl">
          {!isLoggedIn ? (
            <div className="mx-auto max-w-md rounded-[2rem] bg-white p-7 text-center shadow-sm shadow-stone-200/60 ring-1 ring-stone-200/60 md:p-9">
              <h3 className="mb-3 font-serif text-2xl font-bold text-stone-900">Inicia sesión requerido</h3>
              <p className="leading-relaxed text-stone-500">
                Debes iniciar sesión con tu cuenta para consultar tu historial de pedidos.
              </p>
            </div>
          ) : loading ? (
            <p className="text-center text-stone-500">Cargando tu historial...</p>
          ) : error ? (
            <div className="rounded-xl bg-red-50 p-4 text-center text-sm font-semibold text-red-600">
              {error}
            </div>
          ) : pedidos.length === 0 ? (
            <div className="mx-auto max-w-md rounded-[2rem] bg-white p-9 text-center shadow-sm shadow-stone-200/60 ring-1 ring-stone-200/60">
              <span className="mx-auto mb-4 flex h-14 w-14 items-center justify-center rounded-full bg-brand-soft text-brand-dark">
                <ClipboardList className="h-7 w-7" />
              </span>
              <h3 className="font-serif text-xl font-bold text-stone-900">Aún no tienes pedidos</h3>
              <p className="mt-2 text-sm text-stone-500">
                Cuando realices tu primer pedido aparecerá aquí.
              </p>
            </div>
          ) : (
            <div className="flex flex-col gap-5">
              <h2 className="font-serif text-2xl font-bold text-stone-900 md:text-3xl">
                Historial de pedidos
              </h2>

              {pedidos.map((pedido) => {
                const estado = ESTADOS[pedido.estado] || ESTADOS['Pendiente']
                const Icono = estado.Icono

                return (
                  <article
                    key={pedido.pedido_id}
                    className="rounded-3xl bg-white p-6 shadow-sm shadow-stone-200/60 ring-1 ring-stone-200/60"
                  >
                    <div className="flex flex-wrap items-start justify-between gap-3">
                      <div>
                        <h3 className="font-serif text-lg font-bold text-stone-900">
                          Pedido #{pedido.pedido_id}
                        </h3>
                        <p className="text-xs text-stone-400">{formatearFecha(pedido.hora_recepcion)}</p>
                      </div>
                      <span
                        className={`inline-flex items-center gap-1.5 rounded-full px-3 py-1 text-xs font-semibold ring-1 ${estado.clase}`}
                      >
                        <Icono className="h-3.5 w-3.5" />
                        {pedido.estado}
                      </span>
                    </div>

                    <ul className="mt-4 flex flex-col gap-2">
                      {pedido.platillos.map((p, i) => (
                        <li
                          key={i}
                          className="flex items-center justify-between rounded-2xl bg-stone-50 px-4 py-2.5 text-sm"
                        >
                          <span className="text-stone-800">
                            <span className="font-semibold">{p.cantidad}×</span> {p.platillo_nombre}
                          </span>
                          <span className="text-stone-500">
                            ${(Number(p.precio_unitario) * p.cantidad).toFixed(2)}
                          </span>
                        </li>
                      ))}
                    </ul>

                    <div className="mt-4 flex justify-between border-t border-stone-200 pt-3 text-base font-bold text-stone-900">
                      <span>Total</span>
                      <span>${Number(pedido.total).toFixed(2)}</span>
                    </div>
                  </article>
                )
              })}
            </div>
          )}
        </div>
      </section>
    </>
  )
}