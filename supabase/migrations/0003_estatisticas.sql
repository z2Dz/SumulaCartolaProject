-- =====================================================================
-- 0003_estatisticas.sql
-- Tela de Estatísticas: tudo que a súmula guarda, somado das partidas
-- FINALIZADAS. Uma chamada só devolve os atletas e os jogos.
--
--   estatisticas(p_ano) -> jsonb
--     anos:    anos que têm partida finalizada (para o filtro)
--     jogos:   uma linha por partida (placar, totais, artilheiros e quem jogou)
--     atletas: uma linha por atleta que jogou (V/E/D, total de cada lance
--              e os lances do último jogo dele, para comparar com a média)
--
-- p_ano null = todas as temporadas. O ano é o de Brasília.
-- Todo usuário logado pode chamar (a súmula já é de leitura livre).
-- O campo "eu" marca o atleta vinculado à conta (migração 0002).
--
-- Rodar uma vez no SQL Editor do Supabase. Pode rodar de novo sem erro.
-- =====================================================================

create or replace function public.estatisticas(p_ano integer default null)
returns jsonb
language sql stable security definer
set search_path to 'public'
as $$
with partidas_fin as (
  select p.id, p.numero_rodada, p.data_hora, p.time_casa_id, p.time_visitante_id,
         p.placar_casa, p.placar_visitante
    from public.partidas p
   where p.status = 'finalizada'
     and (p_ano is null or extract(year from (p.data_hora at time zone 'America/Sao_Paulo'))::int = p_ano)
),
linhas as (
  select s.partida_id, s.atleta_id, pf.data_hora,
         case when s.time_id = pf.time_visitante_id then 'visitante' else 'casa' end as lado,
         case
           when s.time_id = pf.time_casa_id      then sign(pf.placar_casa - pf.placar_visitante)
           when s.time_id = pf.time_visitante_id then sign(pf.placar_visitante - pf.placar_casa)
         end as resultado,
         (s.gols_1t + s.gols_2t)                 as gol,
         s.assistencias                          as assistencia,
         s.chutes_gol                            as chute_gol,
         s.passes_certos                         as passe_certo,
         s.desarmes                              as desarme,
         s.defesas                               as defesa,
         s.faltas_cometidas                      as falta_cometida,
         (s.gols_contra_1t + s.gols_contra_2t)   as gol_contra,
         s.penaltis_cometidos                    as penalti_cometido,
         s.penaltis_perdidos                     as penalti_perdido,
         (s.amarelo_1t + s.amarelo_2t)           as amarelo,
         (s.azul_1t + s.azul_2t)                 as azul,
         (s.vermelho_1t + s.vermelho_2t)         as vermelho,
         row_number() over (partition by s.atleta_id order by pf.data_hora desc, s.partida_id) as recente
    from public.sumula s
    join partidas_fin pf on pf.id = s.partida_id
   where s.presente
),
por_atleta as (
  select l.atleta_id,
         count(*)                                     as jogos,
         count(*) filter (where l.resultado > 0)      as vitorias,
         count(*) filter (where l.resultado = 0)      as empates,
         count(*) filter (where l.resultado < 0)      as derrotas,
         jsonb_build_object(
           'gol', sum(l.gol), 'assistencia', sum(l.assistencia), 'chute_gol', sum(l.chute_gol),
           'passe_certo', sum(l.passe_certo), 'desarme', sum(l.desarme), 'defesa', sum(l.defesa),
           'falta_cometida', sum(l.falta_cometida), 'gol_contra', sum(l.gol_contra),
           'penalti_cometido', sum(l.penalti_cometido), 'penalti_perdido', sum(l.penalti_perdido),
           'amarelo', sum(l.amarelo), 'azul', sum(l.azul), 'vermelho', sum(l.vermelho)
         ) as lances,
         (array_agg(jsonb_build_object(
           'gol', l.gol, 'assistencia', l.assistencia, 'chute_gol', l.chute_gol,
           'passe_certo', l.passe_certo, 'desarme', l.desarme, 'defesa', l.defesa,
           'falta_cometida', l.falta_cometida, 'gol_contra', l.gol_contra,
           'penalti_cometido', l.penalti_cometido, 'penalti_perdido', l.penalti_perdido,
           'amarelo', l.amarelo, 'azul', l.azul, 'vermelho', l.vermelho
         )) filter (where l.recente = 1))[1] as ultimo
    from linhas l
   group by l.atleta_id
),
por_jogo as (
  select pf.id, pf.numero_rodada, pf.data_hora, pf.placar_casa, pf.placar_visitante,
         count(l.atleta_id)                     as presentes,
         coalesce(sum(l.gol), 0)                as gols,
         coalesce(sum(l.assistencia), 0)        as assistencias,
         coalesce(sum(l.amarelo), 0)            as amarelos,
         coalesce(sum(l.azul), 0)               as azuis,
         coalesce(sum(l.vermelho), 0)           as vermelhos,
         coalesce(max(l.gol), 0)                as max_gols
    from partidas_fin pf
    left join linhas l on l.partida_id = pf.id
   group by pf.id, pf.numero_rodada, pf.data_hora, pf.placar_casa, pf.placar_visitante
)
select jsonb_build_object(
  'anos', coalesce((
    select jsonb_agg(distinct extract(year from (p.data_hora at time zone 'America/Sao_Paulo'))::int)
      from public.partidas p where p.status = 'finalizada'), '[]'::jsonb),

  'jogos', coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', j.id, 'rodada', j.numero_rodada, 'data_hora', j.data_hora,
             'placar_casa', j.placar_casa, 'placar_visitante', j.placar_visitante,
             'presentes', j.presentes, 'gols', j.gols, 'assistencias', j.assistencias,
             'amarelos', j.amarelos, 'azuis', j.azuis, 'vermelhos', j.vermelhos,
             'artilheiros', coalesce((
               select jsonb_agg(a.nome order by a.nome)
                 from linhas l join public.atletas a on a.id = l.atleta_id
                where l.partida_id = j.id and j.max_gols > 0 and l.gol = j.max_gols), '[]'::jsonb),
             'quem_jogou', coalesce((
               select jsonb_agg(jsonb_build_object(
                        'atleta_id', l.atleta_id, 'nome', a.nome, 'lado', l.lado,
                        'gol', l.gol, 'assistencia', l.assistencia,
                        'amarelo', l.amarelo, 'azul', l.azul, 'vermelho', l.vermelho,
                        'gol_contra', l.gol_contra)
                      order by l.lado, l.gol desc, a.nome)
                 from linhas l join public.atletas a on a.id = l.atleta_id
                where l.partida_id = j.id), '[]'::jsonb)
           ) order by j.data_hora desc)
      from por_jogo j), '[]'::jsonb),

  'atletas', coalesce((
    select jsonb_agg(jsonb_build_object(
             'atleta_id', a.id, 'nome', a.nome, 'foto_url', a.foto_url,
             'posicoes', to_jsonb(a.posicoes), 'ativo', a.ativo,
             'eu', (a.usuario_id is not null and a.usuario_id = auth.uid()),
             'jogos', pa.jogos, 'vitorias', pa.vitorias, 'empates', pa.empates, 'derrotas', pa.derrotas,
             'lances', pa.lances, 'ultimo', pa.ultimo
           ) order by a.nome)
      from por_atleta pa join public.atletas a on a.id = pa.atleta_id), '[]'::jsonb)
);
$$;

revoke all on function public.estatisticas(integer) from public, anon;
grant execute on function public.estatisticas(integer) to authenticated;
