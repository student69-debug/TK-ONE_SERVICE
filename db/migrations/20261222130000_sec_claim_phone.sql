-- "นี่คือรถของฉัน" ต้องใส่เบอร์โทร (owner, 22 Dec 2026: "ตอนยืนยัน นี่คือรถฉันให้ใสเบอร์โทนด้วย").
-- The claimer's phone waits in claim_phone (read by the claimer and security through the table's RLS) and becomes the car's phone when the head confirms.
-- Required from 20261222131000 (after the site sends it).
alter table public.sec_vehicles add column if not exists claim_phone text;
alter table public.sec_vehicles drop constraint if exists sec_vehicles_claim_phone_check;
alter table public.sec_vehicles add constraint sec_vehicles_claim_phone_check check (claim_phone is null or claim_phone ~ '^0[0-9]{9}$');
grant select (claim_phone) on public.sec_vehicles to authenticated;

drop function if exists public.sec_vehicle_claim(text, text);
create function public.sec_vehicle_claim(p_plate text, p_province text, p_phone text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare v_norm text := private.sec_plate_norm(p_plate); x public.sec_vehicles; v_phone text := private.sec_phone(p_phone);
begin
  if not private.is_staff() then raise exception 'เฉพาะบุคลากร' using errcode = '42501'; end if;
  if nullif(trim(coalesce(p_phone, '')), '') is not null and v_phone is null then raise exception 'เบอร์โทรต้องเป็นตัวเลข 10 หลัก ขึ้นต้นด้วย 0'; end if;
  select * into x from public.sec_vehicles v where v.plate_norm = v_norm and v.province = trim(coalesce(p_province, ''))
    and v.status not in ('rejected', 'retired') for update;
  if not found then return 'not_found'; end if;
  if x.owner_user = auth.uid() then
    if v_phone is not null and x.phone is distinct from v_phone then update public.sec_vehicles v set phone = v_phone where v.id = x.id; end if;
    return 'mine';
  end if;
  if x.owner_user is not null then return 'owned'; end if;
  if x.claim_user is not null and x.claim_user <> auth.uid() then return 'claimed'; end if;
  update public.sec_vehicles v set claim_user = auth.uid(), claim_name = private.sec_actor(), claim_at = now(), claim_phone = v_phone where v.id = x.id;
  perform private.sec_notify(private.sec_people('head'), 'มีผู้ขอยืนยันเป็นเจ้าของรถ', x.plate_text || ' ' || x.province, '#/repair/sec/all?st=claim', 'sec-veh-claim');
  return 'ok';
end $$;
revoke all on function public.sec_vehicle_claim(text, text, text) from public, anon;
grant execute on function public.sec_vehicle_claim(text, text, text) to authenticated;

-- head confirms → the claimer's phone becomes the car's phone; refusing clears it
do $m$ declare d text; begin
  d := pg_get_functiondef('public.sec_vehicle_decide(uuid, text, text)'::regprocedure);
  if position('claim_phone' in d) > 0 then return; end if;
  d := replace(d, 'set owner_user = claim_user, owner_name = claim_name, claim_user = null,',
                  'set owner_user = claim_user, owner_name = claim_name, phone = coalesce(claim_phone, phone), claim_phone = null, claim_user = null,');
  d := replace(d, 'set claim_user = null, claim_name = null, claim_at = null, decide_note = v_note where id = p_id;',
                  'set claim_user = null, claim_name = null, claim_at = null, claim_phone = null, decide_note = v_note where id = p_id;');
  if (length(d) - length(replace(d, 'claim_phone', ''))) / length('claim_phone') <> 3 then raise exception 'patch points not found'; end if;
  execute d;
end $m$;
