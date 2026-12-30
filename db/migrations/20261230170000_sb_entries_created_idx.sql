-- Speed (owner, 30 Dec 2026: "รับข้อเสนอความเร็ว"): saraban.js loads the newest 1,500 entries ordered by created_at.
-- Only 2 entries exist today, so the planned server-side search is postponed (build it when the register passes ~1,000 entries);
-- this index keeps that newest-first read fast as the register grows. sb_routes(entry_id) is already covered by its primary key.
create index if not exists sb_entries_created on public.sb_entries (created_at desc);
