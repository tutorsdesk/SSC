-- Tutor's Desk — bKash replay guard.
-- Lets the "bkash" edge function claim a TrxID exactly once, so a single
-- successful payment cannot be verified repeatedly to extend pro_until.

alter table public.bkash_payments
  add column if not exists status text not null default 'pending';

alter table public.bkash_payments
  add column if not exists credited_at timestamptz;

alter table public.bkash_payments
  drop constraint if exists bkash_payments_status_check;
alter table public.bkash_payments
  add constraint bkash_payments_status_check
  check (status in ('pending', 'credited'));

-- Every row that existed before this guard is treated as already credited.
-- Re-verifying an old TrxID must not grant Pro a second time.
update public.bkash_payments
   set status = 'credited',
       credited_at = coalesce(credited_at, created_at)
 where credited_at is null
   and status = 'pending';

create index if not exists bkash_payments_user_status_idx
  on public.bkash_payments (user_id, status);
