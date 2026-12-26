-- Rode no SQL Editor do Supabase (uma vez), DEPOIS da 004.
-- Evita pedidos falsos: sem limite, uma pessoa podia reservar todo o estoque por 48 h sem pagar.
-- Regras: até 3 pedidos em aberto por telefone, até 20 pedidos no site a cada 10 minutos
-- e, no máximo, 10 unidades de cada item por pedido.

create index if not exists orders_created_idx on public.orders (created_at desc);

create or replace function public.limitar_pedidos() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_phone text := right(regexp_replace(new.customer_phone, '\D', '', 'g'), 11);
begin
  -- Um pedido por vez passa por esta conferência, para dois envios simultâneos não furarem o limite.
  perform pg_advisory_xact_lock(hashtext('limitar_pedidos'));
  if (select count(*) from orders
       where status = 'received'
         and right(regexp_replace(customer_phone, '\D', '', 'g'), 11) = v_phone) >= 3 then
    raise exception 'MUITOS_PEDIDOS';
  end if;
  if (select count(*) from orders where created_at > now() - interval '10 minutes') >= 20 then
    raise exception 'MUITOS_PEDIDOS';
  end if;
  return new;
end $$;
revoke all on function public.limitar_pedidos() from public, anon, authenticated;

drop trigger if exists orders_limite on public.orders;
create trigger orders_limite before insert on public.orders
  for each row execute function public.limitar_pedidos();

create or replace function public.limitar_itens() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.qty > 10 then raise exception 'ITENS_INVALIDOS'; end if;
  return new;
end $$;
revoke all on function public.limitar_itens() from public, anon, authenticated;

drop trigger if exists order_items_limite on public.order_items;
create trigger order_items_limite before insert on public.order_items
  for each row execute function public.limitar_itens();
