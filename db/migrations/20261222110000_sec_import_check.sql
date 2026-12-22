-- นำเข้ารถ: ตรวจก่อนลงข้อมูล (owner, 22 Dec 2026: "รายการที่มีครูเจ้าของแจ้งยกเลิกแล้ว และที่มีครูลงทะเบียนเข้ามาใหม่ให้ตรวจก่อนจะลงข้อมูล").
-- The import of 22 Dec 10:38 re-added 5 cars their teachers had cancelled ("เลิกใช้"), because the old check only looked at live rows.
-- sec_import(p_rows, p_dry): p_dry = true only counts (preview, nothing written).
--   · a plate whose latest row is retired / rejected (teacher cancelled or head refused) is skipped → "cancelled" (+ the file's plate text)
--   · a car the teacher registered themself (source self): phone is filled only when empty, never overwritten → "self_kept"
drop function if exists public.sec_import(jsonb);
create or replace function public.sec_import(p_rows jsonb, p_dry boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; v_norm text; v_prov text; v_kind text; v_owner uuid; v_n int; v_add int := 0; v_exist int := 0; v_bad int := 0; v_match int := 0;
  v_sticker int; v_key text; v_ph text; v_phset int := 0; v_k int; v_cancel int := 0; v_cplates jsonb := '[]'; v_self int := 0; x public.sec_vehicles;
begin
  if not private.sec_admin() then raise exception 'เฉพาะผู้ดูแลงานรักษาความปลอดภัย' using errcode = '42501'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 2000 then raise exception 'ไม่เกิน 2,000 แถว'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_norm := private.sec_plate_norm(r ->> 'plate'); v_prov := trim(coalesce(r ->> 'province', '')); v_kind := r ->> 'kind';
    v_ph := private.sec_phone(r ->> 'phone');
    if not private.sec_plate_ok(v_norm) or not (v_prov = any(private.sec_provinces())) or v_kind not in ('car', 'moto')
       or char_length(coalesce(r ->> 'name', '')) not between 1 and 100 then v_bad := v_bad + 1; continue; end if;
    select * into x from public.sec_vehicles v where v.plate_norm = v_norm and v.province = v_prov and v.status not in ('rejected', 'retired')
      order by v.created_at desc limit 1;
    if found then
      v_exist := v_exist + 1;
      if v_ph is not null and x.phone is distinct from v_ph then
        if x.source = 'self' and x.phone is not null then v_self := v_self + 1;
        else
          v_phset := v_phset + 1;
          if not p_dry then update public.sec_vehicles v set phone = v_ph where v.id = x.id; end if;
        end if;
      end if;
      continue;
    end if;
    if exists (select 1 from public.sec_vehicles v where v.plate_norm = v_norm and v.province = v_prov and v.status in ('rejected', 'retired')) then
      v_cancel := v_cancel + 1; v_cplates := v_cplates || to_jsonb(left(trim(r ->> 'plate'), 20) || ' ' || v_prov); continue;
    end if;
    v_key := private.repair_name_key(r ->> 'name'); v_owner := null;
    select count(*), min(p.id::text)::uuid into v_n, v_owner from public.profiles p
      where p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive') and private.repair_name_key(p.name) = v_key and v_key <> '';
    if v_n <> 1 then v_owner := null; else v_match := v_match + 1; end if;
    v_sticker := case when coalesce(r ->> 'sticker', '') ~ '^[0-9]{1,5}$' and (r ->> 'sticker')::int > 0 then (r ->> 'sticker')::int end;
    if not p_dry then
      insert into public.sec_vehicles (owner_user, owner_name, dept, kind, plate_text, plate_norm, province, sticker_no, phone, status, source, by_user, by_name,
        decided_by, decided_name, decided_at)
      values (v_owner, left(trim(r ->> 'name'), 100), left(nullif(trim(r ->> 'dept'), ''), 100), v_kind, left(trim(r ->> 'plate'), 20), v_norm, v_prov, v_sticker, v_ph,
        'active', 'import', auth.uid(), private.sec_actor(), auth.uid(), private.sec_actor(), now());
    end if;
    v_add := v_add + 1;
    if v_ph is not null then v_phset := v_phset + 1; end if;
  end loop;
  return jsonb_build_object('dry', p_dry, 'added', v_add, 'existing', v_exist, 'bad', v_bad, 'matched', v_match, 'phones', v_phset,
    'cancelled', v_cancel, 'cancelled_plates', v_cplates, 'self_kept', v_self);
end $$;
revoke all on function public.sec_import(jsonb, boolean) from public, anon;
grant execute on function public.sec_import(jsonb, boolean) to authenticated;
