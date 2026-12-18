-- Run after every migration (read-only). PostgREST retries a request whose function raises errcode 40001
-- (serialization_failure) — forever if the condition never changes. 15–17 Dec 2026 one such request held the shared
-- database's CPU at 100% for two days. Refuse with PT409 (HTTP 409) instead. Expected result: 0 rows.
select n.nspname || '.' || p.proname as function_raising_40001
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname in ('public', 'private', 'integration') and p.prosrc ~ '40001';
