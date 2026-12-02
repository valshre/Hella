import { useCallback, useEffect, useMemo, useState } from 'react';

const API = 'https://hella-i3o7.onrender.com/sdk';
const getToken = () => localStorage.getItem('token'); // <-- ajusta a como guardas la sesión

async function api(path, { method = 'GET', body } = {}) {
  const res = await fetch(`${API}${path}`, {
    method,
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${getToken()}`,
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  let data = null;
  try {
    data = await res.json();
  } catch {
    /* sin cuerpo JSON */
  }
  if (!res.ok) throw new Error(data?.error || data?.message || `Error ${res.status}`);
  return data;
}

const VACIO = {
  nombre: '',
  descripcion: '',
  precio: '',
  categoria_id: '',
  disponible: true,
  imagen_url: '',
  conReceta: true,
  ingredientes: '',
  pasos_elaboracion: '',
  tiempo_estimado_min: '',
};

const fromItem = (p) => ({
  nombre: p.nombre ?? '',
  descripcion: p.descripcion ?? '',
  precio: String(p.precio ?? ''),
  categoria_id: String(p.categoria_id ?? ''),
  disponible: !!p.disponible,
  imagen_url: p.imagen_url ?? '',
  conReceta: !!p.tiene_receta,
  ingredientes: p.ingredientes ?? '',
  pasos_elaboracion: p.pasos_elaboracion ?? '',
  tiempo_estimado_min: p.tiempo_estimado_min != null ? String(p.tiempo_estimado_min) : '',
});

export default function ChefPlatillos() {
  const [items, setItems] = useState([]);
  const [cats, setCats] = useState([]);
  const [verBajas, setVerBajas] = useState(false);
  const [q, setQ] = useState('');
  const [form, setForm] = useState(null); // null = modal cerrado
  const [editando, setEditando] = useState(null); // platillo en edición (null = nuevo)
  const [saving, setSaving] = useState(false);
  const [err, setErr] = useState(null);
  const [aviso, setAviso] = useState(null);

  const cargar = useCallback(async () => {
    try {
      setErr(null);
      setItems(await api(`/chef/platillos?incluir_baja=${verBajas}`));
    } catch (e) {
      setErr(e.message);
    }
  }, [verBajas]);

  useEffect(() => {
    cargar();
  }, [cargar]);

  useEffect(() => {
    api('/categorias').then(setCats).catch(() => {});
  }, []);

  useEffect(() => {
    if (!aviso) return undefined;
    const t = setTimeout(() => setAviso(null), 3500);
    return () => clearTimeout(t);
  }, [aviso]);

  const visibles = useMemo(() => {
    const t = q.trim().toLowerCase();
    if (!t) return items;
    return items.filter(
      (p) =>
        p.nombre.toLowerCase().includes(t) ||
        (p.categoria_nombre ?? '').toLowerCase().includes(t)
    );
  }, [items, q]);

  const abrirNuevo = () => {
    setEditando(null);
    setForm({ ...VACIO });
    setErr(null);
  };
  const abrirEditar = (p) => {
    setEditando(p);
    setForm(fromItem(p));
    setErr(null);
  };
  const cerrar = () => {
    setForm(null);
    setEditando(null);
    setErr(null);
  };
  const set = (k) => (e) =>
    setForm((f) => ({ ...f, [k]: e.target.type === 'checkbox' ? e.target.checked : e.target.value }));

  const guardar = async (e) => {
    e.preventDefault();
    setSaving(true);
    setErr(null);
    try {
      const body = {
        nombre: form.nombre,
        descripcion: form.descripcion,
        precio: form.precio,
        categoria_id: Number(form.categoria_id),
        disponible: form.disponible,
        imagen_url: form.imagen_url,
      };
      if (form.conReceta) {
        body.receta = {
          ingredientes: form.ingredientes,
          pasos_elaboracion: form.pasos_elaboracion,
          tiempo_estimado_min: Number(form.tiempo_estimado_min),
        };
      }
      if (editando) {
        await api(`/chef/platillos/${editando.id}`, { method: 'PUT', body });
        if (!form.conReceta && editando.tiene_receta) {
          await api(`/chef/recetas/${editando.id}`, { method: 'DELETE' });
        }
        setAviso('Platillo actualizado');
      } else {
        await api('/chef/platillos', { method: 'POST', body });
        setAviso('Platillo creado');
      }
      cerrar();
      cargar();
    } catch (e2) {
      setErr(e2.message);
    } finally {
      setSaving(false);
    }
  };

  const accion = async (fn, ok) => {
    try {
      setErr(null);
      await fn();
      setAviso(ok);
      cargar();
    } catch (e) {
      setErr(e.message);
    }
  };

  const darBaja = (p) =>
    window.confirm(`¿Dar de baja "${p.nombre}"? Dejará de mostrarse en el menú.`) &&
    accion(() => api(`/chef/platillos/${p.id}`, { method: 'DELETE' }), 'Platillo dado de baja');

  const restaurar = (p) =>
    accion(() => api(`/chef/platillos/${p.id}/restaurar`, { method: 'POST' }), 'Platillo restaurado');

  const quitarReceta = (p) =>
    window.confirm(`¿Dar de baja la receta de "${p.nombre}"? El platillo no se podrá pedir sin receta.`) &&
    accion(() => api(`/chef/recetas/${p.id}`, { method: 'DELETE' }), 'Receta dada de baja');

  return (
    <div className="cp">
      <style>{CSS}</style>

      <header className="cp-head">
        <div>
          <h1>Platillos y recetas</h1>
          <p>Crea, edita y da de baja platillos junto con su receta.</p>
        </div>
        <button className="cp-btn cp-primary" onClick={abrirNuevo}>
          + Nuevo platillo
        </button>
      </header>

      <div className="cp-tools">
        <input
          className="cp-input"
          placeholder="Buscar por nombre o categoría…"
          value={q}
          onChange={(e) => setQ(e.target.value)}
        />
        <label className="cp-check">
          <input type="checkbox" checked={verBajas} onChange={(e) => setVerBajas(e.target.checked)} />
          Ver dados de baja
        </label>
      </div>

      {aviso && <div className="cp-ok">{aviso}</div>}
      {err && !form && <div className="cp-err">{err}</div>}

      <div className="cp-grid">
        {visibles.map((p) => {
          const baja = !!p.eliminado_en;
          return (
            <article key={p.id} className={`cp-card ${baja ? 'cp-baja' : ''}`}>
              {p.imagen_url ? <img src={p.imagen_url} alt="" /> : <div className="cp-noimg">Sin imagen</div>}
              <div className="cp-body">
                <div className="cp-top">
                  <h3>{p.nombre}</h3>
                  <strong>${Number(p.precio).toFixed(2)}</strong>
                </div>
                <small>{p.categoria_nombre ?? 'Sin categoría'}</small>
                <div className="cp-tags">
                  {baja && <span className="cp-tag cp-t-red">De baja</span>}
                  {!baja && (
                    <span className={`cp-tag ${p.disponible ? 'cp-t-ok' : ''}`}>
                      {p.disponible ? 'Disponible' : 'No disponible'}
                    </span>
                  )}
                  <span className={`cp-tag ${p.tiene_receta ? 'cp-t-ok' : 'cp-t-red'}`}>
                    {p.tiene_receta ? `Receta · ${p.tiempo_estimado_min} min` : 'Sin receta'}
                  </span>
                </div>
                <div className="cp-actions">
                  {baja ? (
                    <button className="cp-btn" onClick={() => restaurar(p)}>Restaurar</button>
                  ) : (
                    <>
                      <button className="cp-btn" onClick={() => abrirEditar(p)}>Editar</button>
                      {p.tiene_receta && (
                        <button className="cp-btn" onClick={() => quitarReceta(p)}>Quitar receta</button>
                      )}
                      <button className="cp-btn cp-danger" onClick={() => darBaja(p)}>Dar de baja</button>
                    </>
                  )}
                </div>
              </div>
            </article>
          );
        })}
        {visibles.length === 0 && <p className="cp-empty">No hay platillos para mostrar.</p>}
      </div>

      {form && (
        <div className="cp-overlay" onMouseDown={(e) => e.target === e.currentTarget && cerrar()}>
          <form className="cp-modal" onSubmit={guardar}>
            <h2>{editando ? `Editar "${editando.nombre}"` : 'Nuevo platillo'}</h2>
            {err && <div className="cp-err">{err}</div>}

            <fieldset>
              <legend>Platillo</legend>
              <label>Nombre
                <input className="cp-input" required minLength={2} value={form.nombre} onChange={set('nombre')} />
              </label>
              <label>Descripción
                <textarea className="cp-input" rows={2} value={form.descripcion} onChange={set('descripcion')} />
              </label>
              <div className="cp-row">
                <label>Precio (MXN)
                  <input className="cp-input" required type="number" min="0" step="0.01"
                         value={form.precio} onChange={set('precio')} />
                </label>
                <label>Categoría
                  <select className="cp-input" required value={form.categoria_id} onChange={set('categoria_id')}>
                    <option value="">Selecciona…</option>
                    {cats.map((c) => (
                      <option key={c.id} value={c.id}>{c.nombre}</option>
                    ))}
                  </select>
                </label>
              </div>
              <label>URL de la imagen (opcional)
                <input className="cp-input" type="url" value={form.imagen_url} onChange={set('imagen_url')} />
              </label>
              <label className="cp-check">
                <input type="checkbox" checked={form.disponible} onChange={set('disponible')} />
                Disponible para pedir
              </label>
            </fieldset>

            <fieldset>
              <legend>Receta</legend>
              <label className="cp-check">
                <input type="checkbox" checked={form.conReceta} onChange={set('conReceta')} />
                Este platillo tiene receta (obligatoria para que se pueda pedir)
              </label>
              {form.conReceta && (
                <>
                  <label>Ingredientes
                    <textarea className="cp-input" rows={3} required minLength={3}
                              value={form.ingredientes} onChange={set('ingredientes')} />
                  </label>
                  <label>Pasos de elaboración
                    <textarea className="cp-input" rows={5} required minLength={3}
                              value={form.pasos_elaboracion} onChange={set('pasos_elaboracion')} />
                  </label>
                  <label>Tiempo estimado (min)
                    <input className="cp-input" required type="number" min="1" max="1000"
                           value={form.tiempo_estimado_min} onChange={set('tiempo_estimado_min')} />
                  </label>
                </>
              )}
            </fieldset>

            <div className="cp-foot">
              <button type="button" className="cp-btn" onClick={cerrar}>Cancelar</button>
              <button type="submit" className="cp-btn cp-primary" disabled={saving}>
                {saving ? 'Guardando…' : 'Guardar'}
              </button>
            </div>
          </form>
        </div>
      )}
    </div>
  );
}

const CSS = `
.cp{--bg:#0f1115;--surf:#181b21;--hi:#222630;--bd:#2d323d;--mut:#9aa3b2;--red:#d62828;
  color:#fff;padding:24px;max-width:1280px;margin:0 auto;font-family:system-ui,sans-serif}
.cp-head{display:flex;justify-content:space-between;align-items:center;gap:16px;flex-wrap:wrap}
.cp-head h1{margin:0;font-size:1.6rem}.cp-head p{margin:4px 0 0;color:var(--mut)}
.cp-tools{display:flex;gap:16px;align-items:center;margin:20px 0;flex-wrap:wrap}
.cp-tools .cp-input{flex:1;min-width:220px}
.cp-input{width:100%;box-sizing:border-box;background:var(--hi);color:#fff;border:1px solid var(--bd);
  border-radius:10px;padding:10px 12px;font:inherit}
.cp-input:focus{outline:2px solid #fff;outline-offset:1px}
.cp-btn{background:var(--hi);color:#fff;border:1px solid var(--bd);border-radius:10px;padding:9px 14px;
  font:inherit;font-weight:600;cursor:pointer}
.cp-btn:hover{border-color:#fff}.cp-btn:disabled{opacity:.6;cursor:wait}
.cp-primary{background:var(--red);border-color:var(--red)}
.cp-danger{border-color:var(--red);color:#ff8a8a}
.cp-check{display:flex;gap:8px;align-items:center;color:var(--mut);cursor:pointer}
.cp-ok,.cp-err{padding:10px 14px;border-radius:10px;margin-bottom:14px;font-weight:600}
.cp-ok{background:#12301f;border:1px solid #1f6b3a}.cp-err{background:#3a1416;border:1px solid var(--red)}
.cp-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(300px,1fr));gap:18px}
.cp-card{background:var(--surf);border:1px solid var(--bd);border-radius:14px;overflow:hidden;display:flex;flex-direction:column}
.cp-baja{opacity:.6}
.cp-card img,.cp-noimg{width:100%;height:150px;object-fit:cover;background:var(--hi);display:flex;
  align-items:center;justify-content:center;color:var(--mut)}
.cp-body{padding:14px;display:flex;flex-direction:column;gap:8px}
.cp-top{display:flex;justify-content:space-between;gap:8px}.cp-top h3{margin:0;font-size:1.05rem}
.cp-body small{color:var(--mut)}
.cp-tags{display:flex;gap:6px;flex-wrap:wrap}
.cp-tag{font-size:.75rem;padding:3px 9px;border-radius:20px;background:var(--hi);border:1px solid var(--bd)}
.cp-t-ok{border-color:#1f6b3a;color:#7be0a0}.cp-t-red{border-color:var(--red);color:#ff8a8a}
.cp-actions{display:flex;gap:8px;flex-wrap:wrap;margin-top:4px}
.cp-empty{color:var(--mut)}
.cp-overlay{position:fixed;inset:0;background:rgba(0,0,0,.65);display:flex;align-items:flex-start;
  justify-content:center;overflow:auto;padding:24px;z-index:50}
.cp-modal{background:var(--surf);border:1px solid var(--bd);border-radius:16px;padding:24px;
  width:100%;max-width:640px;display:flex;flex-direction:column;gap:14px}
.cp-modal h2{margin:0}
.cp-modal fieldset{border:1px solid var(--bd);border-radius:12px;padding:14px;display:flex;
  flex-direction:column;gap:12px;margin:0}
.cp-modal legend{padding:0 8px;color:var(--mut);font-weight:700}
.cp-modal label{display:flex;flex-direction:column;gap:6px;font-size:.9rem;color:var(--mut)}
.cp-modal .cp-check{flex-direction:row}
.cp-row{display:grid;grid-template-columns:1fr 1fr;gap:12px}
.cp-foot{display:flex;justify-content:flex-end;gap:10px}
@media(max-width:560px){.cp-row{grid-template-columns:1fr}}
`;