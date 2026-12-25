-- Rollback of 20261225260000_sb_drive_copy: memo.pdf no longer allowed, sb-files out of the Drive target / retry list.
create or replace function private.sb_upload_ok(p_name text) returns boolean language plpgsql stable security definer set search_path = '' as $f$
declare v_id uuid := private.as_uuid(split_part(p_name, '/', 1)); v_f text := split_part(p_name, '/', 2); v_d public.sb_docs; v_uid uuid := auth.uid();
begin
  if v_id is null or v_f !~ '^(att|sign-own|sign-head|sign-dep|sign-dir)-[A-Za-z0-9._-]{1,100}$' or split_part(p_name, '/', 3) <> '' then return false; end if;
  if not coalesce(private.is_staff(), false) then return false; end if;
  if (select count(*) from storage.objects o where o.bucket_id = 'sb-files' and o.owner_id = v_uid::text and o.created_at > now() - interval '1 day') >= 60 then return false; end if;
  select * into v_d from public.sb_docs d where d.id = v_id;
  if not found then return false; end if;
  if v_f ~ '^(att|sign-own)-' then return v_d.owner_id = v_uid and v_d.status = 'draft'; end if;
  if v_f ~ '^sign-head-' then return v_d.status = 'head' and v_d.head_id = v_uid; end if;
  if v_f ~ '^sign-dep-' then return v_d.status = 'deputy' and v_d.deputy_id = v_uid; end if;
  return v_d.status = 'director' and private.sb_role('director');
end $f$;
drop policy if exists "sb memo pdf replace" on storage.objects;
do $do$
declare d text; i int; j int;
begin
  d := pg_get_functiondef('public.drive_sync_target(text,text)'::regprocedure);
  i := strpos(d, E'  elsif p_bucket = ''sb-files'' then');
  if i > 0 then
    j := strpos(substr(d, i), E'  end if;\nend $function$');
    execute substr(d, 1, i - 1) || substr(d, i + j - 1);
  end if;
  d := pg_get_functiondef('private.drive_retry_list(integer)'::regprocedure);
  if strpos(d, '''sb-files'',') > 0 then execute replace(d, '''sb-files'',', ''); end if;
end $do$;
