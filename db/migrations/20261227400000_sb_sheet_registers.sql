-- งานสารบรรณ follows the central clerk's sheet (owner, 27 Dec 2026, screenshot of the sheet tabs:
-- บันทึกข้อความ · หนังสือเข้า · คำสั่ง · รับนักเรียน 69 · หนังสือออก · ประกาศ · เกียรติบัตร — "ยึดตามลิงก์นี้"):
--   * a new register 'adm' = รับนักเรียน (its own running number, plain {n} like the sheet)
--   * names as in the sheet: หนังสือรับ -> หนังสือเข้า, หนังสือส่ง -> หนังสือออก
-- Functions are patched in place; every replace must change the text or the migration fails.
alter table public.sb_entries drop constraint if exists sb_entries_reg_check;
alter table public.sb_entries add constraint sb_entries_reg_check check (reg in ('in', 'out', 'order', 'memo', 'ann', 'cert', 'adm'));

create or replace function private.sb_reg_th(p text) returns text language sql immutable set search_path = '' as $$
  select case p when 'in' then 'หนังสือเข้า' when 'out' then 'หนังสือออก' when 'order' then 'คำสั่ง' when 'memo' then 'บันทึกข้อความ'
    when 'ann' then 'ประกาศ' when 'cert' then 'เกียรติบัตร' when 'adm' then 'รับนักเรียน' else p end
$$;

do $m$
declare f text; d text; n text; o text;
begin
  foreach f in array array['public.sb_save(jsonb)', 'public.sb_direct(jsonb)', 'public.sb_settings_set(jsonb)'] loop
    d := pg_get_functiondef(f::regprocedure);
    n := replace(d, '(''in'', ''out'', ''order'', ''memo'', ''ann'', ''cert'')', '(''in'', ''out'', ''order'', ''memo'', ''ann'', ''cert'', ''adm'')');
    n := replace(n, '(''in'', ''out'', ''circ'', ''order'', ''memo'', ''ann'', ''cert'')', '(''in'', ''out'', ''circ'', ''order'', ''memo'', ''ann'', ''cert'', ''adm'')');
    n := replace(n, '^(in|out|order|memo|ann|cert):', '^(in|out|order|memo|ann|cert|adm):');
    if n = d then raise exception 'nothing patched in %', f; end if;
    execute n;
  end loop;
end $m$;

alter table public.sb_settings alter column formats set default
  '{"in":"{n}","out":"ศธ 04314.11/{n}","circ":"ศธ 04314.11/ว{n}","order":"{n}/{y}","memo":"{n}","ann":"{n}/{y}","cert":"{n}-{m}/{y}","adm":"{n}"}';
update public.sb_settings set formats = formats || '{"adm":"{n}"}' where id = 1 and not formats ? 'adm';
