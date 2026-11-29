begin;

-- Older admin forms saved the selected end date at midnight. Preserve that
-- selected calendar date while making it valid through the end of the day.
update public.promotions
set valid_until = (
  (
    (valid_until at time zone 'Asia/Kolkata')::date + 1
  )::timestamp - interval '1 microsecond'
) at time zone 'Asia/Kolkata'
where valid_until is not null
  and (valid_until at time zone 'Asia/Kolkata')::time = time '00:00:00';

create or replace function public.normalize_promotion_validity_dates()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.valid_until is not null
     and (new.valid_until at time zone 'Asia/Kolkata')::time = time '00:00:00' then
    new.valid_until := (
      (
        (new.valid_until at time zone 'Asia/Kolkata')::date + 1
      )::timestamp - interval '1 microsecond'
    ) at time zone 'Asia/Kolkata';
  end if;

  if new.valid_from is not null
     and new.valid_until is not null
     and (new.valid_from at time zone 'Asia/Kolkata')::date
       > (new.valid_until at time zone 'Asia/Kolkata')::date then
    raise exception using
      errcode = '22007',
      message = 'promotion_valid_until_before_valid_from';
  end if;

  return new;
end;
$$;

drop trigger if exists trg_promotions_validity_dates on public.promotions;
create trigger trg_promotions_validity_dates
before insert or update on public.promotions
for each row execute function public.normalize_promotion_validity_dates();

revoke all on function public.normalize_promotion_validity_dates()
  from public, anon, authenticated;

commit;
