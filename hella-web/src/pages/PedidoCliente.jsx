import { useState, useEffect } from 'react'
import { ShoppingBag, Plus, Minus, Trash2, CheckCircle2, Send } from 'lucide-react'
import PageHero from '../components/PageHero.jsx'

const API = 'https://hella-i3o7.onrender.com/sdk'
const PRIORIDADES = ['Normal', 'Alta', 'Urgente']

// Anillo de foco bien visible: con control remoto es lo único que indica dónde estás.
const focusRing = 'outline-none focus:ring-4 focus:ring-brand focus:ring-offset-2'

export default function PedidoCliente() {
  const [menu, setMenu] = useState([])
  const [carrito, setCarrito] = useState([])
  const [loadingMenu, setLoadingMenu] = useState(true)
  const [loadingPedido, setLoadingPedido] = useState(false)
  const [sent, setSent] = useState(false)
  const [error, setError] = useState('')

  // Formulario controlado (los <select> y <input type="number"> capturan las
  // flechas arriba/abajo del control remoto y dejan el foco atrapado).
  const [zona, setZona] = useState('')
  const [comensales, setComensales] = useState(1)
  const [prioridad, setPrioridad] = useState('Normal')
  const [notas, setNotas] = useState('')

  const token = localStorage.getItem('token')
  const isLoggedIn = !!token

  // Obtener el menú disponible
  useEffect(() => {
    const fetchMenu = async () => {
      try {
        const respuesta = await fetch(`${API}/cliente/menu`, {
          headers: {
            'Content-Type': 'application/json',
            ...(token ? { Authorization: `Bearer ${token}` } : {}),
          },
        })
        if (respuesta.ok) {
          setMenu(await respuesta.json())
        } else {
          console.error('Error al obtener el menú')
        }
      } catch (err) {
        console.error('Error de red al obtener el menú:', err)
      } finally {
        setLoadingMenu(false)
      }
    }
    fetchMenu()
  }, [token])

  // Cada vez que el foco cambia, centra ese elemento en pantalla.
  // Así el D-pad siempre "arrastra" el scroll de la página.
  const handleFocusCapture = (e) => {
    const el = e.target
    if (el && typeof el.scrollIntoView === 'function') {
      el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'smooth' })
    }
  }

  // ── Carrito ──────────────────────────────────────────────
  const agregarAlCarrito = (platillo) => {
    setCarrito((prev) => {
      const existe = prev.find((i) => i.platillo_id === platillo.platillo_id)
      if (existe) {
        return prev.map((i) =>
          i.platillo_id === platillo.platillo_id ? { ...i, cantidad: i.cantidad + 1 } : i
        )
      }
      return [
        ...prev,
        {
          platillo_id: platillo.platillo_id,
          nombre: platillo.nombre,
          precio: platillo.precio,
          cantidad: 1,
          imagen_url: platillo.imagen_url,
        },
      ]
    })
  }

  const disminuirDelCarrito = (platillo_id) => {
    setCarrito((prev) =>
      prev
        .map((i) => (i.platillo_id === platillo_id ? { ...i, cantidad: i.cantidad - 1 } : i))
        .filter((i) => i.cantidad > 0)
    )
  }

  const eliminarDelCarrito = (platillo_id) => {
    setCarrito((prev) => prev.filter((i) => i.platillo_id !== platillo_id))
  }

  const cantidadEn = (platillo_id) =>
    carrito.find((i) => i.platillo_id === platillo_id)?.cantidad || 0

  const total = carrito.reduce((acc, i) => acc + Number(i.precio) * i.cantidad, 0)

  // ── Envío ────────────────────────────────────────────────
  const handleSubmit = async (event) => {
    event.preventDefault()
    setError('')

    if (!isLoggedIn) {
      setError('Debes iniciar sesión para realizar un pedido.')
      return
    }
    if (carrito.length === 0) {
      setError('Agrega al menos un platillo del menú.')
      return
    }
    if (!zona.trim()) {
      setError('Indica la zona de domicilio.')
      return
    }

    setLoadingPedido(true)

    const datosPedido = {
      zona_domicilio: zona.trim(),
      numero_comensales: comensales,
      notas_especiales: notas.trim() || null,
      prioridad,
      items: carrito.map((i) => ({ platillo_id: i.platillo_id, cantidad: i.cantidad })),
    }

    try {
      const respuesta = await fetch(`${API}/cliente/pedidos`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${token}`,
        },
        body: JSON.stringify(datosPedido),
      })

      if (respuesta.ok) {
        setSent(true)
        setCarrito([])
        setZona('')
        setComensales(1)
        setPrioridad('Normal')
        setNotas('')
      } else {
        const errorData = await respuesta.json().catch(() => ({}))
        setError(errorData.error || 'Hubo un problema. Inténtalo de nuevo.')
      }
    } catch (err) {
      console.error('Error de comunicación asíncrona:', err)
      setError('No se pudo conectar con el servidor.')
    } finally {
      setLoadingPedido(false)
    }
  }

  const inputClass = `w-full rounded-2xl border border-stone-200 bg-stone-50 px-4 py-3 text-sm text-stone-800 placeholder:text-stone-400 transition-colors focus:border-brand focus:bg-white ${focusRing}`
  const stepBtn = `flex h-11 w-11 items-center justify-center rounded-xl bg-white text-stone-700 shadow-sm ring-1 ring-stone-200 transition-colors hover:bg-stone-100 ${focusRing}`

  return (
    <>
      <PageHero
        eyebrow="Pedidos"
        title="Realiza tu pedido HELLA"
        description="Explora nuestro menú disponible y solicita tus platillos favoritos directamente desde tu cuenta."
        image="/images/evento.png"
      />

      <section
        className="px-4 py-12 md:px-8 md:py-20"
        onFocusCapture={handleFocusCapture}
      >
        <div className="mx-auto max-w-6xl">
          {sent ? (
            <div className="mx-auto max-w-md rounded-[2rem] bg-white p-7 shadow-sm shadow-stone-200/60 ring-1 ring-stone-200/60 md:p-9">
              <div className="flex flex-col items-center gap-4 py-12 text-center">
                <span className="flex h-16 w-16 items-center justify-center rounded-full bg-brand-soft text-brand-dark">
                  <CheckCircle2 className="h-8 w-8" />
                </span>
                <h3 className="font-serif text-2xl font-bold text-stone-900">
                  ¡Pedido registrado con éxito!
                </h3>
                <p className="max-w-sm text-pretty leading-relaxed text-stone-500">
                  Hemos recibido tu pedido correctamente. Nuestro equipo ya se encuentra procesándolo.
                </p>
                <button
                  type="button"
                  autoFocus
                  onClick={() => setSent(false)}
                  className={`mt-4 rounded-full bg-brand px-6 py-3 text-sm font-semibold text-stone-50 shadow-lg shadow-brand/30 transition-all hover:bg-brand-dark ${focusRing}`}
                >
                  Hacer otro pedido
                </button>
              </div>
            </div>
          ) : !isLoggedIn ? (
            <div className="mx-auto max-w-md rounded-[2rem] bg-white p-7 text-center shadow-sm shadow-stone-200/60 ring-1 ring-stone-200/60 md:p-9">
              <h3 className="mb-3 font-serif text-2xl font-bold text-stone-900">
                Inicia sesión requerido
              </h3>
              <p className="mb-6 leading-relaxed text-stone-500">
                Debes iniciar sesión con tu cuenta registrada para consultar el menú y realizar un pedido.
              </p>
            </div>
          ) : (
            <div className="grid gap-10 lg:grid-cols-12 lg:gap-14">
              {/* ── Menú ─────────────────────────────────── */}
              <div className="flex flex-col gap-6 lg:col-span-7">
                <h2 className="font-serif text-2xl font-bold text-stone-900 md:text-3xl">
                  Menú disponible
                </h2>

                {loadingMenu ? (
                  <p className="text-stone-500">Cargando menú...</p>
                ) : menu.length === 0 ? (
                  <p className="text-stone-500">No hay platillos disponibles en este momento.</p>
                ) : (
                  <div className="grid gap-4 sm:grid-cols-2">
                    {menu.map((platillo) => {
                      const enCarrito = cantidadEn(platillo.platillo_id)
                      return (
                        <div
                          key={platillo.platillo_id}
                          className="flex flex-col justify-between rounded-3xl bg-white p-5 shadow-sm shadow-stone-200/60 ring-1 ring-stone-200/60"
                        >
                          <div>
                            {platillo.imagen_url && (
                              <img
                                src={platillo.imagen_url}
                                alt={platillo.nombre}
                                className="mb-4 h-36 w-full rounded-2xl object-cover"
                              />
                            )}
                            <span className="text-xs font-semibold uppercase tracking-wider text-stone-400">
                              {platillo.categoria_nombre}
                            </span>
                            <h3 className="mt-1 font-serif text-lg font-bold text-stone-900">
                              {platillo.nombre}
                            </h3>
                            <p className="mt-1 line-clamp-2 text-xs text-stone-500">
                              {platillo.descripcion}
                            </p>
                          </div>

                          <div className="mt-4 flex items-center justify-between gap-3 border-t border-stone-100 pt-3">
                            <div>
                              <span className="text-base font-bold text-stone-900">
                                ${Number(platillo.precio).toFixed(2)}
                              </span>
                              {platillo.tiempo_estimado_min && (
                                <span className="block text-[11px] text-stone-400">
                                  ⏱ {platillo.tiempo_estimado_min} min
                                </span>
                              )}
                            </div>
                            <button
                              type="button"
                              onClick={() => agregarAlCarrito(platillo)}
                              aria-label={`Agregar ${platillo.nombre}`}
                              className={`inline-flex items-center gap-1.5 rounded-xl bg-brand-soft px-4 py-2.5 text-sm font-semibold text-brand-dark transition-all hover:bg-brand hover:text-white ${focusRing}`}
                            >
                              <Plus className="h-4 w-4" />
                              {enCarrito > 0 ? `Agregar (${enCarrito})` : 'Agregar'}
                            </button>
                          </div>
                        </div>
                      )
                    })}
                  </div>
                )}
              </div>

              {/* ── Resumen + formulario ─────────────────── */}
              {/* Sin "sticky" ni scroll interno: un panel pegajoso más alto que la
                  pantalla de la TV no deja llegar a los campos de abajo. */}
              <div className="lg:col-span-5">
                <div className="rounded-[2rem] bg-white p-7 shadow-sm shadow-stone-200/60 ring-1 ring-stone-200/60 md:p-9">
                  <h3 className="mb-5 flex items-center gap-2 font-serif text-xl font-bold text-stone-900">
                    <ShoppingBag className="h-5 w-5 text-brand" /> Tu pedido
                  </h3>

                  {carrito.length === 0 ? (
                    <p className="py-6 text-center text-sm text-stone-500">
                      No has seleccionado ningún platillo del menú todavía.
                    </p>
                  ) : (
                    <div className="mb-6 flex flex-col gap-4">
                      <ul className="flex flex-col gap-3">
                        {carrito.map((item) => (
                          <li
                            key={item.platillo_id}
                            className="flex items-center justify-between rounded-2xl bg-stone-50 p-3 text-sm"
                          >
                            <div className="flex flex-1 flex-col pr-2">
                              <span className="font-semibold text-stone-800">{item.nombre}</span>
                              <span className="text-xs text-stone-500">
                                ${Number(item.precio).toFixed(2)} c/u
                              </span>
                            </div>
                            <div className="flex items-center gap-2">
                              <button
                                type="button"
                                aria-label={`Quitar uno de ${item.nombre}`}
                                onClick={() => disminuirDelCarrito(item.platillo_id)}
                                className={stepBtn}
                              >
                                <Minus className="h-4 w-4" />
                              </button>
                              <span className="w-6 text-center text-sm font-semibold">
                                {item.cantidad}
                              </span>
                              <button
                                type="button"
                                aria-label={`Agregar uno de ${item.nombre}`}
                                onClick={() => agregarAlCarrito(item)}
                                className={stepBtn}
                              >
                                <Plus className="h-4 w-4" />
                              </button>
                              <button
                                type="button"
                                aria-label={`Eliminar ${item.nombre}`}
                                onClick={() => eliminarDelCarrito(item.platillo_id)}
                                className={`flex h-11 w-11 items-center justify-center rounded-xl text-stone-400 hover:text-red-500 ${focusRing}`}
                              >
                                <Trash2 className="h-5 w-5" />
                              </button>
                            </div>
                          </li>
                        ))}
                      </ul>
                      <div className="flex justify-between border-t border-stone-200 pt-3 text-base font-bold text-stone-900">
                        <span>Total estimado:</span>
                        <span>${total.toFixed(2)}</span>
                      </div>
                    </div>
                  )}

                  <form onSubmit={handleSubmit} className="flex flex-col gap-5">
                    <div className="flex flex-col gap-2">
                      <label htmlFor="zona_domicilio" className="text-sm font-medium text-stone-700">
                        Zona de domicilio
                      </label>
                      <input
                        id="zona_domicilio"
                        name="zona_domicilio"
                        type="text"
                        required
                        value={zona}
                        onChange={(e) => setZona(e.target.value)}
                        placeholder="Ej. Centro, Querétaro"
                        className={inputClass}
                      />
                    </div>

                    {/* Comensales: botones − / + en lugar de <input type="number"> */}
                    <div className="flex flex-col gap-2">
                      <span className="text-sm font-medium text-stone-700">Nº de comensales</span>
                      <div className="flex items-center gap-3">
                        <button
                          type="button"
                          aria-label="Menos comensales"
                          onClick={() => setComensales((n) => Math.max(1, n - 1))}
                          className={stepBtn}
                        >
                          <Minus className="h-4 w-4" />
                        </button>
                        <span
                          className="w-10 text-center text-lg font-semibold text-stone-900"
                          aria-live="polite"
                        >
                          {comensales}
                        </span>
                        <button
                          type="button"
                          aria-label="Más comensales"
                          onClick={() => setComensales((n) => Math.min(99, n + 1))}
                          className={stepBtn}
                        >
                          <Plus className="h-4 w-4" />
                        </button>
                      </div>
                    </div>

                    {/* Prioridad: botones en lugar de <select> */}
                    <div className="flex flex-col gap-2">
                      <span className="text-sm font-medium text-stone-700">Prioridad</span>
                      <div className="flex flex-wrap gap-2" role="radiogroup" aria-label="Prioridad">
                        {PRIORIDADES.map((p) => (
                          <button
                            key={p}
                            type="button"
                            role="radio"
                            aria-checked={prioridad === p}
                            onClick={() => setPrioridad(p)}
                            className={`rounded-full px-5 py-2.5 text-sm font-semibold transition-colors ${focusRing} ${
                              prioridad === p
                                ? 'bg-brand text-stone-50'
                                : 'bg-stone-100 text-stone-700 hover:bg-stone-200'
                            }`}
                          >
                            {p}
                          </button>
                        ))}
                      </div>
                    </div>

                    {/* Notas: una línea (un <textarea> atrapa las flechas ↑/↓) */}
                    <div className="flex flex-col gap-2">
                      <label htmlFor="notas_especiales" className="text-sm font-medium text-stone-700">
                        Notas especiales (opcional)
                      </label>
                      <input
                        id="notas_especiales"
                        name="notas_especiales"
                        type="text"
                        value={notas}
                        onChange={(e) => setNotas(e.target.value)}
                        placeholder="Ej. Una persona no consume picante..."
                        className={inputClass}
                      />
                    </div>

                    {error && (
                      <p
                        role="alert"
                        className="rounded-2xl bg-red-50 px-4 py-3 text-sm font-medium text-red-700"
                      >
                        {error}
                      </p>
                    )}

                    <button
                      type="submit"
                      disabled={loadingPedido || carrito.length === 0}
                      className={`group mt-2 inline-flex items-center justify-center gap-2 rounded-full bg-brand px-7 py-3.5 text-sm font-semibold text-stone-50 shadow-lg shadow-brand/30 transition-all hover:bg-brand-dark disabled:cursor-not-allowed disabled:opacity-70 ${focusRing}`}
                    >
                      {loadingPedido ? 'Registrando...' : 'Confirmar pedido'}
                      {!loadingPedido && (
                        <Send className="h-4 w-4 transition-transform group-hover:translate-x-0.5" />
                      )}
                    </button>
                  </form>
                </div>
              </div>
            </div>
          )}
        </div>
      </section>
    </>
  )
}