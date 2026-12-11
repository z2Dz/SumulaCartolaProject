-- 0004: os lances da súmula, um a um (a linha do tempo do jogo).
--
-- Até aqui o banco só guardava os TOTAIS de cada jogador na súmula (gols do 1º tempo,
-- cartões...). A tela da súmula montava a linha do tempo na memória e, ao reabrir, só
-- conseguia uma ordem aproximada. Agora cada lance fica guardado aqui, na ordem do jogo,
-- com o tempo, o minuto (opcional) e quem deu a assistência.
--
-- A tabela `sumula` continua sendo a fonte dos pontos (cartola, mercado, técnico): nada
-- disso muda. Esta tabela é só a linha do tempo. O app salva as duas juntas; se um dia
-- elas não baterem, a tela volta a montar a linha pelos totais.
--
-- Pode rodar mais de uma vez. Precisa da 0001 (tabelas partidas, atletas, sumula e eh_admin()).

create table if not exists public.sumula_lances (
    id             uuid primary key default gen_random_uuid(),
    partida_id     uuid not null references public.partidas(id) on delete cascade,
    ordem          integer not null,
    atleta_id      uuid not null references public.atletas(id) on delete cascade,
    lado           text not null check (lado in ('casa', 'visitante')),
    tipo           text not null check (tipo in (
                       'gol', 'gol_contra', 'assistencia', 'chute_gol', 'defesa',
                       'penalti_cometido', 'penalti_perdido', 'amarelo', 'azul', 'vermelho',
                       'passe_certo', 'falta_cometida', 'desarme')),
    tempo          smallint not null default 0 check (tempo between 0 and 2),   -- 0 = sem tempo
    minuto         smallint check (minuto between 0 and 200),
    assistente_id  uuid references public.atletas(id) on delete set null,       -- só no gol
    criado_em      timestamptz not null default now(),
    unique (partida_id, ordem)
);

create index if not exists sumula_lances_partida_idx on public.sumula_lances (partida_id, ordem);

alter table public.sumula_lances enable row level security;

-- Ler: qualquer conta logada (a linha do tempo aparece nas Estatísticas).
drop policy if exists sumula_lances_ler on public.sumula_lances;
create policy sumula_lances_ler on public.sumula_lances
    for select to authenticated using (true);

-- Escrever: só pela função salvar_lances (admin).
revoke all on public.sumula_lances from anon;
revoke insert, update, delete on public.sumula_lances from authenticated;
grant select on public.sumula_lances to authenticated;

-- Troca TODOS os lances da partida pelos que vieram (na ordem da lista).
-- p_lances: [{atleta_id, lado, tipo, tempo, minuto, assistente_id}, ...]
-- Lance de quem não está na súmula da partida é ignorado (o atleta saiu da súmula).
create or replace function public.salvar_lances(p_partida uuid, p_lances jsonb)
returns integer
language plpgsql
security definer
set search_path to 'public'
as $$
declare
    v_qtd integer;
begin
    if not public.eh_admin() then
        raise exception 'Só o admin pode mexer na súmula.';
    end if;
    if not exists (select 1 from partidas where id = p_partida) then
        raise exception 'Partida não encontrada.';
    end if;
    if p_lances is null or jsonb_typeof(p_lances) <> 'array' then
        raise exception 'Lista de lances inválida.';
    end if;

    delete from sumula_lances where partida_id = p_partida;

    insert into sumula_lances (partida_id, ordem, atleta_id, lado, tipo, tempo, minuto, assistente_id)
    select p_partida,
           e.n,
           (e.v->>'atleta_id')::uuid,
           e.v->>'lado',
           e.v->>'tipo',
           coalesce((e.v->>'tempo')::smallint, 0),
           nullif(e.v->>'minuto', '')::smallint,
           case when e.v->>'tipo' = 'gol' then nullif(e.v->>'assistente_id', '')::uuid end
    from jsonb_array_elements(p_lances) with ordinality as e(v, n)
    where exists (select 1 from sumula s
                  where s.partida_id = p_partida
                    and s.atleta_id = (e.v->>'atleta_id')::uuid);

    get diagnostics v_qtd = row_count;
    return v_qtd;
end;
$$;

-- Os lances da partida, na ordem do jogo, já com os nomes.
create or replace function public.obter_lances(p_partida uuid)
returns table (
    atleta_id uuid, nome text, lado text, tipo text, tempo smallint, minuto smallint,
    assistente_id uuid, assistente_nome text
)
language sql
stable
security definer
set search_path to 'public'
as $$
    select l.atleta_id, a.nome, l.lado, l.tipo, l.tempo, l.minuto,
           l.assistente_id, ass.nome
    from sumula_lances l
    join atletas a on a.id = l.atleta_id
    left join atletas ass on ass.id = l.assistente_id
    where l.partida_id = p_partida
      and auth.uid() is not null
    order by l.ordem;
$$;

revoke all on function public.salvar_lances(uuid, jsonb) from public, anon;
revoke all on function public.obter_lances(uuid) from public, anon;
grant execute on function public.salvar_lances(uuid, jsonb) to authenticated;
grant execute on function public.obter_lances(uuid) to authenticated;
