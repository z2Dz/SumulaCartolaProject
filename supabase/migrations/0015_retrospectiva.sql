-- =====================================================================
-- 0015_retrospectiva.sql
-- =====================================================================
-- A RETROSPECTIVA DA TEMPORADA (tela Gols, botão só do admin): as imagens
-- de story com o resumo do ano. Quase tudo sai das estatísticas que o app
-- já carrega (súmulas do app + de papel). Só a parte do CARTOLA precisa do
-- banco, porque os pontos de cada time por rodada (torcida_rodadas) e os
-- pontos dos atletas (pontos_cache, migração 0013) não são lidos pelo app.
--
-- retrospectiva_cartola(p_ano): só leitura, só admin. null = todos os anos.
-- Devolve:
--   ranking       os 3 primeiros times somando as rodadas do ano
--   maior_rodada  a maior pontuação de um time numa rodada
--   mais_escalado o atleta mais escalado (vaga de técnico não conta)
--   mais_capitao  o atleta mais escolhido como capitão
--   mais_pontos   o atleta que mais pontuou no ano
--   tecnico       o técnico que mais pontuou (regra pontos_tecnico)
-- Cada time vem com o atleta do dono (atletas.usuario_id) para a foto.
--
-- Rode no SQL Editor do Supabase, depois da 0014. Pode rodar mais de uma vez.
-- =====================================================================

CREATE OR REPLACE FUNCTION public.retrospectiva_cartola(p_ano integer DEFAULT NULL) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v jsonb;
begin
  if not public.is_admin() then
    raise exception 'Só o admin gera a retrospectiva';
  end if;

  with
  -- as partidas do ano que contam no Cartola
  pa as (
    select p.id, p.data_hora, p.numero_rodada
      from partidas p
     where p.status::text = 'finalizada' and p.conta_cartola
       and (p_ano is null or extract(year from p.data_hora at time zone 'America/Sao_Paulo')::int = p_ano)
  ),
  rod as (
    select t.*, pa.data_hora
      from torcida_rodadas t join pa on pa.id = t.partida_id
     where t.valida
  ),
  -- o dono de cada time e o atleta dele (para a foto)
  dono as (
    select pf.id as usuario_id, pf.nome_time, pf.nome_usuario,
           a.id as atleta_id, a.nome as atleta_nome, a.foto_url, a.posicoes[1] as posicao
      from perfis pf
      left join lateral (select * from atletas x where x.usuario_id = pf.id limit 1) a on true
  ),
  ranking as (
    select d.*, sum(r.pontos) as pontos, count(*) as rodadas
      from rod r join dono d on d.usuario_id = r.usuario_id
     group by d.usuario_id, d.nome_time, d.nome_usuario, d.atleta_id, d.atleta_nome, d.foto_url, d.posicao
     order by sum(r.pontos) desc, d.nome_time
     limit 3
  ),
  maior as (
    select d.*, r.pontos, r.data_hora
      from rod r join dono d on d.usuario_id = r.usuario_id
     order by r.pontos desc, r.data_hora
     limit 1
  ),
  escalados as (
    select x.atleta_id, count(*) as vezes
      from rod r, unnest(r.atletas) as x(atleta_id)
     where x.atleta_id is distinct from r.tecnico_id
     group by x.atleta_id
  ),
  capitaes as (
    select r.capitao_id as atleta_id, count(*) as vezes
      from rod r where r.capitao_id is not null
     group by r.capitao_id
  ),
  pontos as (
    select c.atleta_id, sum(c.pontos) as pontos
      from pontos_cache c join pa on pa.id = c.partida_id
     group by c.atleta_id
  ),
  tecnicos as (
    select a.id as atleta_id, sum(public.pontos_tecnico(pa.id, a.id)) as pontos
      from atletas a cross join pa
     where a.time_tecnico is not null
     group by a.id
  )
  select jsonb_build_object(
    'ranking', coalesce((select jsonb_agg(jsonb_build_object(
        'nome_time', r.nome_time, 'nome_usuario', r.nome_usuario, 'atleta_id', r.atleta_id,
        'atleta_nome', r.atleta_nome, 'foto_url', r.foto_url, 'posicao', r.posicao,
        'pontos', r.pontos, 'rodadas', r.rodadas) order by r.pontos desc, r.nome_time) from ranking r), '[]'::jsonb),
    'maior_rodada', (select jsonb_build_object(
        'nome_time', m.nome_time, 'nome_usuario', m.nome_usuario, 'atleta_id', m.atleta_id,
        'atleta_nome', m.atleta_nome, 'foto_url', m.foto_url, 'posicao', m.posicao,
        'pontos', m.pontos, 'data_hora', m.data_hora) from maior m),
    'mais_escalado', (select jsonb_build_object('atleta_id', a.id, 'nome', a.nome, 'foto_url', a.foto_url,
        'posicao', a.posicoes[1], 'valor', e.vezes)
        from escalados e join atletas a on a.id = e.atleta_id order by e.vezes desc, a.nome limit 1),
    'mais_capitao', (select jsonb_build_object('atleta_id', a.id, 'nome', a.nome, 'foto_url', a.foto_url,
        'posicao', a.posicoes[1], 'valor', e.vezes)
        from capitaes e join atletas a on a.id = e.atleta_id order by e.vezes desc, a.nome limit 1),
    'mais_pontos', (select jsonb_build_object('atleta_id', a.id, 'nome', a.nome, 'foto_url', a.foto_url,
        'posicao', a.posicoes[1], 'valor', p.pontos)
        from pontos p join atletas a on a.id = p.atleta_id where p.pontos > 0 order by p.pontos desc, a.nome limit 1),
    'tecnico', (select jsonb_build_object('atleta_id', a.id, 'nome', a.nome, 'foto_url', a.foto_url,
        'posicao', a.posicoes[1], 'valor', t.pontos)
        from tecnicos t join atletas a on a.id = t.atleta_id where t.pontos > 0 order by t.pontos desc, a.nome limit 1)
  ) into v;

  return v;
end;
$$;

ALTER FUNCTION public.retrospectiva_cartola(integer) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.retrospectiva_cartola(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.retrospectiva_cartola(integer) TO authenticated;
