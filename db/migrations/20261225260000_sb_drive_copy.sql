-- TK ONE · สารบรรณ: Drive copy of finished memos (25 Dec 2026)
-- A finished (done) memo is drawn as a PDF in the browser and saved as sb-files/<id>/memo.pdf
-- (one file per memo, replaced when sent again). The shared Drive retry (every 15 min) copies it to
-- สารบรรณ folder: งานสารบรรณ/<พ.ศ.>/บันทึกข้อความ/<เลข 4 หลัก>_<เรื่อง>.pdf (replaced, not numbered).
-- Only memo.pdf is copied; attachments and signature pictures stay in the bucket.
-- drive_sync_target / drive_retry_list are shared with other sites: this migration only ADDS a branch /
-- a bucket name through a checked replace, nothing else in them changes.

-- 1) who may save memo.pdf: the memo is done and the caller is its owner, clerk, director, or a TK admin
create or replace function private.sb_upload_ok(p_name text) returns boolean language plpgsql stable security definer set search_path = '' as $f$
declare v_id uuid := private.as_uuid(split_part(p_name, '/', 1)); v_f text := split_part(p_name, '/', 2); v_d public.sb_docs; v_uid uuid := auth.uid();
begin
  if v_id is null or split_part(p_name, '/', 3) <> '' then return false; end if;
  if v_f <> 'memo.pdf' and v_f !~ '^(att|sign-own|sign-head|sign-dep|sign-dir)-[A-Za-z0-9._-]{1,100}$' then return false; end if;
  if not coalesce(private.is_staff(), false) then return false; end if;
  if (select count(*) from storage.objects o where o.bucket_id = 'sb-files' and o.owner_id = v_uid::text and o.created_at > now() - interval '1 day') >= 60 then return false; end if;
  select * into v_d from public.sb_docs d where d.id = v_id;
  if not found then return false; end if;   -- the draft is saved first
  if v_f = 'memo.pdf' then
    return v_d.status = 'done' and (v_d.owner_id = v_uid or coalesce(v_d.clerk_id = v_uid, false) or coalesce(v_d.director_id = v_uid, false)
      or private.sb_role('clerk') or private.sb_role('director') or private.sb_role('admin'));
  end if;
  if v_f ~ '^(att|sign-own)-' then return v_d.owner_id = v_uid and v_d.status = 'draft'; end if;
  if v_f ~ '^sign-head-' then return v_d.status = 'head' and v_d.head_id = v_uid; end if;
  if v_f ~ '^sign-dep-' then return v_d.status = 'deputy' and v_d.deputy_id = v_uid; end if;
  return v_d.status = 'director' and private.sb_role('director');
end $f$;
revoke all on function private.sb_upload_ok(text) from public, anon;
grant execute on function private.sb_upload_ok(text) to authenticated;

-- sending again replaces memo.pdf (upsert = update of the same object)
drop policy if exists "sb memo pdf replace" on storage.objects;
create policy "sb memo pdf replace" on storage.objects for update to authenticated
  using (bucket_id = 'sb-files' and split_part(name, '/', 2) = 'memo.pdf' and private.sb_upload_ok(name))
  with check (bucket_id = 'sb-files' and split_part(name, '/', 2) = 'memo.pdf' and private.sb_upload_ok(name));

-- 2) Drive target + retry list (checked, additive)
do $do$
declare d text; n text;
begin
  d := pg_get_functiondef('public.drive_sync_target(text,text)'::regprocedure);
  if strpos(d, 'p_bucket = ''sb-files''') = 0 then
    if (length(d) - length(replace(d, E'  end if;\nend $function$', ''))) / length(E'  end if;\nend $function$') <> 1 then
      raise exception 'drive_sync_target: end anchor not found once'; end if;
    n := replace(d, E'  end if;\nend $function$', $b$  elsif p_bucket = 'sb-files' then
    if split_part(p_path, '/', 2) <> 'memo.pdf' then return; end if;
    select x.doc_year, x.doc_seq, x.subject, x.status into c from public.sb_docs x where x.id::text = split_part(p_path, '/', 1) and x.kind = 'memo';
    if not found or c.status <> 'done' or c.doc_seq is null then return; end if;
    return query select 'งานสารบรรณ', c.doc_year::text, 'บันทึกข้อความ',
      lpad(c.doc_seq::text, 4, '0') || '_' || left(btrim(regexp_replace(c.subject, '[\\/:*?"<>|\r\n]+', ' ', 'g')), 80) || '.pdf', false;
  end if;
end $function$$b$);
    execute n;
  end if;

  d := pg_get_functiondef('private.drive_retry_list(integer)'::regprocedure);
  if strpos(d, '''sb-files''') = 0 then
    if (length(d) - length(replace(d, '''repair-files'',', ''))) / length('''repair-files'',') <> 1 then
      raise exception 'drive_retry_list: anchor not found once'; end if;
    execute replace(d, '''repair-files'',', '''repair-files'',''sb-files'',');
  end if;
end $do$;
