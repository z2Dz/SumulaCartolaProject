-- 0013: o app aguentar muita gente ao mesmo tempo (11/12/2026).
--
--   No último jogo o banco engasgou com todo mundo abrindo o app junto. Duas causas, as duas resolvidas aqui:
--
--   1. RECÁLCULO EM TODA ABERTURA DO RANKING: o app chamava torcida_sincronizar_todos a cada vez que alguém abria
--      o Ranking (e torcida_sincronizar na Home), reescrevendo pontos e torcida de todos os times. Isso já é feito
--      pelo gatilho quando o admin finaliza a partida (e súmula de partida finalizada só muda reabrindo e
--      finalizando de novo). O app novo não chama mais; para quem ainda está com o app antigo aberto:
--        - torcida_sincronizar_todos: fora o admin, no máximo uma vez a cada 10 minutos e nunca duas ao mesmo tempo;
--        - torcida_sincronizar (o do seu time): no máximo uma vez a cada 5 minutos por pessoa, a não ser que falte
--          registrar uma partida finalizada para ela (aí sempre faz).
--      Para o admin forçar: recalcular_tudo() (o botão "Recalcular pontos" do Admin).
--
--   2. A LISTA DE ATLETAS REFAZENDO A SÚMULA INTEIRA: mercado_atletas lia, para cada atleta, a view
--      pontos_atleta_partida, que recalcula os pontos de todas as súmulas. Agora os pontos de cada atleta em cada
--      partida finalizada ficam guardados em pontos_cache, refeita para a partida sempre que o status dela muda
--      (finalizar, reabrir) e inteira no recalcular_tudo(). A conta continua sendo a da view: nada muda nos pontos.
--
-- Rode no SQL Editor do Supabase, depois da 0012. Pode rodar mais de uma vez.


-- ---------------------------------------------------------------------
-- 1. Os pontos guardados
-- ---------------------------------------------------------------------
create table if not exists public.pontos_cache (
    sumula_id  uuid primary key,
    partida_id uuid not null references public.partidas(id) on delete cascade,
    atleta_id  uuid not null,
    pontos     numeric(8,2) not null,
    presente   boolean not null default false
);
create index if not exists pontos_cache_atleta  on public.pontos_cache (atleta_id);
create index if not exists pontos_cache_partida on public.pontos_cache (partida_id);
alter table public.pontos_cache enable row level security;   -- sem política: só as funções abaixo leem
revoke all on table public.pontos_cache from anon, authenticated;

-- Refaz os pontos de uma partida (null = de todas). Só partida finalizada entra.
CREATE OR REPLACE FUNCTION public.atualizar_pontos_cache(p_partida uuid DEFAULT NULL) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  delete from public.pontos_cache where p_partida is null or partida_id = p_partida;
  insert into public.pontos_cache (sumula_id, partida_id, atleta_id, pontos, presente)
  select v.sumula_id, v.partida_id, v.atleta_id, v.pontos, coalesce(s.presente, false)
  from public.pontos_atleta_partida v
  join public.partidas m on m.id = v.partida_id
  join public.sumula s on s.id = v.sumula_id
  where m.status::text = 'finalizada'
    and (p_partida is null or v.partida_id = p_partida)
  on conflict (sumula_id) do update
     set partida_id = excluded.partida_id, atleta_id = excluded.atleta_id,
         pontos = excluded.pontos, presente = excluded.presente;
end;
$$;
ALTER FUNCTION public.atualizar_pontos_cache(uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.atualizar_pontos_cache(uuid) FROM PUBLIC, anon, authenticated;
GRANT ALL ON FUNCTION public.atualizar_pontos_cache(uuid) TO service_role;

-- Toda mudança de status da partida (finalizar, reabrir) refaz os pontos dela
CREATE OR REPLACE FUNCTION public.trg_partida_pontos_cache() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  begin
    perform public.atualizar_pontos_cache(new.id);
  exception when others then
    raise warning 'atualizar_pontos_cache(%) falhou: %', new.id, sqlerrm;
  end;
  return new;
end;
$$;
ALTER FUNCTION public.trg_partida_pontos_cache() OWNER TO postgres;

drop trigger if exists partida_pontos_cache on public.partidas;
create trigger partida_pontos_cache after update of status on public.partidas
  for each row when (new.status::text is distinct from old.status::text)
  execute function public.trg_partida_pontos_cache();

-- Enche tudo agora (as partidas que já foram finalizadas)
select public.atualizar_pontos_cache(null);


-- ---------------------------------------------------------------------
-- 2. A lista de atletas lendo os pontos guardados (o mesmo resultado da 0011)
-- ---------------------------------------------------------------------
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
                'historico',     coalesce(h.historico, '[]'::jsonb),
                'partidas',      coalesce(h.partidas, '[]'::jsonb),
                'pontos_rodada', (
                    select max(c.pontos)
                    from atual t
                    join public.pontos_cache c on c.partida_id = t.id and c.atleta_id = a.id
                    where t.finalizada and c.presente
                )
            ) as item
        from public.atletas a
        left join lateral (
            select jsonb_agg(c.pontos order by m.data_hora, m.id) as historico,
                   jsonb_agg(m.id     order by m.data_hora, m.id) as partidas
            from public.pontos_cache c
            join public.partidas m on m.id = c.partida_id
            where c.atleta_id = a.id
        ) h on true
        where a.ativo
          and auth.uid() is not null
    ) x;
$$;
ALTER FUNCTION public.mercado_atletas() OWNER TO postgres;


-- ---------------------------------------------------------------------
-- 3. O recálculo de todos os times: só o admin à vontade
-- ---------------------------------------------------------------------
create table if not exists public.controle_sincronizacao (
    chave    text primary key,
    feito_em timestamptz not null default now()
);
alter table public.controle_sincronizacao enable row level security;
revoke all on table public.controle_sincronizacao from anon, authenticated;

CREATE OR REPLACE FUNCTION public.torcida_sincronizar_todos() RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  r record;
begin
  if auth.uid() is null then raise exception 'Não autenticado'; end if;
  -- app antigo abrindo o Ranking: no máximo uma vez a cada 10 minutos
  if not public.is_admin() and exists (select 1 from public.controle_sincronizacao
                                       where chave = 'todos' and feito_em > now() - interval '10 minutes') then
    return;
  end if;
  -- nunca dois recálculos de todos ao mesmo tempo: quem chega depois só volta
  if not pg_try_advisory_xact_lock(hashtext('torcida:todos')) then
    return;
  end if;
  for r in select id from public.perfis loop
    begin
      perform public.torcida_sincronizar_usuario(r.id);
    exception when others then
      raise warning 'torcida_sincronizar_usuario(%) falhou: %', r.id, sqlerrm;
    end;
  end loop;
  insert into public.controle_sincronizacao (chave, feito_em) values ('todos', now())
  on conflict (chave) do update set feito_em = now();
end $$;
ALTER FUNCTION public.torcida_sincronizar_todos() OWNER TO postgres;

-- O do seu time (Home e Clube do app antigo): no máximo uma vez a cada 5 minutos por pessoa
CREATE OR REPLACE FUNCTION public.torcida_sincronizar() RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_chave text;
begin
  if auth.uid() is null then raise exception 'Não autenticado'; end if;
  v_chave := 'u:' || auth.uid()::text;
  -- passou dos 5 minutos, ou falta registrar alguma partida finalizada para você (antes de salvar uma escalação
  -- nova o app pede isto para a antiga valer nas partidas que já passaram: aí nunca pula)
  if not exists (select 1 from public.controle_sincronizacao
                 where chave = v_chave and feito_em > now() - interval '5 minutes')
     or exists (select 1 from public.partidas p
                where p.status::text = 'finalizada' and p.conta_cartola
                  and not exists (select 1 from public.torcida_rodadas t
                                  where t.usuario_id = auth.uid() and t.partida_id = p.id)
                  and exists (select 1 from public.escalacoes_salvas e
                              where e.perfil_id = auth.uid() and (p.data_hora is null or e.criado_em <= p.data_hora))) then
    perform public.torcida_sincronizar_usuario(auth.uid());
    insert into public.controle_sincronizacao (chave, feito_em) values (v_chave, now())
    on conflict (chave) do update set feito_em = now();
  end if;
  return public.minha_torcida();
end $$;
ALTER FUNCTION public.torcida_sincronizar() OWNER TO postgres;

-- O botão "Recalcular pontos" do Admin: refaz os pontos guardados e a torcida de todos os times
CREATE OR REPLACE FUNCTION public.recalcular_tudo() RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_partidas int;
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores.';
  end if;
  perform public.atualizar_pontos_cache(null);
  select count(distinct partida_id) into v_partidas from public.pontos_cache;
  perform public.torcida_sincronizar_todos();
  return jsonb_build_object('partidas', v_partidas, 'times', (select count(*) from public.perfis));
end $$;
ALTER FUNCTION public.recalcular_tudo() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.recalcular_tudo() FROM PUBLIC, anon;
GRANT ALL ON FUNCTION public.recalcular_tudo() TO authenticated;
GRANT ALL ON FUNCTION public.recalcular_tudo() TO service_role;
