-- 0011: patrimônio de verdade, igual ao Rivvals (11/12/2026).
--
--   Antes todo mundo tinha sempre R$ 100,00 para escalar. Agora o patrimônio começa em R$ 100,00 e, depois de
--   cada rodada, soma a valorização (ou desvalorização) dos atletas que a pessoa escalou nela (o técnico não
--   conta: ele não custa nada), sempre entre R$ 80,00 e R$ 125,00. É o limite para escalar.
--
--   A conta é feita no app (Models/Patrimonio.cs), com a mesma regra de preço dos atletas (Models/Valorizacao.cs),
--   para a regra continuar num lugar só. O banco só passa a devolver:
--     - mercado_atletas: "partidas", o id da partida de cada pontuação do "historico" (mesma ordem);
--     - patrimonio_escalacoes(): quem cada um escalou em cada rodada que contou (a torcida_rodadas, que já guarda isso).
--
-- Rode no SQL Editor do Supabase, depois da 0010. Pode rodar mais de uma vez. Nada é apagado nem muda de valor.

CREATE OR REPLACE FUNCTION public.mercado_atletas() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
    with atual as (
        select m.id, (m.status::text = 'finalizada') as finalizada
        from public.partidas m
        where coalesce(m.conta_cartola, false)
          and m.status::text <> 'cancelada'
        order by m.data_hora desc nulls last, m.id desc
        limit 1
    )
    select coalesce(jsonb_agg(x.item order by x.nome), '[]'::jsonb)
    from (
        select
            a.nome,
            jsonb_build_object(
                'id',            a.id,
                'nome',          a.nome,
                'foto_url',      a.foto_url,
                'posicoes',      to_jsonb(a.posicoes),
                'valor_inicial', a.valor_inicial,
                'historico',     coalesce((
                    select jsonb_agg(p.pontos order by m.data_hora, m.id)
                    from public.pontos_atleta_partida p
                    join public.partidas m on m.id = p.partida_id
                    where p.atleta_id = a.id
                      and m.status = 'finalizada'
                ), '[]'::jsonb),
                -- 0011: a partida de cada pontuação do historico (mesma consulta, mesma ordem)
                'partidas',      coalesce((
                    select jsonb_agg(m.id order by m.data_hora, m.id)
                    from public.pontos_atleta_partida p
                    join public.partidas m on m.id = p.partida_id
                    where p.atleta_id = a.id
                      and m.status = 'finalizada'
                ), '[]'::jsonb),
                'pontos_rodada', (
                    select max(p.pontos)
                    from atual t
                    join public.pontos_atleta_partida p on p.partida_id = t.id and p.atleta_id = a.id
                    join public.sumula s on s.id = p.sumula_id
                    where t.finalizada and s.presente
                )
            ) as item
        from public.atletas a
        where a.ativo
          and auth.uid() is not null
    ) x;
$$;

ALTER FUNCTION public.mercado_atletas() OWNER TO postgres;


-- Quem cada um escalou em cada rodada que contou, da mais antiga para a mais nova.
-- [{ "usuario_id", "partida_id", "atletas": [...], "tecnico_id" }]
CREATE OR REPLACE FUNCTION public.patrimonio_escalacoes() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
    select coalesce(jsonb_agg(jsonb_build_object(
               'usuario_id', t.usuario_id,
               'partida_id', t.partida_id,
               'atletas',    to_jsonb(t.atletas),
               'tecnico_id', t.tecnico_id)
             order by p.data_hora nulls last, p.id), '[]'::jsonb)
    from public.torcida_rodadas t
    join public.partidas p on p.id = t.partida_id
    where t.valida
      and p.status::text = 'finalizada'
      and auth.uid() is not null;
$$;

ALTER FUNCTION public.patrimonio_escalacoes() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.patrimonio_escalacoes() FROM PUBLIC;
GRANT ALL ON FUNCTION public.patrimonio_escalacoes() TO authenticated;
GRANT ALL ON FUNCTION public.patrimonio_escalacoes() TO service_role;
