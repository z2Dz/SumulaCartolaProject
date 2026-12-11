-- 0010: lance novo "Passe errado" (-0,5 ponto), igual ao Rivvals (0072 de lá, 10/12/2026).
--
--   - sumula ganha passes_errados (+ 1º e 2º tempo), como o passe certo;
--   - a pontuação (pontuacao_linhas, a view pontos_atleta_partida e o extrato) desconta 0,5 por passe errado;
--   - a súmula do admin abre e salva o lance (obter_sumula, salvar_sumula) e a linha do tempo aceita o tipo;
--   - a última rodada e as estatísticas devolvem o lance (o radar tira 0,5 do Técnico por passe errado).
-- Os jogos já lançados ficam com 0 passes errados: nada muda nos pontos deles.
--
-- Rode no SQL Editor do Supabase, depois da 0004. Pode rodar mais de uma vez.

alter table public.sumula add column if not exists passes_errados    smallint not null default 0;
alter table public.sumula add column if not exists passes_errados_1t smallint not null default 0;
alter table public.sumula add column if not exists passes_errados_2t smallint not null default 0;

-- A linha do tempo aceita o tipo novo
alter table public.sumula_lances drop constraint if exists sumula_lances_tipo_check;
alter table public.sumula_lances add constraint sumula_lances_tipo_check check (tipo in (
    'gol', 'gol_contra', 'assistencia', 'chute_gol', 'defesa',
    'penalti_cometido', 'penalti_perdido', 'amarelo', 'azul', 'vermelho',
    'passe_certo', 'passe_errado', 'falta_cometida', 'desarme'));

-- A pontuação com o passe errado (a versão antiga, sem ele, continua existindo e não é mais usada)
CREATE OR REPLACE FUNCTION public.pontuacao_linhas(p_goleiro boolean, p_gols_time integer, p_gols_sofridos integer, p_gols integer, p_assistencias integer, p_chutes_gol integer, p_defesas integer, p_amarelos integer, p_azuis integer, p_vermelhos integer, p_penaltis_cometidos integer, p_penaltis_perdidos integer, p_gols_contra integer, p_passes_certos integer, p_faltas_cometidas integer, p_desarmes integer, p_passes_errados integer) RETURNS TABLE(ordem integer, descricao text, quantidade integer, pontos numeric)
    LANGUAGE sql IMMUTABLE
    AS $$
    select t.ordem, t.descricao, t.quantidade, t.pontos
    from (values
        (1,  case when p_goleiro then 'Base (goleiro)' else 'Base' end, 1,
             (case when p_goleiro then 8 else 4 end)::numeric),
        (2,  'Gol do time',        p_gols_time,          p_gols_time     * (case when p_goleiro then 0   else 0.5 end)),
        (3,  'Gol sofrido',        p_gols_sofridos,      p_gols_sofridos * (case when p_goleiro then -1  else -0.5 end)),
        (4,  'Gol',                p_gols,               p_gols               *  5::numeric),
        (5,  'Assistência',        p_assistencias,       p_assistencias       *  3::numeric),
        (6,  'Chute ao gol',       p_chutes_gol,         p_chutes_gol         *  0.5),
        (7,  'Defesa',             p_defesas,            p_defesas            *  1::numeric),
        (8,  'Passe certo',        p_passes_certos,      p_passes_certos      *  0.5),
        (9,  'Desarme',            p_desarmes,           p_desarmes           *  1.5),
        (10, 'Cartão amarelo',     p_amarelos,           p_amarelos           * -2::numeric),
        (11, 'Cartão azul',        p_azuis,              p_azuis              * -3::numeric),
        (12, 'Cartão vermelho',    p_vermelhos,          p_vermelhos          * -5::numeric),
        (13, 'Pênalti cometido',   p_penaltis_cometidos, p_penaltis_cometidos * -3::numeric),
        (14, 'Pênalti perdido',    p_penaltis_perdidos,  p_penaltis_perdidos  * -3::numeric),
        (15, 'Falta cometida',     p_faltas_cometidas,   p_faltas_cometidas   * -0.8),
        (16, 'Gol contra',         p_gols_contra,        p_gols_contra        * -5::numeric),
        (17, 'Passe errado',       p_passes_errados,     p_passes_errados     * -0.5)
    ) as t(ordem, descricao, quantidade, pontos)
    where t.quantidade > 0 and t.pontos <> 0
    order by t.ordem
$$;


grant execute on function public.pontuacao_linhas(boolean, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer) to anon, authenticated;


CREATE OR REPLACE VIEW public.pontos_atleta_partida AS
 WITH gols_lado AS (
         SELECT sumula.partida_id,
            sumula.time_id,
            (sum((sumula.gols_1t + sumula.gols_2t)))::integer AS gols,
            (sum((sumula.gols_contra_1t + sumula.gols_contra_2t)))::integer AS gols_contra
           FROM public.sumula
          GROUP BY sumula.partida_id, sumula.time_id
        )
 SELECT s.id AS sumula_id,
    s.partida_id,
    s.atleta_id,
    (
        CASE
            WHEN s.presente THEN COALESCE(( SELECT sum(l.pontos) AS sum
               FROM public.pontuacao_linhas(('GOL'::text = ANY (a.posicoes)), (COALESCE(pro.gols, 0) + COALESCE(con.gols_contra, 0)), (COALESCE(con.gols, 0) + COALESCE(pro.gols_contra, 0)), ((s.gols_1t + s.gols_2t))::integer, (s.assistencias)::integer, (s.chutes_gol)::integer, (s.defesas)::integer, ((s.amarelo_1t + s.amarelo_2t))::integer, ((s.azul_1t + s.azul_2t))::integer, ((s.vermelho_1t + s.vermelho_2t))::integer, (s.penaltis_cometidos)::integer, (s.penaltis_perdidos)::integer, ((s.gols_contra_1t + s.gols_contra_2t))::integer, (s.passes_certos)::integer, (s.faltas_cometidas)::integer, (s.desarmes)::integer, (s.passes_errados)::integer) l(ordem, descricao, quantidade, pontos)), (0)::numeric)
            ELSE (0)::numeric
        END)::numeric(8,2) AS pontos
   FROM (((public.sumula s
     JOIN public.atletas a ON ((a.id = s.atleta_id)))
     LEFT JOIN gols_lado pro ON (((pro.partida_id = s.partida_id) AND (pro.time_id = s.time_id))))
     LEFT JOIN gols_lado con ON (((con.partida_id = s.partida_id) AND (con.time_id IS DISTINCT FROM s.time_id))));



CREATE OR REPLACE FUNCTION public.extrato_atleta(p_atleta uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
    select jsonb_build_object(
        'data_hora', m.data_hora,
        'total',     p.pontos,
        'linhas',    case when s.presente then coalesce((
                        select jsonb_agg(jsonb_build_object(
                                   'descricao',  l.descricao,
                                   'quantidade', l.quantidade,
                                   'pontos',     l.pontos) order by l.ordem)
                        from public.pontuacao_linhas(
                                 ('GOL'::text = any (a.posicoes)),
                                 coalesce(pro.gols, 0) + coalesce(con.gols_contra, 0),
                                 coalesce(con.gols, 0) + coalesce(pro.gols_contra, 0),
                                 (s.gols_1t + s.gols_2t)::integer,
                                 s.assistencias::integer,
                                 s.chutes_gol::integer,
                                 s.defesas::integer,
                                 (s.amarelo_1t + s.amarelo_2t)::integer,
                                 (s.azul_1t + s.azul_2t)::integer,
                                 (s.vermelho_1t + s.vermelho_2t)::integer,
                                 s.penaltis_cometidos::integer,
                                 s.penaltis_perdidos::integer,
                                 (s.gols_contra_1t + s.gols_contra_2t)::integer,
                                 s.passes_certos::integer,
                                 s.faltas_cometidas::integer,
                                 s.desarmes::integer,
                                 s.passes_errados::integer
                             ) l(ordem, descricao, quantidade, pontos)
                     ), '[]'::jsonb) else '[]'::jsonb end
    )
    from public.pontos_atleta_partida p
    join public.partidas m on m.id = p.partida_id
    join public.atletas  a on a.id = p.atleta_id
    join public.sumula   s on s.id = p.sumula_id
    cross join lateral (
        select coalesce(sum(x.gols_1t + x.gols_2t), 0)::integer                 as gols,
               coalesce(sum(x.gols_contra_1t + x.gols_contra_2t), 0)::integer    as gols_contra
          from public.sumula x
         where x.partida_id = s.partida_id and x.time_id = s.time_id
    ) pro
    cross join lateral (
        select coalesce(sum(x.gols_1t + x.gols_2t), 0)::integer                 as gols,
               coalesce(sum(x.gols_contra_1t + x.gols_contra_2t), 0)::integer    as gols_contra
          from public.sumula x
         where x.partida_id = s.partida_id and x.time_id is distinct from s.time_id
    ) con
    where p.atleta_id = p_atleta
      and m.status = 'finalizada'
      and auth.uid() is not null
    order by m.data_hora desc, m.id desc
    limit 1;
$$;



CREATE OR REPLACE FUNCTION public.pontuacao_ultima_rodada() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with ult as (
    select p.id, p.data_hora
      from partidas p
     where p.status::text = 'finalizada'
     order by p.data_hora desc nulls last, p.id desc
     limit 1
  ),
  base as (
    select a.id as atleta_id, a.nome, a.posicoes, v.pontos, s.time_id, tr.nome as time_nome,
           coalesce(s.gols_1t, 0)         + coalesce(s.gols_2t, 0)         as gols,
           coalesce(s.gols_contra_1t, 0)  + coalesce(s.gols_contra_2t, 0)  as gols_contra,
           coalesce(s.amarelo_1t, 0)      + coalesce(s.amarelo_2t, 0)      as amarelos,
           coalesce(s.azul_1t, 0)         + coalesce(s.azul_2t, 0)         as azuis,
           coalesce(s.vermelho_1t, 0)     + coalesce(s.vermelho_2t, 0)     as vermelhos,
           coalesce(s.assistencias, 0)        as assistencias,
           coalesce(s.chutes_gol, 0)          as chutes_gol,
           coalesce(s.defesas, 0)             as defesas,
           coalesce(s.penaltis_cometidos, 0)  as penaltis_cometidos,
           coalesce(s.penaltis_perdidos, 0)   as penaltis_perdidos,
           coalesce(s.passes_certos, 0)       as passes_certos,
           coalesce(s.faltas_cometidas, 0)    as faltas_cometidas,
           coalesce(s.desarmes, 0)            as desarmes,
           coalesce(s.passes_errados, 0)      as passes_errados
      from pontos_atleta_partida v
      join sumula s  on s.id = v.sumula_id
      join atletas a on a.id = v.atleta_id
      left join times_reais tr on tr.id = s.time_id
     where v.partida_id = (select id from ult)
       and s.presente
  ),
  calc as (
    select b.*,
           sum(b.gols) over (partition by b.time_id)
             + (sum(b.gols_contra) over () - sum(b.gols_contra) over (partition by b.time_id)) as gols_time,
           (sum(b.gols) over () - sum(b.gols) over (partition by b.time_id))
             + sum(b.gols_contra) over (partition by b.time_id)                                as gols_adversario
      from base b
  )
  select case
    when auth.uid() is null or not exists (select 1 from ult) then null
    else jsonb_build_object(
      'partida_id', (select id from ult),
      'data_hora',  (select data_hora from ult),
      'atletas', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', c.atleta_id, 'nome', c.nome, 'posicoes', to_jsonb(c.posicoes), 'pontos', c.pontos,
                 'time_id', c.time_id, 'time_nome', c.time_nome,
                 'gols', c.gols, 'gols_contra', c.gols_contra,
                 'amarelos', c.amarelos, 'azuis', c.azuis, 'vermelhos', c.vermelhos,
                 'assistencias', c.assistencias, 'chutes_gol', c.chutes_gol, 'defesas', c.defesas,
                 'penaltis_cometidos', c.penaltis_cometidos, 'penaltis_perdidos', c.penaltis_perdidos,
                 'passes_certos', c.passes_certos, 'faltas_cometidas', c.faltas_cometidas, 'desarmes', c.desarmes, 'passes_errados', c.passes_errados,
                 'gols_time', c.gols_time, 'gols_adversario', c.gols_adversario)
               order by c.pontos desc, c.nome)
          from calc c
      ), '[]'::jsonb))
  end;
$$;



CREATE OR REPLACE FUNCTION public.obter_sumula(p_partida uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not is_admin() then
    raise exception 'Acesso restrito a administradores.';
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'atleta_id',             x.atleta_id,
             'nome',                  x.nome,
             'lado',                  x.lado,
             'numero',                x.numero,
             'gols_assistidos',       x.gols_assistidos,
             'gols_1t',               x.gols_1t,
             'gols_2t',               x.gols_2t,
             'gols_contra_1t',        x.gols_contra_1t,
             'gols_contra_2t',        x.gols_contra_2t,
             'amarelo_1t',            x.amarelo_1t,
             'amarelo_2t',            x.amarelo_2t,
             'azul_1t',               x.azul_1t,
             'azul_2t',               x.azul_2t,
             'vermelho_1t',           x.vermelho_1t,
             'vermelho_2t',           x.vermelho_2t,
             'assistencias',          x.assistencias,
             'chutes_gol',            x.chutes_gol,
             'defesas',               x.defesas,
             'penaltis_cometidos',    x.penaltis_cometidos,
             'penaltis_perdidos',     x.penaltis_perdidos,
             'assistencias_1t',       x.assistencias_1t,
             'assistencias_2t',       x.assistencias_2t,
             'chutes_gol_1t',         x.chutes_gol_1t,
             'chutes_gol_2t',         x.chutes_gol_2t,
             'defesas_1t',            x.defesas_1t,
             'defesas_2t',            x.defesas_2t,
             'penaltis_cometidos_1t', x.penaltis_cometidos_1t,
             'penaltis_cometidos_2t', x.penaltis_cometidos_2t,
             'penaltis_perdidos_1t',  x.penaltis_perdidos_1t,
             'penaltis_perdidos_2t',  x.penaltis_perdidos_2t,
             'passes_certos',         x.passes_certos,
             'passes_certos_1t',      x.passes_certos_1t,
             'passes_certos_2t',      x.passes_certos_2t,
             'faltas_cometidas',      x.faltas_cometidas,
             'faltas_cometidas_1t',   x.faltas_cometidas_1t,
             'faltas_cometidas_2t',   x.faltas_cometidas_2t,
             'desarmes',              x.desarmes,
             'desarmes_1t',           x.desarmes_1t,
             'desarmes_2t',           x.desarmes_2t,
             'passes_errados',        x.passes_errados,
             'passes_errados_1t',     x.passes_errados_1t,
             'passes_errados_2t',     x.passes_errados_2t)
           order by (x.lado = 'visitante'), x.numero)
      from (
        select s.atleta_id,
               a.nome,
               case when s.time_id = p.time_visitante_id then 'visitante' else 'casa' end as lado,
               coalesce(s.numero,
                        row_number() over (partition by s.time_id
                                           order by s.ordem_chegada nulls last, s.id))::int as numero,
               coalesce(s.gols_assistidos, '[]'::jsonb) as gols_assistidos,
               coalesce(s.gols_1t, 0) as gols_1t,
               coalesce(s.gols_2t, 0) as gols_2t,
               coalesce(s.gols_contra_1t, 0) as gols_contra_1t,
               coalesce(s.gols_contra_2t, 0) as gols_contra_2t,
               coalesce(s.amarelo_1t, 0) as amarelo_1t,
               coalesce(s.amarelo_2t, 0) as amarelo_2t,
               coalesce(s.azul_1t, 0) as azul_1t,
               coalesce(s.azul_2t, 0) as azul_2t,
               coalesce(s.vermelho_1t, 0) as vermelho_1t,
               coalesce(s.vermelho_2t, 0) as vermelho_2t,
               coalesce(s.assistencias, 0) as assistencias,
               coalesce(s.chutes_gol, 0) as chutes_gol,
               coalesce(s.defesas, 0) as defesas,
               coalesce(s.penaltis_cometidos, 0) as penaltis_cometidos,
               coalesce(s.penaltis_perdidos, 0) as penaltis_perdidos,
               coalesce(s.assistencias_1t, 0) as assistencias_1t,
               coalesce(s.assistencias_2t, 0) as assistencias_2t,
               coalesce(s.chutes_gol_1t, 0) as chutes_gol_1t,
               coalesce(s.chutes_gol_2t, 0) as chutes_gol_2t,
               coalesce(s.defesas_1t, 0) as defesas_1t,
               coalesce(s.defesas_2t, 0) as defesas_2t,
               coalesce(s.penaltis_cometidos_1t, 0) as penaltis_cometidos_1t,
               coalesce(s.penaltis_cometidos_2t, 0) as penaltis_cometidos_2t,
               coalesce(s.penaltis_perdidos_1t, 0) as penaltis_perdidos_1t,
               coalesce(s.penaltis_perdidos_2t, 0) as penaltis_perdidos_2t,
               coalesce(s.passes_certos, 0) as passes_certos,
               coalesce(s.passes_certos_1t, 0) as passes_certos_1t,
               coalesce(s.passes_certos_2t, 0) as passes_certos_2t,
               coalesce(s.faltas_cometidas, 0) as faltas_cometidas,
               coalesce(s.faltas_cometidas_1t, 0) as faltas_cometidas_1t,
               coalesce(s.faltas_cometidas_2t, 0) as faltas_cometidas_2t,
               coalesce(s.desarmes, 0) as desarmes,
               coalesce(s.desarmes_1t, 0) as desarmes_1t,
               coalesce(s.desarmes_2t, 0) as desarmes_2t,
               coalesce(s.passes_errados, 0) as passes_errados,
               coalesce(s.passes_errados_1t, 0) as passes_errados_1t,
               coalesce(s.passes_errados_2t, 0) as passes_errados_2t
          from sumula s
          join partidas p on p.id = s.partida_id
          join atletas  a on a.id = s.atleta_id
         where s.partida_id = p_partida
      ) x
  ), '[]'::jsonb);
end $$;



CREATE OR REPLACE FUNCTION public.salvar_sumula(p_partida uuid, p_linhas jsonb, p_status text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_casa   uuid;
  v_vis    uuid;
  v_status text;
  v_linhas jsonb := coalesce(p_linhas, '[]'::jsonb);
  l        jsonb;
  v_atleta uuid;
  v_time   uuid;
begin
  if not is_admin() then
    raise exception 'Acesso restrito a administradores.';
  end if;

  select time_casa_id, time_visitante_id, status::text
    into v_casa, v_vis, v_status
    from partidas where id = p_partida;
  if not found then
    raise exception 'Partida não encontrada.';
  end if;
  if v_status = 'finalizada' and (p_status is null or p_status = 'finalizada') then
    raise exception 'Partida finalizada. Reabra na tela Admin para alterar.';
  end if;
  if jsonb_typeof(v_linhas) <> 'array' then
    raise exception 'Súmula inválida.';
  end if;
  if p_status is not null and not exists (
       select 1 from partidas p, unnest(enum_range(p.status)) e
        where p.id = p_partida and e::text = p_status) then
    raise exception 'Status inválido: %', p_status;
  end if;
  if exists (select 1 from jsonb_array_elements(v_linhas) e
              group by e.value->>'lado', e.value->>'numero'
             having count(*) > 1) then
    raise exception 'Há número de camisa repetido no mesmo time.';
  end if;

  -- A súmula enviada substitui a anterior
  delete from sumula
   where partida_id = p_partida
     and atleta_id not in (select (e.value->>'atleta_id')::uuid from jsonb_array_elements(v_linhas) e);

  for l in select value from jsonb_array_elements(v_linhas) loop
    v_atleta := (l->>'atleta_id')::uuid;
    v_time   := case when l->>'lado' = 'visitante' then v_vis else v_casa end;

    update sumula set
           time_id               = v_time,
           numero                = nullif(l->>'numero', '')::smallint,
           presente              = true,
           gols_1t               = coalesce((l->>'gols_1t')::smallint, 0),
           gols_2t               = coalesce((l->>'gols_2t')::smallint, 0),
           gols_contra_1t        = coalesce((l->>'gols_contra_1t')::smallint, 0),
           gols_contra_2t        = coalesce((l->>'gols_contra_2t')::smallint, 0),
           amarelo_1t            = coalesce((l->>'amarelo_1t')::smallint, 0),
           amarelo_2t            = coalesce((l->>'amarelo_2t')::smallint, 0),
           azul_1t               = coalesce((l->>'azul_1t')::smallint, 0),
           azul_2t               = coalesce((l->>'azul_2t')::smallint, 0),
           vermelho_1t           = coalesce((l->>'vermelho_1t')::smallint, 0),
           vermelho_2t           = coalesce((l->>'vermelho_2t')::smallint, 0),
           assistencias          = coalesce((l->>'assistencias')::smallint, 0),
           chutes_gol            = coalesce((l->>'chutes_gol')::smallint, 0),
           defesas               = coalesce((l->>'defesas')::smallint, 0),
           penaltis_cometidos    = coalesce((l->>'penaltis_cometidos')::smallint, 0),
           penaltis_perdidos     = coalesce((l->>'penaltis_perdidos')::smallint, 0),
           gols_assistidos       = case when jsonb_typeof(l->'gols_assistidos') = 'array' then l->'gols_assistidos' else '[]'::jsonb end,
           assistencias_1t       = coalesce((l->>'assistencias_1t')::smallint, 0),
           assistencias_2t       = coalesce((l->>'assistencias_2t')::smallint, 0),
           chutes_gol_1t         = coalesce((l->>'chutes_gol_1t')::smallint, 0),
           chutes_gol_2t         = coalesce((l->>'chutes_gol_2t')::smallint, 0),
           defesas_1t            = coalesce((l->>'defesas_1t')::smallint, 0),
           defesas_2t            = coalesce((l->>'defesas_2t')::smallint, 0),
           penaltis_cometidos_1t = coalesce((l->>'penaltis_cometidos_1t')::smallint, 0),
           penaltis_cometidos_2t = coalesce((l->>'penaltis_cometidos_2t')::smallint, 0),
           penaltis_perdidos_1t  = coalesce((l->>'penaltis_perdidos_1t')::smallint, 0),
           penaltis_perdidos_2t  = coalesce((l->>'penaltis_perdidos_2t')::smallint, 0),
           passes_certos         = coalesce((l->>'passes_certos')::smallint, 0),
           passes_certos_1t      = coalesce((l->>'passes_certos_1t')::smallint, 0),
           passes_certos_2t      = coalesce((l->>'passes_certos_2t')::smallint, 0),
           faltas_cometidas      = coalesce((l->>'faltas_cometidas')::smallint, 0),
           faltas_cometidas_1t   = coalesce((l->>'faltas_cometidas_1t')::smallint, 0),
           faltas_cometidas_2t   = coalesce((l->>'faltas_cometidas_2t')::smallint, 0),
           desarmes              = coalesce((l->>'desarmes')::smallint, 0),
           desarmes_1t           = coalesce((l->>'desarmes_1t')::smallint, 0),
           desarmes_2t           = coalesce((l->>'desarmes_2t')::smallint, 0),
           passes_errados        = coalesce((l->>'passes_errados')::smallint, 0),
           passes_errados_1t     = coalesce((l->>'passes_errados_1t')::smallint, 0),
           passes_errados_2t     = coalesce((l->>'passes_errados_2t')::smallint, 0)
     where partida_id = p_partida and atleta_id = v_atleta;

    if not found then
      insert into sumula (partida_id, atleta_id, time_id, numero, presente,
                          gols_1t, gols_2t, gols_contra_1t, gols_contra_2t,
                          amarelo_1t, amarelo_2t, azul_1t, azul_2t, vermelho_1t, vermelho_2t,
                          assistencias, chutes_gol, defesas, penaltis_cometidos, penaltis_perdidos,
                          gols_assistidos,
                          assistencias_1t, assistencias_2t, chutes_gol_1t, chutes_gol_2t,
                          defesas_1t, defesas_2t, penaltis_cometidos_1t, penaltis_cometidos_2t,
                          penaltis_perdidos_1t, penaltis_perdidos_2t,
                          passes_certos, passes_certos_1t, passes_certos_2t,
                          faltas_cometidas, faltas_cometidas_1t, faltas_cometidas_2t,
                          desarmes, desarmes_1t, desarmes_2t,
                          passes_errados, passes_errados_1t, passes_errados_2t)
      values (p_partida, v_atleta, v_time, nullif(l->>'numero', '')::smallint, true,
              coalesce((l->>'gols_1t')::smallint, 0),
              coalesce((l->>'gols_2t')::smallint, 0),
              coalesce((l->>'gols_contra_1t')::smallint, 0),
              coalesce((l->>'gols_contra_2t')::smallint, 0),
              coalesce((l->>'amarelo_1t')::smallint, 0),
              coalesce((l->>'amarelo_2t')::smallint, 0),
              coalesce((l->>'azul_1t')::smallint, 0),
              coalesce((l->>'azul_2t')::smallint, 0),
              coalesce((l->>'vermelho_1t')::smallint, 0),
              coalesce((l->>'vermelho_2t')::smallint, 0),
              coalesce((l->>'assistencias')::smallint, 0),
              coalesce((l->>'chutes_gol')::smallint, 0),
              coalesce((l->>'defesas')::smallint, 0),
              coalesce((l->>'penaltis_cometidos')::smallint, 0),
              coalesce((l->>'penaltis_perdidos')::smallint, 0),
              case when jsonb_typeof(l->'gols_assistidos') = 'array' then l->'gols_assistidos' else '[]'::jsonb end,
              coalesce((l->>'assistencias_1t')::smallint, 0),
              coalesce((l->>'assistencias_2t')::smallint, 0),
              coalesce((l->>'chutes_gol_1t')::smallint, 0),
              coalesce((l->>'chutes_gol_2t')::smallint, 0),
              coalesce((l->>'defesas_1t')::smallint, 0),
              coalesce((l->>'defesas_2t')::smallint, 0),
              coalesce((l->>'penaltis_cometidos_1t')::smallint, 0),
              coalesce((l->>'penaltis_cometidos_2t')::smallint, 0),
              coalesce((l->>'penaltis_perdidos_1t')::smallint, 0),
              coalesce((l->>'penaltis_perdidos_2t')::smallint, 0),
              coalesce((l->>'passes_certos')::smallint, 0),
              coalesce((l->>'passes_certos_1t')::smallint, 0),
              coalesce((l->>'passes_certos_2t')::smallint, 0),
              coalesce((l->>'faltas_cometidas')::smallint, 0),
              coalesce((l->>'faltas_cometidas_1t')::smallint, 0),
              coalesce((l->>'faltas_cometidas_2t')::smallint, 0),
              coalesce((l->>'desarmes')::smallint, 0),
              coalesce((l->>'desarmes_1t')::smallint, 0),
              coalesce((l->>'desarmes_2t')::smallint, 0),
              coalesce((l->>'passes_errados')::smallint, 0),
              coalesce((l->>'passes_errados_1t')::smallint, 0),
              coalesce((l->>'passes_errados_2t')::smallint, 0));
    end if;
  end loop;

  perform recalcular_placar_pelada(p_partida);

  -- O status vai por último, para o placar já estar certo quando a partida for finalizada
  if p_status is not null and p_status <> v_status then
    update partidas
       set status = (select e from unnest(enum_range(status)) e where e::text = p_status)
     where id = p_partida;
  end if;
end $$;



-- As estatísticas (0003) com o passe errado nos lances e no último jogo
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
         s.passes_errados                        as passe_errado,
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
           'passe_certo', sum(l.passe_certo), 'passe_errado', sum(l.passe_errado), 'desarme', sum(l.desarme), 'defesa', sum(l.defesa),
           'falta_cometida', sum(l.falta_cometida), 'gol_contra', sum(l.gol_contra),
           'penalti_cometido', sum(l.penalti_cometido), 'penalti_perdido', sum(l.penalti_perdido),
           'amarelo', sum(l.amarelo), 'azul', sum(l.azul), 'vermelho', sum(l.vermelho)
         ) as lances,
         (array_agg(jsonb_build_object(
           'gol', l.gol, 'assistencia', l.assistencia, 'chute_gol', l.chute_gol,
           'passe_certo', l.passe_certo, 'passe_errado', l.passe_errado, 'desarme', l.desarme, 'defesa', l.defesa,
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

