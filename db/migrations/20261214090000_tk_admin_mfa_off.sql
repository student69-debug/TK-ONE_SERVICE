-- TK-ONE (owner, 14 Dec 2026): "ตัดการตั้งค่าของ MFA ของผู้ดูแลระบบออกให้หมด" — undoes 20261210210000_tk_admin_mfa.sql.
-- Admin rights (repair_roles admin, veh_roles admin) count again at a normal sign-in (no aal2 / authenticator code).
-- The two TOTP factors that the TK-ONE screen had enrolled (both on admin accounts: 1 verified, 1 unverified) are removed,
-- so nobody is asked for a code at sign-in any more (mfa_challenges / amr_claims go with them by cascade).
-- Rollback = run 20261210210000_tk_admin_mfa.sql again (admins then enrol a new authenticator; the deleted factors cannot come back).

create or replace function private.repair_has(p_role text)
 returns boolean language sql stable security definer set search_path to ''
as $function$
  select coalesce(private.is_staff() and exists (select 1 from public.repair_roles r
    where r.user_id = auth.uid() and (p_role is null or r.role = p_role or r.role = 'admin')), false) $function$;

create or replace function private.veh_has(p_role text)
 returns boolean language sql stable security definer set search_path to ''
as $function$
  select coalesce(private.is_staff() and exists (select 1 from public.veh_roles r where r.user_id = auth.uid() and r.role = p_role), false) $function$;

delete from auth.mfa_factors f
 where exists (select 1 from public.repair_roles r where r.user_id = f.user_id and r.role = 'admin')
    or exists (select 1 from public.veh_roles v where v.user_id = f.user_id and v.role = 'admin');

-- leftover (applied as tk_admin_mfa_off_leftover): an unverified factor made by a vehicle / repair role holder who is not an admin
delete from auth.mfa_factors f
 where f.status = 'unverified'
   and (exists (select 1 from public.repair_roles r where r.user_id = f.user_id) or exists (select 1 from public.veh_roles v where v.user_id = f.user_id));
