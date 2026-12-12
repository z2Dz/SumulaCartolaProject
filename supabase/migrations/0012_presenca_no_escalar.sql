-- 0012: a presença no Escalar (11/12/2026).
--
--   Quem vai escalar vê quem já está com a presença confirmada na próxima partida (a chegada que o admin marca
--   na aba Presença): um símbolo verde no cartão do atleta e um filtro "Confirmados". A chegada continua só
--   para o admin mexer (obter_chegada); aqui sai só a lista de ids, sem mais nada.
--
-- Rode no SQL Editor do Supabase, depois da 0011. Pode rodar mais de uma vez.

CREATE OR REPLACE FUNCTION public.presenca_proxima_partida() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
    with proxima as (
        select p.id
        from public.partidas p
        where p.status::text in ('agendada', 'em_andamento')
        order by p.data_hora asc nulls last, p.id
        limit 1
    )
    select coalesce(jsonb_agg(distinct s.atleta_id), '[]'::jsonb)
    from proxima x
    join public.sumula s on s.partida_id = x.id
    where s.ordem_chegada is not null
      and auth.uid() is not null;
$$;

ALTER FUNCTION public.presenca_proxima_partida() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.presenca_proxima_partida() FROM PUBLIC;
GRANT ALL ON FUNCTION public.presenca_proxima_partida() TO authenticated;
GRANT ALL ON FUNCTION public.presenca_proxima_partida() TO service_role;
