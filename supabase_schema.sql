-- ============================================================
--  GlucoFit · Esquema Supabase (PostgreSQL + RLS por usuario)
--  Copia y pega este script en: Supabase Studio → SQL Editor → New query → Run
-- ============================================================

-- 1) Tabla: perfil / configuración global del usuario ----------------
create table if not exists public.perfiles (
  user_id      uuid primary key references auth.users (id) on delete cascade,
  nombre       text,
  unidad_cho   text not null default 'gramos' check (unidad_cho in ('gramos','intercambios')),
  dia_horas    numeric(3,1) not null default 3.5 check (dia_horas between 3.0 and 5.0),
  objetivo_glucosa int not null default 100,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- 2) Tabla: franjas horarias ---------------------------------------
create table if not exists public.franjas (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references auth.users (id) on delete cascade,
  nombre       text not null,                       -- Madrugada, Desayuno, ...
  hora_inicio  time not null,
  hora_fin     time not null,
  isf          numeric(6,1) not null default 45,    -- mg/dL por 1U
  u_por_inter  numeric(5,2) not null default 1.5,  -- U por cada 15g (intercambio)
  icono        text default 'schedule',
  posicion     int  not null default 0,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create index if not exists franjas_user_idx on public.franjas (user_id, posicion);

-- 3) Tabla: bitácora de comidas ------------------------------------
create table if not exists public.bitacora (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references auth.users (id) on delete cascade,
  fecha_hora      timestamptz not null default now(),
  franja_id       uuid references public.franjas (id) on delete set null,
  franja_nombre   text,
  glucosa_inicial numeric(6,1) not null,
  cho_gramos      numeric(7,1) not null default 0,
  intercambios    numeric(5,2) not null default 0,
  insulina        numeric(5,2) not null default 0,
  etiquetas       text[] not null default '{}',     -- 'entreno','grasa_proteina','estres'
  es_limpio       boolean not null default true,    -- true si etiquetas = '{}'
  glucosa_final   numeric(6,1),                    -- se completa a las 3.5-4h
  fecha_check_4h  timestamptz,                     -- momento programado para medir
  estado          text,                            -- 'pendiente','en_rango','falto','sobo'
  ajuste_insulina numeric(5,2),
  ratio_real      numeric(5,2),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

create index if not exists bitacora_user_idx on public.bitacora (user_id, fecha_hora desc);

-- 4) Trigger: updated_at automático --------------------------------
create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists trg_perfiles_updated on public.perfiles;
create trigger trg_perfiles_updated before update on public.perfiles
  for each row execute function public.set_updated_at();

drop trigger if exists trg_franjas_updated on public.franjas;
create trigger trg_franjas_updated before update on public.franjas
  for each row execute function public.set_updated_at();

drop trigger if exists trg_bitacora_updated on public.bitacora;
create trigger trg_bitacora_updated before update on public.bitacora
  for each row execute function public.set_updated_at();

-- 5) Trigger: crear perfil + 5 franjas por defecto al registrarse --
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer as $$
begin
  insert into public.perfiles (user_id, nombre) values (new.id, coalesce(new.raw_user_meta_data->>'nombre',''));

  insert into public.franjas (user_id, nombre, hora_inicio, hora_fin, isf, u_por_inter, icono, posicion) values
    (new.id, 'Madrugada', '00:00','06:00', 55, 1.0, 'bedtime', 0),
    (new.id, 'Desayuno',  '06:00','10:30', 45, 4.0, 'wb_sunny', 1),
    (new.id, 'Almuerzo',  '11:00','15:30', 50, 2.66,'light_mode', 2),
    (new.id, 'Tarde',     '16:00','19:30', 52, 2.5, 'wb_twilight', 3),
    (new.id, 'Noche',     '20:00','23:59', 55, 2.14,'nights_stay', 4);

  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- 6) Row Level Security --------------------------------------------
alter table public.perfiles  enable row level security;
alter table public.franjas   enable row level security;
alter table public.bitacora enable row level security;

-- perfiles: un usuario solo ve/su fila
drop policy if exists perfiles_self_select on public.perfiles;
create policy perfiles_self_select on public.perfiles
  for select using (user_id = auth.uid());

drop policy if exists perfiles_self_upsert on public.perfiles;
create policy perfiles_self_upsert on public.perfiles
  for insert with check (user_id = auth.uid());

drop policy if exists perfiles_self_update on public.perfiles;
create policy perfiles_self_update on public.perfiles
  for update using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists perfiles_self_delete on public.perfiles;
create policy perfiles_self_delete on public.perfiles
  for delete using (user_id = auth.uid());

-- franjas
drop policy if exists franjas_self_select on public.franjas;
create policy franjas_self_select on public.franjas
  for select using (user_id = auth.uid());

drop policy if exists franjas_self_insert on public.franjas;
create policy franjas_self_insert on public.franjas
  for insert with check (user_id = auth.uid());

drop policy if exists franjas_self_update on public.franjas;
create policy franjas_self_update on public.franjas
  for update using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists franjas_self_delete on public.franjas;
create policy franjas_self_delete on public.franjas
  for delete using (user_id = auth.uid());

-- bitacora
drop policy if exists bitacora_self_select on public.bitacora;
create policy bitacora_self_select on public.bitacora
  for select using (user_id = auth.uid());

drop policy if exists bitacora_self_insert on public.bitacora;
create policy bitacora_self_insert on public.bitacora
  for insert with check (user_id = auth.uid());

drop policy if exists bitacora_self_update on public.bitacora;
create policy bitacora_self_update on public.bitacora
  for update using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists bitacora_self_delete on public.bitacora;
create policy bitacora_self_delete on public.bitacora
  for delete using (user_id = auth.uid());

-- 7) Vista opcional: ratio real promedio por franja (solo limpios) --
create or replace view public.v_ratio_real as
  select user_id, franja_id, franja_nombre,
         count(*) as n,
         round(avg(ratio_real),2) as ratio_real_prom
  from public.bitacora
  where es_limpio = true
    and glucosa_final is not null
    and ratio_real is not null
    and estado is distinct from 'pendiente'
  group by user_id, franja_id, franja_nombre;
