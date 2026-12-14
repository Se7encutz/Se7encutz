-- Se7encutz online boeken: plak dit als NIEUWE query in Supabase SQL Editor en druk Run.
-- Deze uitbreiding bouwt voort op de tabellen appointments en blocked_slots die al bestaan.

-- Maak beheerpolicies herhaalbaar (alleen ingelogde eigenaar mag afspraken en blokkades beheren).
drop policy if exists "Owner manages appointments" on public.appointments;
create policy "Owner manages appointments"
on public.appointments for all to authenticated
using ((auth.jwt() ->> 'email') = 'Adar.seven2011@icloud.com')
with check ((auth.jwt() ->> 'email') = 'Adar.seven2011@icloud.com');

drop policy if exists "Owner manages blocked slots" on public.blocked_slots;
create policy "Owner manages blocked slots"
on public.blocked_slots for all to authenticated
using ((auth.jwt() ->> 'email') = 'Adar.seven2011@icloud.com')
with check ((auth.jwt() ->> 'email') = 'Adar.seven2011@icloud.com');

-- Klanten kunnen alleen via deze RPC de vrije tijden ophalen; tabellen zelf blijven afgeschermd.
create or replace function public.get_available_slots(p_appointment_date date)
returns table(start_time time)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_appointment_date < current_date or extract(dow from p_appointment_date) = 0 then
    return;
  end if;
  return query
  select s.slot
  from (values
    (time '17:00'),(time '17:45'),(time '18:30'),(time '19:15'),
    (time '20:00'),(time '20:45'),(time '21:30'),(time '22:15')
  ) as s(slot)
  where not exists (
    select 1 from public.appointments a
    where a.appointment_date = p_appointment_date
      and a.start_time = s.slot and a.status = 'booked'
  )
  and not exists (
    select 1 from public.blocked_slots b
    where b.slot_date = p_appointment_date and b.start_time = s.slot
  )
  order by s.slot;
end;
$$;

-- Boek veilig: twee klanten kunnen niet tegelijk hetzelfde tijdstip vastleggen.
create or replace function public.book_appointment(
  p_customer_name text,
  p_phone text,
  p_service text,
  p_appointment_date date,
  p_start_time time
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare new_id uuid;
begin
  if p_customer_name is null or length(trim(p_customer_name)) = 0
     or p_phone is null or length(trim(p_phone)) = 0
     or p_service not in ('Heren knippen','Knippen + baard','Contouren') then
    raise exception 'Vul naam, telefoonnummer en een geldige behandeling in.';
  end if;
  if p_appointment_date < current_date or extract(dow from p_appointment_date) = 0 then
    raise exception 'Deze datum is niet beschikbaar.';
  end if;
  if p_start_time not in (time '17:00',time '17:45',time '18:30',time '19:15',
                          time '20:00',time '20:45',time '21:30',time '22:15') then
    raise exception 'Dit tijdstip is niet beschikbaar.';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtext(p_appointment_date::text || p_start_time::text)
  );

  if exists (select 1 from public.blocked_slots b
             where b.slot_date=p_appointment_date and b.start_time=p_start_time) then
    raise exception 'Dit tijdstip is geblokkeerd.';
  end if;
  if exists (select 1 from public.appointments a
             where a.appointment_date=p_appointment_date
               and a.start_time=p_start_time and a.status='booked') then
    raise exception 'Dit tijdstip is net door iemand anders geboekt. Kies een ander tijdstip.';
  end if;

  insert into public.appointments(customer_name,phone,service,appointment_date,start_time,duration_minutes,status)
  values(trim(p_customer_name),trim(p_phone),p_service,p_appointment_date,p_start_time,45,'booked')
  returning id into new_id;
  return new_id;
end;
$$;

revoke all on function public.get_available_slots(date) from public;
grant execute on function public.get_available_slots(date) to anon, authenticated;
revoke all on function public.book_appointment(text,text,text,date,time) from public;
grant execute on function public.book_appointment(text,text,text,date,time) to anon, authenticated;
