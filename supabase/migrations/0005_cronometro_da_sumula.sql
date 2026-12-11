-- 0005: o cronômetro da súmula (vindo do Rivvals).
--
-- Cada TEMPO do jogo (1º e 2º) é um "período". O banco guarda a HORA em que ele começou, quando
-- pausou e quanto já ficou pausado, e não o tempo que falta. Por isso o cronômetro continua certo
-- com o celular bloqueado, com o app fechado ou aberto em outro aparelho:
--
--   passou = (fim, ou pausa, ou agora) - início - tempo pausado
--   falta  = duração + acréscimo - passou
--
-- As funções devolvem também a hora do servidor ("agora"), para o app corrigir o relógio do celular.
-- O minuto de cada lance continua sendo gravado no lance (0004); o cronômetro só o preenche sozinho.
--
-- Pode rodar mais de uma vez. Precisa da 0001 (partidas e eh_admin()).

create table if not exists public.sumula_periodos (
    id                  uuid primary key default gen_random_uuid(),
    partida_id          uuid not null references public.partidas(id) on delete cascade,
    numero              smallint not null check (numero between 1 and 2),        -- 1º ou 2º tempo
    duracao_segundos    integer not null check (duracao_segundos between 60 and 7200),
    acrescimo_segundos  integer not null default 0 check (acrescimo_segundos between 0 and 3600),
    iniciado_em         timestamptz not null default now(),
    pausado_em          timestamptz,                                               -- vazio = correndo
    pausado_segundos    integer not null default 0 check (pausado_segundos >= 0),
    encerrado_em        timestamptz,
    unique (partida_id, numero)
);

-- Só um tempo aberto por partida.
create unique index if not exists sumula_periodos_um_aberto
    on public.sumula_periodos (partida_id) where encerrado_em is null;

alter table public.sumula_periodos enable row level security;

drop policy if exists sumula_periodos_ler on public.sumula_periodos;
create policy sumula_periodos_ler on public.sumula_periodos
    for select to authenticated using (true);

revoke all on public.sumula_periodos from anon;
revoke insert, update, delete on public.sumula_periodos from authenticated;
grant select on public.sumula_periodos to authenticated;

-- O cronômetro da partida: {agora, periodos: [{id, numero, duracao_segundos, acrescimo_segundos,
-- iniciado_em, pausado_em, pausado_segundos, encerrado_em}]} (na ordem dos tempos).
create or replace function public.cronometro_da_partida(p_partida uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'public'
as $$
    select case when auth.uid() is null then null else jsonb_build_object(
        'agora', now(),
        'periodos', coalesce((
            select jsonb_agg(jsonb_build_object(
                       'id', p.id,
                       'numero', p.numero,
                       'duracao_segundos', p.duracao_segundos,
                       'acrescimo_segundos', p.acrescimo_segundos,
                       'iniciado_em', p.iniciado_em,
                       'pausado_em', p.pausado_em,
                       'pausado_segundos', p.pausado_segundos,
                       'encerrado_em', p.encerrado_em)
                   order by p.numero)
            from sumula_periodos p
            where p.partida_id = p_partida), '[]'::jsonb)) end;
$$;

-- Começa o próximo tempo (1º, depois 2º). Já tem um correndo: erro (dois toques não criam dois).
create or replace function public.iniciar_periodo(p_partida uuid, p_duracao_segundos integer)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
    v_status text;
    v_numero integer;
begin
    if not public.eh_admin() then
        raise exception 'Só o admin pode mexer no cronômetro.';
    end if;

    -- Trava a partida: dois "Começar" ao mesmo tempo esperam um pelo outro.
    select status::text into v_status from partidas where id = p_partida for update;
    if not found then
        raise exception 'Partida não encontrada.';
    end if;
    if v_status in ('finalizada', 'cancelada') then
        raise exception 'A partida já está %: não dá para começar o cronômetro.', v_status;
    end if;
    if p_duracao_segundos is null or p_duracao_segundos not between 60 and 7200 then
        raise exception 'O tempo tem de ser de 1 a 120 minutos.';
    end if;
    if exists (select 1 from sumula_periodos where partida_id = p_partida and encerrado_em is null) then
        raise exception 'O cronômetro já está correndo nesta partida.';
    end if;

    select coalesce(max(numero), 0) + 1 into v_numero from sumula_periodos where partida_id = p_partida;
    if v_numero > 2 then
        raise exception 'O jogo só tem dois tempos.';
    end if;

    insert into sumula_periodos (partida_id, numero, duracao_segundos)
    values (p_partida, v_numero, p_duracao_segundos);

    return public.cronometro_da_partida(p_partida);
end;
$$;

-- Mexe num tempo:
--   pausar | continuar (o tempo parado não conta) | mais_um_minuto (acréscimo)
--   encerrar | reabrir (só o último; volta pausado) | apagar (só o último e ainda aberto: começou sem querer)
create or replace function public.mexer_no_periodo(p_periodo uuid, p_acao text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
    p sumula_periodos%rowtype;
begin
    if not public.eh_admin() then
        raise exception 'Só o admin pode mexer no cronômetro.';
    end if;

    select * into p from sumula_periodos where id = p_periodo for update;
    if not found then
        raise exception 'Esse tempo não existe mais. Recarregue a súmula.';
    end if;

    case p_acao
        when 'pausar' then
            if p.encerrado_em is not null then raise exception 'Esse tempo já foi encerrado.'; end if;
            if p.pausado_em is null then
                update sumula_periodos set pausado_em = now() where id = p.id;
            end if;

        when 'continuar' then
            if p.encerrado_em is not null then raise exception 'Esse tempo já foi encerrado.'; end if;
            if p.pausado_em is not null then
                update sumula_periodos
                set pausado_segundos = pausado_segundos + round(extract(epoch from now() - p.pausado_em))::int,
                    pausado_em = null
                where id = p.id;
            end if;

        when 'mais_um_minuto' then
            if p.encerrado_em is not null then raise exception 'Esse tempo já foi encerrado.'; end if;
            if p.acrescimo_segundos + 60 > 3600 then raise exception 'Acréscimo demais.'; end if;
            update sumula_periodos set acrescimo_segundos = acrescimo_segundos + 60 where id = p.id;

        when 'encerrar' then
            if p.encerrado_em is null then
                update sumula_periodos
                set pausado_segundos = pausado_segundos
                        + coalesce(round(extract(epoch from now() - p.pausado_em))::int, 0),
                    pausado_em = null,
                    encerrado_em = now()
                where id = p.id;
            end if;

        when 'reabrir' then
            if p.encerrado_em is null then
                return public.cronometro_da_partida(p.partida_id);
            end if;
            if exists (select 1 from sumula_periodos
                       where partida_id = p.partida_id and (numero > p.numero or encerrado_em is null)) then
                raise exception 'Só dá para reabrir o último tempo.';
            end if;
            -- Volta PAUSADO: o tempo em que ficou encerrado vira pausa ao continuar.
            update sumula_periodos set encerrado_em = null, pausado_em = p.encerrado_em where id = p.id;

        when 'apagar' then
            if p.encerrado_em is not null
               or exists (select 1 from sumula_periodos where partida_id = p.partida_id and numero > p.numero) then
                raise exception 'Só dá para apagar o tempo que acabou de começar.';
            end if;
            delete from sumula_periodos where id = p.id;

        else
            raise exception 'Ação inválida: %', p_acao;
    end case;

    return public.cronometro_da_partida(p.partida_id);
end;
$$;

revoke all on function public.cronometro_da_partida(uuid) from public, anon;
revoke all on function public.iniciar_periodo(uuid, integer) from public, anon;
revoke all on function public.mexer_no_periodo(uuid, text) from public, anon;
grant execute on function public.cronometro_da_partida(uuid) to authenticated;
grant execute on function public.iniciar_periodo(uuid, integer) to authenticated;
grant execute on function public.mexer_no_periodo(uuid, text) to authenticated;
