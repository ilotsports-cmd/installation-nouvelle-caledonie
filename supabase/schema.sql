create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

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
    where id = true and code_hash = extensions.crypt(coalesce(p_code, ''), code_hash)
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
  values (true, extensions.crypt(p_code, extensions.gen_salt('bf')));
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
  set code_hash = extensions.crypt(p_new_code, extensions.gen_salt('bf'))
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

create table if not exists public.client_collection_tokens (
  token_hash text primary key,
  dossier_id text not null references public.dossiers(id) on delete cascade,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);

create table if not exists public.client_documents (
  id uuid primary key default gen_random_uuid(),
  dossier_id text not null references public.dossiers(id) on delete cascade,
  document_id text not null,
  filename text not null,
  content_type text not null,
  size_bytes integer not null,
  content bytea not null,
  created_at timestamptz not null default now()
);

alter table public.client_collection_tokens enable row level security;
alter table public.client_documents enable row level security;

revoke all on table public.client_collection_tokens from public, anon, authenticated;
revoke all on table public.client_documents from public, anon, authenticated;

create index if not exists client_collection_tokens_dossier_idx on public.client_collection_tokens(dossier_id);
create index if not exists client_documents_dossier_idx on public.client_documents(dossier_id);

create or replace function public.create_client_collection(p_code text, p_dossier_id text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_token text;
  v_hash text;
  v_expires timestamptz;
begin
  if not public.check_admin_code(p_code) then
    raise exception 'Code administrateur incorrect.';
  end if;
  if not exists (select 1 from public.dossiers d where d.id = p_dossier_id) then
    raise exception 'Dossier introuvable.';
  end if;
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_hash := encode(extensions.digest(convert_to(v_token, 'UTF8'), 'sha256'), 'hex');
  v_expires := now() + interval '7 days';
  delete from public.client_collection_tokens where dossier_id = p_dossier_id;
  insert into public.client_collection_tokens(token_hash, dossier_id, expires_at)
  values (v_hash, p_dossier_id, v_expires);
  return jsonb_build_object('token', v_token, 'expires_at', v_expires);
end;
$$;

create or replace function public.get_client_collection(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_hash text;
  v_dossier_id text;
  v_expires timestamptz;
  v_payload jsonb;
  v_files jsonb;
begin
  if p_token is null or length(p_token) < 32 then
    raise exception 'Lien invalide ou expiré.';
  end if;
  v_hash := encode(extensions.digest(convert_to(p_token, 'UTF8'), 'sha256'), 'hex');
  select c.dossier_id, c.expires_at
  into v_dossier_id, v_expires
  from public.client_collection_tokens c
  where c.token_hash = v_hash and c.expires_at > now();
  if not found then
    raise exception 'Lien invalide ou expiré.';
  end if;
  select d.payload into v_payload from public.dossiers d where d.id = v_dossier_id;
  if not found then
    raise exception 'Lien invalide ou expiré.';
  end if;
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'document_id', f.document_id,
        'filename', f.filename,
        'size_bytes', f.size_bytes,
        'created_at', f.created_at
      ) order by f.created_at
    ),
    '[]'::jsonb
  )
  into v_files
  from public.client_documents f
  where f.dossier_id = v_dossier_id;
  return jsonb_build_object(
    'expires_at', v_expires,
    'documents', case
      when jsonb_typeof(v_payload->'documents') = 'array' then v_payload->'documents'
      else '[]'::jsonb
    end,
    'files', v_files
  );
end;
$$;

create or replace function public.upload_client_document(
  p_token text,
  p_document_id text,
  p_filename text,
  p_content_type text,
  p_content_base64 text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_hash text;
  v_dossier_id text;
  v_payload jsonb;
  v_content bytea;
  v_size integer;
  v_filename text;
  v_type text;
  v_file_id uuid;
begin
  if p_token is null or length(p_token) < 32 then
    raise exception 'Lien invalide ou expiré.';
  end if;
  v_hash := encode(extensions.digest(convert_to(p_token, 'UTF8'), 'sha256'), 'hex');
  select c.dossier_id into v_dossier_id
  from public.client_collection_tokens c
  where c.token_hash = v_hash and c.expires_at > now();
  if not found then
    raise exception 'Lien invalide ou expiré.';
  end if;
  select d.payload into v_payload from public.dossiers d where d.id = v_dossier_id;
  if not found then
    raise exception 'Lien invalide ou expiré.';
  end if;
  if p_document_id is null or length(trim(p_document_id)) = 0 or length(p_document_id) > 100 then
    raise exception 'Pièce invalide.';
  end if;
  if p_document_id <> 'autre' and not exists (
    select 1
    from jsonb_array_elements(
      case
        when jsonb_typeof(v_payload->'documents') = 'array' then v_payload->'documents'
        else '[]'::jsonb
      end
    ) as docs(doc)
    where doc->>'id' = p_document_id
  ) then
    raise exception 'Pièce inconnue.';
  end if;
  v_filename := left(trim(coalesce(p_filename, 'document')), 255);
  if v_filename = '' then
    v_filename := 'document';
  end if;
  v_type := lower(trim(coalesce(p_content_type, '')));
  if v_type = 'image/jpg' then
    v_type := 'image/jpeg';
  end if;
  if v_type not in ('application/pdf', 'image/jpeg', 'image/png') then
    raise exception 'Format non autorisé. Utilisez PDF, JPG ou PNG.';
  end if;
  if p_content_base64 is null or length(p_content_base64) > 4500000 then
    raise exception 'Fichier trop volumineux. Maximum 3 Mo.';
  end if;
  begin
    v_content := decode(regexp_replace(p_content_base64, '[[:space:]]', '', 'g'), 'base64');
  exception
    when others then
      raise exception 'Contenu du fichier invalide.';
  end;
  v_size := octet_length(v_content);
  if v_size <= 0 or v_size > 3145728 then
    raise exception 'Fichier trop volumineux. Maximum 3 Mo.';
  end if;
  if v_type = 'application/pdf' and substring(v_content from 1 for 5) <> decode('255044462d', 'hex') then
    raise exception 'Le contenu du PDF est invalide.';
  elsif v_type = 'image/jpeg' and substring(v_content from 1 for 3) <> decode('ffd8ff', 'hex') then
    raise exception 'Le contenu de l’image JPEG est invalide.';
  elsif v_type = 'image/png' and substring(v_content from 1 for 8) <> decode('89504e470d0a1a0a', 'hex') then
    raise exception 'Le contenu de l’image PNG est invalide.';
  end if;
  insert into public.client_documents(
    dossier_id, document_id, filename, content_type, size_bytes, content
  )
  values (v_dossier_id, p_document_id, v_filename, v_type, v_size, v_content)
  returning id into v_file_id;
  if p_document_id <> 'autre' then
    update public.dossiers d
    set payload = jsonb_set(
      d.payload,
      '{documents}',
      (
        select coalesce(
          jsonb_agg(
            case
              when doc->>'id' = p_document_id then jsonb_set(doc, '{statut}', '"recu"'::jsonb)
              else doc
            end order by ord
          ),
          '[]'::jsonb
        )
        from jsonb_array_elements(
          case
            when jsonb_typeof(d.payload->'documents') = 'array' then d.payload->'documents'
            else '[]'::jsonb
          end
        ) with ordinality as docs(doc, ord)
      ),
      true
    )
    where d.id = v_dossier_id;
  end if;
  return jsonb_build_object(
    'id', v_file_id,
    'document_id', p_document_id,
    'filename', v_filename,
    'size_bytes', v_size
  );
end;
$$;

create or replace function public.list_client_documents(p_code text, p_dossier_id text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_result jsonb;
begin
  if not public.check_admin_code(p_code) then
    raise exception 'Code administrateur incorrect.';
  end if;
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', f.id,
        'document_id', f.document_id,
        'filename', f.filename,
        'content_type', f.content_type,
        'size_bytes', f.size_bytes,
        'created_at', f.created_at
      ) order by f.created_at desc
    ),
    '[]'::jsonb
  )
  into v_result
  from public.client_documents f
  where f.dossier_id = p_dossier_id;
  return v_result;
end;
$$;

create or replace function public.download_client_document(p_code text, p_file_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_filename text;
  v_content_type text;
  v_content bytea;
begin
  if not public.check_admin_code(p_code) then
    raise exception 'Code administrateur incorrect.';
  end if;
  select f.filename, f.content_type, f.content
  into v_filename, v_content_type, v_content
  from public.client_documents f
  where f.id = p_file_id;
  if not found then
    raise exception 'Fichier introuvable.';
  end if;
  return jsonb_build_object(
    'filename', v_filename,
    'content_type', v_content_type,
    'content_base64', replace(replace(encode(v_content, 'base64'), E'\n', ''), E'\r', '')
  );
end;
$$;

create or replace function public.delete_client_document(p_code text, p_file_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_dossier_id text;
  v_document_id text;
begin
  if not public.check_admin_code(p_code) then
    raise exception 'Code administrateur incorrect.';
  end if;
  delete from public.client_documents f
  where f.id = p_file_id
  returning f.dossier_id, f.document_id into v_dossier_id, v_document_id;
  if not found then
    raise exception 'Fichier introuvable.';
  end if;
  update public.dossiers d
  set payload = jsonb_set(
    d.payload,
    '{documents}',
    (
      select coalesce(
        jsonb_agg(
          case
            when doc->>'id' = v_document_id
              and doc->>'statut' = 'recu'
              and not exists (
                select 1
                from public.client_documents f
                where f.dossier_id = d.id
                  and f.document_id = v_document_id
              )
            then jsonb_set(doc, '{statut}', '"a_preparer"'::jsonb)
            else doc
          end order by ord
        ),
        '[]'::jsonb
      )
      from jsonb_array_elements(
        case
          when jsonb_typeof(d.payload->'documents') = 'array' then d.payload->'documents'
          else '[]'::jsonb
        end
      ) with ordinality as docs(doc, ord)
    ),
    true
  )
  where d.id = v_dossier_id;
  return jsonb_build_object('deleted', true);
end;
$$;

revoke all on function public.create_client_collection(text, text) from public, anon, authenticated;
revoke all on function public.get_client_collection(text) from public, anon, authenticated;
revoke all on function public.upload_client_document(text, text, text, text, text) from public, anon, authenticated;
revoke all on function public.list_client_documents(text, text) from public, anon, authenticated;
revoke all on function public.download_client_document(text, uuid) from public, anon, authenticated;
revoke all on function public.delete_client_document(text, uuid) from public, anon, authenticated;

grant execute on function public.create_client_collection(text, text) to anon, authenticated;
grant execute on function public.get_client_collection(text) to anon, authenticated;
grant execute on function public.upload_client_document(text, text, text, text, text) to anon, authenticated;
grant execute on function public.list_client_documents(text, text) to anon, authenticated;
grant execute on function public.download_client_document(text, uuid) to anon, authenticated;
grant execute on function public.delete_client_document(text, uuid) to anon, authenticated;
