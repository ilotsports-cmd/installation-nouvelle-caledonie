create extension if not exists pgcrypto;

create table if not exists public.app_secrets (
  id boolean primary key default true,
  code_hash text not null
);

create table if not exists public.dossiers (
  id text primary key,
  payload jsonb not null,
  created_at timestamptz not null default now()
);

alter table public.app_secrets enable row level security;
alter table public.dossiers enable row level security;

revoke all on table public.app_secrets from public, anon, authenticated;
revoke all on table public.dossiers from public, anon, authenticated;

create or replace function public.check_admin_code(p_code text)
returns boolean
language sql
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.app_secrets
    where id = true and code_hash = crypt(coalesce(p_code, ''), code_hash)
  );
$$;

create or replace function public.set_initial_admin_code(p_code text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if length(coalesce(p_code, '')) < 8 then
    raise exception 'Le code administrateur doit contenir au moins 8 caractères.';
  end if;
  if exists (select 1 from public.app_secrets where id = true) then
    raise exception 'Le code administrateur est déjà configuré.';
  end if;
  insert into public.app_secrets(id, code_hash)
  values (true, crypt(p_code, gen_salt('bf')));
end;
$$;

create or replace function public.create_lead(p_payload jsonb)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id text;
begin
  if p_payload is null
    or nullif(trim(p_payload->>'nom'), '') is null
    or nullif(trim(p_payload->>'email'), '') is null then
    raise exception 'Nom et email obligatoires.';
  end if;
  v_id := coalesce(nullif(p_payload->>'id', ''), gen_random_uuid()::text);
  insert into public.dossiers(id, payload)
  values (v_id, p_payload);
  return v_id;
end;
$$;

create or replace function public.list_dossiers(p_code text)
returns setof public.dossiers
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.check_admin_code(p_code) then
    raise exception 'Code administrateur incorrect.';
  end if;
  return query
    select d.id, d.payload, d.created_at
    from public.dossiers d
    order by d.created_at desc;
end;
$$;

create or replace function public.update_dossier(p_code text, p_id text, p_payload jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.check_admin_code(p_code) then
    raise exception 'Code administrateur incorrect.';
  end if;
  update public.dossiers
  set payload = p_payload
  where id = p_id;
  if not found then
    raise exception 'Dossier introuvable.';
  end if;
end;
$$;

create or replace function public.delete_dossier(p_code text, p_id text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.check_admin_code(p_code) then
    raise exception 'Code administrateur incorrect.';
  end if;
  delete from public.dossiers
  where id = p_id;
  if not found then
    raise exception 'Dossier introuvable.';
  end if;
end;
$$;

create or replace function public.change_admin_code(p_code text, p_new_code text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.check_admin_code(p_code) then
    raise exception 'Code administrateur incorrect.';
  end if;
  if length(coalesce(p_new_code, '')) < 8 then
    raise exception 'Le nouveau code doit contenir au moins 8 caractères.';
  end if;
  update public.app_secrets
  set code_hash = crypt(p_new_code, gen_salt('bf'))
  where id = true;
end;
$$;

revoke all on function public.check_admin_code(text) from public, anon, authenticated;
revoke all on function public.set_initial_admin_code(text) from public, anon, authenticated;
revoke all on function public.create_lead(jsonb) from public;
revoke all on function public.list_dossiers(text) from public;
revoke all on function public.update_dossier(text, text, jsonb) from public;
revoke all on function public.delete_dossier(text, text) from public;
revoke all on function public.change_admin_code(text, text) from public;

grant usage on schema public to anon, authenticated;
grant execute on function public.create_lead(jsonb) to anon, authenticated;
grant execute on function public.list_dossiers(text) to anon, authenticated;
grant execute on function public.update_dossier(text, text, jsonb) to anon, authenticated;
grant execute on function public.delete_dossier(text, text) to anon, authenticated;
grant execute on function public.change_admin_code(text, text) to anon, authenticated;
