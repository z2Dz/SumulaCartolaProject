-- 0009: vitórias, empates e derrotas de cada atleta na TEMPORADA (não só nos jogos com súmula no app).
--
-- A função "estatisticas" (0003) só enxerga as partidas finalizadas no app. Em 2026, por exemplo, são 9 jogos no app
-- e 36 lançados no papel (Temporada). Os jogos do papel guardam o lado de cada atleta e os gols, então o placar sai
-- da soma: gols do lado + gols contra do outro lado. Jogos digitados só como total (temporada_totais) não têm
-- placar e ficam de fora.
--
-- Rode no SQL Editor do Supabase. Pode rodar mais de uma vez.

create or replace function public.temporada_resultados(p_ano integer)
returns table(atleta_id uuid, jogos integer, vitorias integer, empates integer, derrotas integer)
language sql stable security definer
set search_path to 'public'
as $$
with placar_papel as (
  select j.id,
         coalesce(sum(a.gols) filter (where a.lado = 'vermelho'), 0)
           + coalesce(sum(a.gols_contra) filter (where a.lado = 'amarelo'), 0) as vermelho,
         coalesce(sum(a.gols) filter (where a.lado = 'amarelo'), 0)
           + coalesce(sum(a.gols_contra) filter (where a.lado = 'vermelho'), 0) as amarelo
    from public.temporada_jogos j
    join public.temporada_jogo_atletas a on a.jogo_id = j.id
   where extract(year from j.data) = p_ano
   group by j.id
),
linhas as (
  -- papel
  select a.atleta_id,
         case when a.lado = 'vermelho' then sign(pp.vermelho - pp.amarelo)
              else sign(pp.amarelo - pp.vermelho) end as resultado
    from public.temporada_jogo_atletas a
    join placar_papel pp on pp.id = a.jogo_id
  union all
  -- app (a mesma conta da função estatisticas)
  select s.atleta_id,
         case
           when s.time_id = p.time_casa_id      then sign(p.placar_casa - p.placar_visitante)
           when s.time_id = p.time_visitante_id then sign(p.placar_visitante - p.placar_casa)
         end
    from public.sumula s
    join public.partidas p on p.id = s.partida_id
   where p.status = 'finalizada'
     and s.presente
     and p.placar_casa is not null and p.placar_visitante is not null
     and extract(year from (p.data_hora at time zone 'America/Sao_Paulo')) = p_ano
)
select l.atleta_id,
       count(*) filter (where l.resultado is not null)::int,
       count(*) filter (where l.resultado > 0)::int,
       count(*) filter (where l.resultado = 0)::int,
       count(*) filter (where l.resultado < 0)::int
  from linhas l
 group by l.atleta_id;
$$;

revoke all on function public.temporada_resultados(integer) from public;
grant execute on function public.temporada_resultados(integer) to anon, authenticated;
