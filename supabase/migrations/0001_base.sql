-- =====================================================================
-- 0001_base.sql: retrato do banco em 11/12/2026 (pg_dump --schema-only).
-- JÁ ESTÁ APLICADO no Supabase de produção. Não rode de novo lá.
-- Serve de ponto de partida: toda mudança nova vira um arquivo
-- numerado (0002_..., 0003_...) nesta pasta.
-- =====================================================================
--
-- PostgreSQL database dump
--


-- Dumped from database version 17.11
-- Dumped by pg_dump version 18.4

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: public; Type: SCHEMA; Schema: -; Owner: pg_database_owner
--

CREATE SCHEMA public;


ALTER SCHEMA public OWNER TO pg_database_owner;

--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: pg_database_owner
--

COMMENT ON SCHEMA public IS 'standard public schema';


--
-- Name: status_partida; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.status_partida AS ENUM (
    'agendada',
    'em_andamento',
    'finalizada',
    'cancelada'
);


ALTER TYPE public.status_partida OWNER TO postgres;

--
-- Name: _definir_status(uuid, text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public._definir_status(p_partida uuid, p_status text) RETURNS void
    LANGUAGE plpgsql
    AS $_$
begin
    execute format('update partidas set status = $2::%s where id = $1',
                   public._tipo_coluna('public.partidas', 'status'))
        using p_partida, p_status;
end $_$;


ALTER FUNCTION public._definir_status(p_partida uuid, p_status text) OWNER TO postgres;

--
-- Name: _historico_garantir_jogador(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public._historico_garantir_jogador(p_atleta uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_jog bigint; v_nome text; v_ativo boolean;
begin
  select id into v_jog from public.historico_jogadores where atleta_id = p_atleta order by id limit 1;
  if v_jog is not null then return v_jog; end if;

  select nome, ativo into v_nome, v_ativo from public.atletas where id = p_atleta;
  if v_nome is null then return null; end if;

  select j.id into v_jog
    from public.historico_jogadores j
   where j.atleta_id is null
     and (public.historico_normaliza(j.nome_planilha) = public.historico_normaliza(v_nome)
          or public.historico_normaliza(coalesce(j.nome, '')) = public.historico_normaliza(v_nome)
          or exists (select 1 from public.historico_apelidos p
                      where public.historico_normaliza(p.nome_planilha) = public.historico_normaliza(j.nome_planilha)
                        and public.historico_normaliza(p.nome_atleta) = public.historico_normaliza(v_nome)))
   order by j.id limit 1;

  if v_jog is not null then
    update public.historico_jogadores set atleta_id = p_atleta where id = v_jog;
    return v_jog;
  end if;

  insert into public.historico_jogadores (linha_origem, nome_planilha, nome, atleta_id, ativo)
  select coalesce(max(linha_origem), 0) + 1, v_nome, v_nome, p_atleta, coalesce(v_ativo, false)
    from public.historico_jogadores
  returning id into v_jog;
  return v_jog;
end $$;


ALTER FUNCTION public._historico_garantir_jogador(p_atleta uuid) OWNER TO postgres;

--
-- Name: _historico_gatilho(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public._historico_gatilho() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_ano int;
begin
  begin
    for v_ano in select distinct ano from public.historico_gols where gols_base is not null and ano is not null loop
      perform public._historico_recalcular(v_ano);
    end loop;
  exception when others then
    raise warning 'historico: nao atualizou (%)', sqlerrm;
  end;
  return null;
end $$;


ALTER FUNCTION public._historico_gatilho() OWNER TO postgres;

--
-- Name: _historico_gatilho_atleta(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public._historico_gatilho_atleta() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  begin
    perform public._historico_garantir_jogador(new.id);
  exception when others then
    raise warning 'historico: atleta % sem linha (%)', new.id, sqlerrm;
  end;
  return null;
end $$;


ALTER FUNCTION public._historico_gatilho_atleta() OWNER TO postgres;

--
-- Name: _historico_recalcular(integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public._historico_recalcular(p_ano integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_desde date := make_date(p_ano, 6, 1);
  r record; v_jog bigint;
  v_criados int := 0; v_atualizados int := 0;
begin
  -- anos sem gols_base seguem a logica antiga (ver historico_sincronizar_temporada)
  if not exists (select 1 from public.historico_gols where ano = p_ano and gols_base is not null) then
    return jsonb_build_object('atualizados', 0, 'criados', 0, 'base', false);
  end if;

  -- volta todo mundo ao valor da planilha; assim correcoes e reaberturas nao deixam gol sobrando
  update public.historico_gols set gols = gols_base where ano = p_ano and gols_base is not null;

  for r in
    select x.atleta_id, a.nome, sum(x.gols)::int as gols
      from (
        select ta.atleta_id, ta.gols
          from public.temporada_jogo_atletas ta
          join public.temporada_jogos j on j.id = ta.jogo_id
         where extract(year from j.data) = p_ano and j.data >= v_desde
        union all
        select s.atleta_id, coalesce(s.gols_1t, 0) + coalesce(s.gols_2t, 0)
          from public.sumula s
          join public.partidas p on p.id = s.partida_id
         where p.status = 'finalizada'
           and extract(year from (p.data_hora at time zone 'America/Sao_Paulo')) = p_ano
           and (p.data_hora at time zone 'America/Sao_Paulo')::date >= v_desde
      ) x
      join public.atletas a on a.id = x.atleta_id
     group by x.atleta_id, a.nome
    having sum(x.gols) > 0
  loop
    select id into v_jog from public.historico_jogadores where atleta_id = r.atleta_id order by id limit 1;

    if v_jog is null then
      select j.id into v_jog
        from public.historico_jogadores j
       where j.atleta_id is null
         and (public.historico_normaliza(j.nome_planilha) = public.historico_normaliza(r.nome)
              or public.historico_normaliza(coalesce(j.nome, '')) = public.historico_normaliza(r.nome)
              or exists (select 1 from public.historico_apelidos p
                          where public.historico_normaliza(p.nome_planilha) = public.historico_normaliza(j.nome_planilha)
                            and public.historico_normaliza(p.nome_atleta) = public.historico_normaliza(r.nome)))
       order by j.id limit 1;

      if v_jog is not null then
        update public.historico_jogadores set atleta_id = r.atleta_id where id = v_jog;
      else
        insert into public.historico_jogadores (linha_origem, nome_planilha, nome, atleta_id, ativo)
        select coalesce(max(linha_origem), 0) + 1, r.nome, r.nome, r.atleta_id,
               coalesce((select a.ativo from public.atletas a where a.id = r.atleta_id), false)
          from public.historico_jogadores
        returning id into v_jog;
        v_criados := v_criados + 1;
      end if;
    end if;

    update public.historico_gols
       set gols = coalesce(gols_base, 0) + r.gols
     where jogador_id = v_jog and ano = p_ano;
    if not found then
      insert into public.historico_gols (jogador_id, ano, gols, gols_base) values (v_jog, p_ano, r.gols, 0);
    end if;
    v_atualizados := v_atualizados + 1;
  end loop;

  return jsonb_build_object('atualizados', v_atualizados, 'criados', v_criados, 'base', true);
end $$;


ALTER FUNCTION public._historico_recalcular(p_ano integer) OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: atletas; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.atletas (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    nome text NOT NULL,
    ativo boolean DEFAULT true NOT NULL,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    foto_url text,
    posicoes text[] DEFAULT '{}'::text[] NOT NULL,
    valor_inicial numeric(8,2) DEFAULT 8.00 NOT NULL,
    time_tecnico text,
    CONSTRAINT atletas_time_tecnico_chk CHECK (((time_tecnico IS NULL) OR (time_tecnico = ANY (ARRAY['casa'::text, 'visitante'::text])))),
    CONSTRAINT atletas_valor_inicial_check CHECK ((valor_inicial >= (0)::numeric))
);


ALTER TABLE public.atletas OWNER TO postgres;

--
-- Name: COLUMN atletas.valor_inicial; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.atletas.valor_inicial IS 'Valor do atleta antes de qualquer partida. Valorização/desvalorização é calculada a partir dele.';


--
-- Name: _posicoes_atleta(public.atletas); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public._posicoes_atleta(a public.atletas) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    select to_jsonb(case
        when cardinality(a.posicoes) > 0 then a.posicoes
        when to_jsonb(a) ->> 'posicao' is not null then array[to_jsonb(a) ->> 'posicao']
        else '{}'::text[] end)
$$;


ALTER FUNCTION public._posicoes_atleta(a public.atletas) OWNER TO postgres;

--
-- Name: _recalcular_placar(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public._recalcular_placar(p_partida uuid) RETURNS void
    LANGUAGE plpgsql
    AS $$
declare v_casa int; v_vis int;
begin
    select coalesce(sum(coalesce(gols_1t,0) + coalesce(gols_2t,0)) filter (where lado::text = 'casa'), 0),
           coalesce(sum(coalesce(gols_1t,0) + coalesce(gols_2t,0)) filter (where lado::text = 'visitante'), 0)
      into v_casa, v_vis
      from sumula where partida_id = p_partida;
    update partidas set placar_casa = v_casa, placar_visitante = v_vis where id = p_partida;
end $$;


ALTER FUNCTION public._recalcular_placar(p_partida uuid) OWNER TO postgres;

--
-- Name: _sou_admin(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public._sou_admin() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
    select coalesce((select eh_admin from perfis where id = auth.uid()), false)
$$;


ALTER FUNCTION public._sou_admin() OWNER TO postgres;

--
-- Name: _time_real(text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public._time_real(p_nome text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v text;
begin
    select id::text into v from times_reais where lower(nome) = lower(p_nome) limit 1;
    if v is null then
        insert into times_reais (nome) values (p_nome) returning id::text into v;
    end if;
    return v;
end $$;


ALTER FUNCTION public._time_real(p_nome text) OWNER TO postgres;

--
-- Name: _tipo_coluna(regclass, text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public._tipo_coluna(p_tabela regclass, p_coluna text) RETURNS text
    LANGUAGE sql STABLE
    AS $$
    select format_type(atttypid, atttypmod)
    from pg_attribute
    where attrelid = p_tabela and attname = p_coluna and not attisdropped
$$;


ALTER FUNCTION public._tipo_coluna(p_tabela regclass, p_coluna text) OWNER TO postgres;

--
-- Name: admin_atletas(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.admin_atletas() RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
    if not public._sou_admin() then raise exception 'Apenas administradores.'; end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object(
            'id', a.id, 'nome', a.nome, 'foto_url', a.foto_url, 'posicoes', public._posicoes_atleta(a))
            order by a.nome)
        from atletas a), '[]'::jsonb);
end $$;


ALTER FUNCTION public.admin_atletas() OWNER TO postgres;

--
-- Name: admin_atletas_todos(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.admin_atletas_todos() RETURNS TABLE(id uuid, nome text, foto_url text, posicoes text[], ativo boolean)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores.';
  end if;

  return query
    select a.id, a.nome::text, a.foto_url::text, a.posicoes::text[], a.ativo
      from public.atletas a
     order by lower(a.nome);
end;
$$;


ALTER FUNCTION public.admin_atletas_todos() OWNER TO postgres;

--
-- Name: admin_historico(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.admin_historico() RETURNS TABLE(ano integer, mes integer, atleta_id uuid, nome text, jogos integer, gols integer, amarelos integer, azuis integer, vermelhos integer, partidas_mes integer)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
    if not public.is_admin() then
        raise exception 'Apenas administradores.';
    end if;

    return query
    with base as (
        select p.id as pid,
               extract(year  from p.data_hora at time zone 'America/Sao_Paulo')::int as a,
               extract(month from p.data_hora at time zone 'America/Sao_Paulo')::int as m,
               s.atleta_id as aid,
               coalesce(s.gols_1t, 0)     + coalesce(s.gols_2t, 0)     as g,
               coalesce(s.amarelo_1t, 0)  + coalesce(s.amarelo_2t, 0)  as am,
               coalesce(s.azul_1t, 0)     + coalesce(s.azul_2t, 0)     as az,
               coalesce(s.vermelho_1t, 0) + coalesce(s.vermelho_2t, 0) as ve
        from sumula s
        join partidas p on p.id = s.partida_id
        where p.status = 'finalizada' and p.data_hora is not null
    )
    select b.a, b.m, b.aid, at.nome::text,
           count(*)::int, sum(b.g)::int, sum(b.am)::int, sum(b.az)::int, sum(b.ve)::int,
           (select count(distinct b2.pid) from base b2 where b2.a = b.a and b2.m = b.m)::int
    from base b
    join atletas at on at.id = b.aid
    group by b.a, b.m, b.aid, at.nome
    order by b.a desc, b.m desc, at.nome;
end;
$$;


ALTER FUNCTION public.admin_historico() OWNER TO postgres;

--
-- Name: admin_partidas(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.admin_partidas() RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
    if not public._sou_admin() then raise exception 'Apenas administradores.'; end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object(
            'id', p.id, 'rodada', p.numero_rodada, 'data_hora', p.data_hora, 'status', p.status::text,
            'placar_casa', p.placar_casa, 'placar_visitante', p.placar_visitante,
            'n_chegada', (select count(*) from ordem_chegada c where c.partida_id = p.id),
            'n_sumula',  (select count(*) from sumula s where s.partida_id = p.id))
            order by p.data_hora desc)
        from partidas p), '[]'::jsonb);
end $$;


ALTER FUNCTION public.admin_partidas() OWNER TO postgres;

--
-- Name: admin_partidas_totais(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.admin_partidas_totais() RETURNS TABLE(partida_id uuid, gols integer, amarelos integer, azuis integer, vermelhos integer)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores.';
  end if;

  return query
  select s.partida_id,
         coalesce(sum(s.gols_1t + s.gols_2t), 0)::int,
         coalesce(sum(s.amarelo_1t + s.amarelo_2t), 0)::int,
         coalesce(sum(s.azul_1t + s.azul_2t), 0)::int,
         coalesce(sum(s.vermelho_1t + s.vermelho_2t), 0)::int
  from public.sumula s
  group by s.partida_id;
end;
$$;


ALTER FUNCTION public.admin_partidas_totais() OWNER TO postgres;

--
-- Name: criar_partida(timestamp with time zone, integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.criar_partida(p_data_hora timestamp with time zone, p_numero_rodada integer DEFAULT NULL::integer) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
declare
    v_id uuid; v_rodada int;
    v_tipo_fk text := public._tipo_coluna('public.partidas', 'time_casa_id');
begin
    if not public._sou_admin() then raise exception 'Apenas administradores.'; end if;
    if p_data_hora is null then raise exception 'Informe a data e a hora.'; end if;

    v_rodada := coalesce(p_numero_rodada, (select coalesce(max(numero_rodada), 0) + 1 from partidas));

    if v_tipo_fk is not null then
        -- partidas aponta para times_reais (time_casa_id / time_visitante_id)
        execute format(
            'insert into partidas (numero_rodada, data_hora, time_casa_id, time_visitante_id)
             values ($1, $2, $3::%1$s, $4::%1$s) returning id', v_tipo_fk)
            into v_id
            using v_rodada, p_data_hora, public._time_real('Vermelho'), public._time_real('Amarelo');
    elsif public._tipo_coluna('public.partidas', 'time_casa') in ('text', 'character varying') then
        insert into partidas (numero_rodada, data_hora, time_casa, time_visitante)
        values (v_rodada, p_data_hora, 'Vermelho', 'Amarelo') returning id into v_id;
    else
        insert into partidas (numero_rodada, data_hora) values (v_rodada, p_data_hora) returning id into v_id;
    end if;
    return v_id;
end $_$;


ALTER FUNCTION public.criar_partida(p_data_hora timestamp with time zone, p_numero_rodada integer) OWNER TO postgres;

--
-- Name: criar_perfil_novo_usuario(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.criar_perfil_novo_usuario() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
    v_nome_usuario text := lower(trim(new.raw_user_meta_data->>'nome_usuario'));
begin
    insert into public.perfis (id, nome_usuario, nome_time, eh_admin)
    values (
        new.id,
        v_nome_usuario,
        coalesce(nullif(trim(new.raw_user_meta_data->>'nome_time'), ''), v_nome_usuario),
        false
    );
    return new;
end;
$$;


ALTER FUNCTION public.criar_perfil_novo_usuario() OWNER TO postgres;

--
-- Name: definir_atleta_ativo(uuid, boolean); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.definir_atleta_ativo(p_atleta uuid, p_ativo boolean) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem alterar atletas.';
  end if;

  update public.atletas set ativo = coalesce(p_ativo, false) where id = p_atleta;

  if not found then
    raise exception 'Atleta não encontrado.';
  end if;
end;
$$;


ALTER FUNCTION public.definir_atleta_ativo(p_atleta uuid, p_ativo boolean) OWNER TO postgres;

--
-- Name: definir_mercado(boolean); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.definir_mercado(p_aberto boolean) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
    if auth.uid() is null
       or not coalesce((select eh_admin from public.perfis where id = auth.uid()), false) then
        raise exception 'Apenas administradores podem abrir ou fechar o mercado.';
    end if;

    update public.mercado_config
       set aberto = p_aberto, atualizado_em = now(), atualizado_por = auth.uid()
     where id;

    return p_aberto;
end;
$$;


ALTER FUNCTION public.definir_mercado(p_aberto boolean) OWNER TO postgres;

--
-- Name: definir_ordem_chegada(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.definir_ordem_chegada() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
    if new.ordem_chegada is null then
        select coalesce(max(ordem_chegada), 0) + 1
          into new.ordem_chegada
          from public.sumula
         where partida_id = new.partida_id;
    end if;
    return new;
end;
$$;


ALTER FUNCTION public.definir_ordem_chegada() OWNER TO postgres;

--
-- Name: definir_time_tecnico(uuid, text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.definir_time_tecnico(p_atleta uuid, p_time text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
    if not exists (select 1 from public.perfis where id = auth.uid() and eh_admin) then
        raise exception 'Só o admin pode definir o time do técnico.';
    end if;
    if p_time is not null and p_time not in ('casa', 'visitante') then
        raise exception 'Time inválido: use Vermelho ou Amarelo.';
    end if;
    update public.atletas set time_tecnico = p_time where id = p_atleta;
end $$;


ALTER FUNCTION public.definir_time_tecnico(p_atleta uuid, p_time text) OWNER TO postgres;

--
-- Name: dono_escalacao_aberta(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.dono_escalacao_aberta(p_escalacao_id uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
    select exists (
        select 1 from public.escalacoes e
        where e.id = p_escalacao_id
          and e.usuario_id = auth.uid()
          and public.mercado_esta_aberto(e.partida_id)
    );
$$;


ALTER FUNCTION public.dono_escalacao_aberta(p_escalacao_id uuid) OWNER TO postgres;

--
-- Name: editar_atleta(uuid, text, text[], text, boolean); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.editar_atleta(p_atleta uuid, p_nome text, p_posicoes text[], p_foto_url text DEFAULT NULL::text, p_remover_foto boolean DEFAULT false) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
declare
  v_nome   text := btrim(coalesce(p_nome, ''));
  v_pos    text[];
  v_preco  numeric;
  v_linha  atletas%rowtype;
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem editar atletas.';
  end if;

  if v_nome = '' then
    raise exception 'Informe o nome do atleta.';
  end if;

  -- normaliza posições (maiúsculas, MC vira MEI) e tira repetidas
  select coalesce(array_agg(distinct case when upper(btrim(x)) = 'MC' then 'MEI' else upper(btrim(x)) end), '{}')
    into v_pos
    from unnest(coalesce(p_posicoes, '{}')) as x
   where btrim(x) <> '';

  if coalesce(array_length(v_pos, 1), 0) = 0 then
    raise exception 'Escolha ao menos uma posição.';
  end if;

  update atletas
     set nome     = v_nome,
         posicoes = v_pos,
         foto_url = case
                      when p_remover_foto then null
                      when p_foto_url is not null and p_foto_url <> '' then p_foto_url
                      else foto_url
                    end
   where id = p_atleta;

  if not found then
    raise exception 'Atleta não encontrado.';
  end if;

  -- Preço inicial acompanha as posições (menor preço entre elas), se a função da migração 11 existir
  if to_regprocedure('public.preco_base_posicao(text)') is not null then
    execute 'select min(public.preco_base_posicao(p)) from unnest($1) as p' into v_preco using v_pos;
    if v_preco is not null then
      update atletas set valor_inicial = v_preco where id = p_atleta;
    end if;
  end if;

  select * into v_linha from atletas where id = p_atleta;

  return jsonb_build_object(
    'id', v_linha.id,
    'nome', v_linha.nome,
    'foto_url', v_linha.foto_url,
    'posicoes', to_jsonb(v_linha.posicoes)
  );
end;
$_$;


ALTER FUNCTION public.editar_atleta(p_atleta uuid, p_nome text, p_posicoes text[], p_foto_url text, p_remover_foto boolean) OWNER TO postgres;

--
-- Name: eh_admin(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.eh_admin() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
    select coalesce(
        (select p.eh_admin from public.perfis p where p.id = auth.uid()),
        false
    );
$$;


ALTER FUNCTION public.eh_admin() OWNER TO postgres;

--
-- Name: escalacao_do_usuario(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.escalacao_do_usuario(p_usuario uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_claims text := current_setting('request.jwt.claims', true);
  v_sub    text := current_setting('request.jwt.claim.sub', true);
  v_res    jsonb;
begin
  if auth.uid() is null then
    raise exception 'É preciso estar logado.';
  end if;

  perform set_config('request.jwt.claims',
                     jsonb_build_object('sub', p_usuario::text, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', p_usuario::text, true);

  select to_jsonb(x) into v_res from public.minha_ultima_escalacao() as x limit 1;

  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);

  return v_res;
end;
$$;


ALTER FUNCTION public.escalacao_do_usuario(p_usuario uuid) OWNER TO postgres;

--
-- Name: escudo_valido(jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.escudo_valido(e jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    AS $_$
declare
  chaves_simbolo text[] := array[
    'nenhum','letras','bola','estrela','raio','coroa','coracao','chama',
    'estrela4','losango','chevron','listras','cruz','trofeu','sol','lua','espada',
    'castelo','hexagono','bandeira','triangulo','folha','montanha','alvo',
    'aguia','leao','lobo','touro','tubarao','coruja','pata',
    'martelo','chave_inglesa','machado','pa','picareta','engrenagem','chave_fenda','bigorna'];
  padroes text[] := array['liso','listras_v','listras_h','metade_v','metade_h','diagonal','faixa','xadrez','chevron'];
  item jsonb;
  k text;
begin
  if e is null then return true; end if;
  if jsonb_typeof(e) <> 'object' then return false; end if;

  -- formato: antigos ou e01..e25
  if coalesce(e->>'forma','') !~ '^(classico|redondo|moderno|hexagono|brasao|arredondado|e(0[1-9]|1[0-9]|2[0-5]))$' then return false; end if;
  if not (coalesce(e->>'padrao','liso') = any(padroes)) then return false; end if;
  if not (coalesce(e->>'simbolo','nenhum') = any(chaves_simbolo)) then return false; end if;
  if coalesce(e->>'sigla','') !~ '^[A-Z0-9]{0,3}$' then return false; end if;

  -- cores #rrggbb
  foreach k in array array['cor1','cor2','cor_borda','cor_simbolo'] loop
    if e ? k and (e->>k) !~ '^#[0-9a-fA-F]{6}$' then return false; end if;
  end loop;

  -- escala (escudos antigos)
  if e ? 'escala' then
    if jsonb_typeof(e->'escala') <> 'number' or (e->>'escala')::numeric not between 50 and 150 then return false; end if;
  end if;

  -- símbolos posicionados: até 3, tamanho 10..35, posição dentro do escudo
  if e ? 'simbolos' then
    if jsonb_typeof(e->'simbolos') <> 'array' or jsonb_array_length(e->'simbolos') > 3 then return false; end if;
    for item in select * from jsonb_array_elements(e->'simbolos') loop
      if jsonb_typeof(item) <> 'object' then return false; end if;
      if not (coalesce(item->>'chave','') = any(chaves_simbolo)) or item->>'chave' = 'nenhum' then return false; end if;
      if jsonb_typeof(item->'x') <> 'number' or jsonb_typeof(item->'y') <> 'number' or jsonb_typeof(item->'tamanho') <> 'number' then return false; end if;
      if (item->>'x')::numeric not between 0 and 100 then return false; end if;
      if (item->>'y')::numeric not between 0 and 120 then return false; end if;
      if (item->>'tamanho')::numeric not between 10 and 35 then return false; end if;
    end loop;
  end if;

  return true;
end;
$_$;


ALTER FUNCTION public.escudo_valido(e jsonb) OWNER TO postgres;

--
-- Name: extrato_atleta(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.extrato_atleta(p_atleta uuid) RETURNS jsonb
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
                                 s.desarmes::integer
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


ALTER FUNCTION public.extrato_atleta(p_atleta uuid) OWNER TO postgres;

--
-- Name: fechar_mercado_ao_iniciar(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fechar_mercado_ao_iniciar() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
    if new.status <> 'agendada' then
        new.mercado_aberto := false;
    end if;
    return new;
end;
$$;


ALTER FUNCTION public.fechar_mercado_ao_iniciar() OWNER TO postgres;

--
-- Name: finalizar_partida(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.finalizar_partida(p_partida uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_ano integer;
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores.';
  end if;
  if not exists (select 1 from public.partidas where id = p_partida) then
    raise exception 'Partida não encontrada.';
  end if;

  -- placar pela soma dos gols de cada time (função criada no 13)
  perform public.recalcular_placar_pelada(p_partida);

  update public.partidas set status = 'finalizada' where id = p_partida;

  select extract(year from (data_hora at time zone 'America/Sao_Paulo'))::integer
    into v_ano from public.partidas where id = p_partida;
  begin
    perform public.historico_sincronizar_temporada(v_ano);
  exception when others then
    raise warning 'historico_sincronizar_temporada(%) falhou: %', v_ano, sqlerrm;
  end;
end;
$$;


ALTER FUNCTION public.finalizar_partida(p_partida uuid) OWNER TO postgres;

--
-- Name: historico_comparar_temporada(integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.historico_comparar_temporada(p_ano integer) RETURNS TABLE(nome text, no_historico integer, na_temporada integer)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_admin() then raise exception 'Apenas administradores.'; end if;
  return query
  with h as (
    select j.id, j.atleta_id, coalesce(j.nome, j.nome_planilha) as nome, sum(g.gols)::int as gols
      from public.historico_jogadores j
      join public.historico_gols g on g.jogador_id = j.id and g.ano = p_ano
     group by j.id
  ), t as (select * from public.temporada_resumo(p_ano))
  select coalesce(h.nome, t.nome), coalesce(h.gols, 0), coalesce(t.gols, 0)
    from h full join t on t.atleta_id = h.atleta_id
   order by 1;
end $$;


ALTER FUNCTION public.historico_comparar_temporada(p_ano integer) OWNER TO postgres;

--
-- Name: historico_definir_joga_pelada(bigint, boolean); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.historico_definir_joga_pelada(p_id bigint, p_joga boolean) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not exists (select 1 from public.perfis where id = auth.uid() and eh_admin) then
    raise exception 'Apenas administradores podem alterar.';
  end if;
  update public.historico_jogadores set joga_pelada = p_joga where id = p_id;
end;
$$;


ALTER FUNCTION public.historico_definir_joga_pelada(p_id bigint, p_joga boolean) OWNER TO postgres;

--
-- Name: historico_excluir_jogador(bigint); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.historico_excluir_jogador(p_id bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_admin() then raise exception 'Apenas administradores.'; end if;
  delete from public.historico_jogadores where id = p_id;   -- gols saem em cascata
end $$;


ALTER FUNCTION public.historico_excluir_jogador(p_id bigint) OWNER TO postgres;

--
-- Name: historico_juntar(bigint, bigint); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.historico_juntar(p_origem bigint, p_destino bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_admin() then raise exception 'Apenas administradores.'; end if;
  if p_origem = p_destino then raise exception 'Escolha dois jogadores diferentes.'; end if;
  if not exists (select 1 from public.historico_jogadores where id = p_origem)
     or not exists (select 1 from public.historico_jogadores where id = p_destino) then
    raise exception 'Jogador não encontrado.';
  end if;
  insert into public.historico_gols (jogador_id, ano, gols)
  select p_destino, ano, gols from public.historico_gols where jogador_id = p_origem
  on conflict (jogador_id, (coalesce(ano, 0))) do update set gols = public.historico_gols.gols + excluded.gols;
  delete from public.historico_jogadores where id = p_origem;
end $$;


ALTER FUNCTION public.historico_juntar(p_origem bigint, p_destino bigint) OWNER TO postgres;

--
-- Name: historico_normaliza(text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.historico_normaliza(t text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select regexp_replace(lower(translate(trim(coalesce(t,'')),
    'ÁÀÂÃÄáàâãäÉÈÊËéèêëÍÌÎÏíìîïÓÒÔÕÖóòôõöÚÙÛÜúùûüÇç',
    'AAAAAaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc')), '\s+', ' ', 'g');
$$;


ALTER FUNCTION public.historico_normaliza(t text) OWNER TO postgres;

--
-- Name: historico_pelada_listar(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.historico_pelada_listar() RETURNS TABLE(jogador_id bigint, joga_pelada boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select id::bigint, joga_pelada from public.historico_jogadores;
$$;


ALTER FUNCTION public.historico_pelada_listar() OWNER TO postgres;

--
-- Name: historico_recruzar(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.historico_recruzar() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare n int;
begin
  if not public.is_admin() then raise exception 'Apenas administradores.'; end if;
  update public.historico_jogadores j
     set atleta_id = a.id, ativo = true
    from public.atletas a
   where j.atleta_id is null
     and public.historico_normaliza(a.nome) = public.historico_normaliza(
           coalesce((select p.nome_atleta from public.historico_apelidos p
                      where public.historico_normaliza(p.nome_planilha) = public.historico_normaliza(j.nome_planilha)),
                    j.nome_planilha));
  get diagnostics n = row_count;
  return n;
end $$;


ALTER FUNCTION public.historico_recruzar() OWNER TO postgres;

--
-- Name: historico_salvar_jogador(bigint, text, uuid, boolean, jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.historico_salvar_jogador(p_id bigint, p_nome text, p_atleta_id uuid, p_ativo boolean, p_gols jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_id bigint; v_linha int; v_nome text; r jsonb; v_ano int; v_gols int;
begin
  if not public.is_admin() then raise exception 'Apenas administradores.'; end if;
  v_nome := regexp_replace(trim(coalesce(p_nome, '')), '\s+', ' ', 'g');
  if v_nome = '' then raise exception 'Informe o nome do jogador.'; end if;

  if p_id is null then
    select coalesce(max(linha_origem), 0) + 1 into v_linha from public.historico_jogadores;
    insert into public.historico_jogadores (linha_origem, nome_planilha, nome, atleta_id, ativo)
    values (v_linha, v_nome, v_nome, p_atleta_id, coalesce(p_ativo, false))
    returning id into v_id;
  else
    -- nome_planilha (nome original) não muda: o cruzamento por apelidos continua usando ele
    update public.historico_jogadores
       set nome = v_nome, atleta_id = p_atleta_id, ativo = coalesce(p_ativo, false)
     where id = p_id returning id into v_id;
    if v_id is null then raise exception 'Jogador não encontrado.'; end if;
  end if;

  delete from public.historico_gols where jogador_id = v_id;
  for r in select * from jsonb_array_elements(coalesce(p_gols, '[]'::jsonb)) loop
    v_ano  := nullif(r->>'ano', '')::int;
    v_gols := coalesce(nullif(r->>'gols', '')::int, 0);
    if v_gols > 0 then
      insert into public.historico_gols (jogador_id, ano, gols) values (v_id, v_ano, v_gols);
    end if;
  end loop;
  return v_id;
end $$;


ALTER FUNCTION public.historico_salvar_jogador(p_id bigint, p_nome text, p_atleta_id uuid, p_ativo boolean, p_gols jsonb) OWNER TO postgres;

--
-- Name: historico_sincronizar_temporada(integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.historico_sincronizar_temporada(p_ano integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare r record; v_jog bigint; v_criados int := 0; v_atualizados int := 0; v_mantidos jsonb; v_res jsonb;
begin
  if not public.is_admin() then raise exception 'Apenas administradores.'; end if;
  if p_ano < 2008 then raise exception 'Ano inválido.'; end if;

  v_res := public._historico_recalcular(p_ano);
  if (v_res->>'base')::boolean then
    return jsonb_build_object('atualizados', (v_res->>'atualizados')::int,
                              'criados', (v_res->>'criados')::int,
                              'mantidos', '[]'::jsonb);
  end if;

  -- logica original (anos sem gols_base)
  for r in select * from public.temporada_resumo(p_ano) loop
    select id into v_jog from public.historico_jogadores where atleta_id = r.atleta_id order by id limit 1;

    if v_jog is null then
      select j.id into v_jog
        from public.historico_jogadores j
       where j.atleta_id is null
         and (public.historico_normaliza(j.nome_planilha) = public.historico_normaliza(r.nome)
              or public.historico_normaliza(coalesce(j.nome, '')) = public.historico_normaliza(r.nome)
              or exists (select 1 from public.historico_apelidos p
                          where public.historico_normaliza(p.nome_planilha) = public.historico_normaliza(j.nome_planilha)
                            and public.historico_normaliza(p.nome_atleta) = public.historico_normaliza(r.nome)))
       order by j.id limit 1;

      if v_jog is not null then
        update public.historico_jogadores set atleta_id = r.atleta_id where id = v_jog;
      else
        insert into public.historico_jogadores (linha_origem, nome_planilha, nome, atleta_id, ativo)
        select coalesce(max(linha_origem), 0) + 1, r.nome, r.nome, r.atleta_id,
               coalesce((select a.ativo from public.atletas a where a.id = r.atleta_id), false)
          from public.historico_jogadores
        returning id into v_jog;
        v_criados := v_criados + 1;
      end if;
    end if;

    delete from public.historico_gols where jogador_id = v_jog and ano = p_ano;
    if r.gols > 0 then
      insert into public.historico_gols (jogador_id, ano, gols) values (v_jog, p_ano, r.gols);
    end if;
    v_atualizados := v_atualizados + 1;
  end loop;

  select jsonb_agg(coalesce(j.nome, j.nome_planilha) order by coalesce(j.nome, j.nome_planilha))
    into v_mantidos
    from public.historico_jogadores j
   where exists (select 1 from public.historico_gols g where g.jogador_id = j.id and g.ano = p_ano)
     and not exists (select 1 from public.temporada_resumo(p_ano) t where t.atleta_id = j.atleta_id);

  return jsonb_build_object('atualizados', v_atualizados, 'criados', v_criados,
                            'mantidos', coalesce(v_mantidos, '[]'::jsonb));
end $$;


ALTER FUNCTION public.historico_sincronizar_temporada(p_ano integer) OWNER TO postgres;

--
-- Name: iniciar_nova_rodada(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.iniciar_nova_rodada(p_partida uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_conta boolean;
  r       record;
  v_n     int;
begin
  if not is_admin() then
    raise exception 'Acesso restrito a administradores.';
  end if;

  select conta_cartola into v_conta from partidas where id = p_partida;
  if not found then
    raise exception 'Partida não encontrada.';
  end if;

  if not coalesce(v_conta, false) then
    return jsonb_build_object('resetou', false,
      'mensagem', 'Esta partida não conta no Cartola: as escalações foram mantidas.');
  end if;

  -- Se ainda há partida em aberto, resetar faria essa rodada perder as escalações (e quem já montou o time da nova)
  if exists (select 1 from partidas
              where id <> p_partida and conta_cartola
                and status::text not in ('finalizada', 'cancelada')) then
    return jsonb_build_object('resetou', false,
      'mensagem', 'Há outra partida em aberto: as escalações foram mantidas. Finalize a anterior antes de criar a próxima rodada.');
  end if;

  -- 1) fecha as rodadas finalizadas de todos com a escalação antiga (se algum falhar, nada é apagado)
  for r in select id from perfis loop
    perform public.torcida_sincronizar_usuario(r.id);
  end loop;

  -- 2) guarda uma cópia e limpa
  insert into escalacoes_arquivo (perfil_id, dados, criado_em, partida_nova)
  select perfil_id, dados, criado_em, p_partida from escalacoes_salvas;

  delete from escalacoes_salvas;
  get diagnostics v_n = row_count;

  return jsonb_build_object('resetou', true, 'escalacoes', v_n,
    'mensagem', 'Escalações resetadas (' || v_n || '). Os pontos das rodadas e dos atletas foram mantidos.');
end $$;


ALTER FUNCTION public.iniciar_nova_rodada(p_partida uuid) OWNER TO postgres;

--
-- Name: is_admin(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.is_admin() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(
    (select eh_admin from public.perfis where id = auth.uid()),
    false
  );
$$;


ALTER FUNCTION public.is_admin() OWNER TO postgres;

--
-- Name: limitar_atletas_escalacao(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.limitar_atletas_escalacao() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
declare
    c_max_atletas constant int := 5;
    v_qtd int;
begin
    select count(*) into v_qtd
    from public.escalacao_atletas where escalacao_id = new.escalacao_id;

    if v_qtd >= c_max_atletas then
        raise exception 'Limite de % atletas por escalação', c_max_atletas;
    end if;
    return new;
end;
$$;


ALTER FUNCTION public.limitar_atletas_escalacao() OWNER TO postgres;

--
-- Name: mercado_atletas(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.mercado_atletas() RETURNS jsonb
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

--
-- Name: mercado_esta_aberto(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.mercado_esta_aberto(p_partida_id uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
    select exists (
        select 1 from public.partidas m
        where m.id = p_partida_id
          and m.mercado_aberto
          and m.status = 'agendada'
    );
$$;


ALTER FUNCTION public.mercado_esta_aberto(p_partida_id uuid) OWNER TO postgres;

--
-- Name: mercado_status(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.mercado_status() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
    select coalesce((select aberto from public.mercado_config where id), true);
$$;


ALTER FUNCTION public.mercado_status() OWNER TO postgres;

--
-- Name: meus_cards(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.meus_cards() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select cards_config from public.perfis where id = auth.uid()), '{}'::jsonb);
$$;


ALTER FUNCTION public.meus_cards() OWNER TO postgres;

--
-- Name: minha_torcida(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.minha_torcida() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select jsonb_build_object(
    'torcida', public.torcida_efetiva(auth.uid()),
    'rodadas', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'partida_id', t.partida_id, 'ordem', t.ordem, 'numero_rodada', p.numero_rodada,
                 'pontos', t.pontos, 'media_anterior', t.media_anterior,
                 'ganho_base', t.ganho_base, 'bonus_sequencia', t.bonus_sequencia,
                 'bonus_conquistas', t.bonus_conquistas, 'sequencia', t.sequencia,
                 'torcida_total', t.torcida_total, 'conquistas', to_jsonb(t.conquistas)) order by t.ordem)
          from torcida_rodadas t join partidas p on p.id = t.partida_id
         where t.usuario_id = auth.uid() and t.valida), '[]'::jsonb),
    'conquistas', coalesce((
        select jsonb_agg(distinct c) from torcida_rodadas t, unnest(t.conquistas) c
         where t.usuario_id = auth.uid() and t.valida), '[]'::jsonb),
    'clube', coalesce((select clube from perfis where id = auth.uid()), '{}'::jsonb));
$$;


ALTER FUNCTION public.minha_torcida() OWNER TO postgres;

--
-- Name: minha_ultima_escalacao(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.minha_ultima_escalacao() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
    select dados || jsonb_build_object('criado_em', criado_em)
    from escalacoes_salvas
    where perfil_id = auth.uid()
    order by criado_em desc
    limit 1;
$$;


ALTER FUNCTION public.minha_ultima_escalacao() OWNER TO postgres;

--
-- Name: obter_camisas(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.obter_camisas(p_partida uuid) RETURNS TABLE(atleta_id uuid, lado text, numero integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
    if not exists (select 1 from public.perfis p where p.id = auth.uid() and p.eh_admin) then
        raise exception 'Só o administrador pode ver as camisas da súmula.';
    end if;

    return query
        select c.atleta_id, c.lado, c.numero
        from public.sumula_camisas c
        where c.partida_id = p_partida;
end;
$$;


ALTER FUNCTION public.obter_camisas(p_partida uuid) OWNER TO postgres;

--
-- Name: obter_chegada(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.obter_chegada(p_partida uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores.';
  end if;

  return coalesce((
    select jsonb_agg(
             jsonb_build_object(
               'id',       a.id,
               'nome',     a.nome,
               'foto_url', a.foto_url,
               'posicoes', to_jsonb(a.posicoes),
               'lado',     case when s.time_id = p.time_casa_id then 'casa' else 'visitante' end
             )
             order by s.ordem_chegada, a.nome
           )
    from sumula s
    join partidas p on p.id = s.partida_id
    join atletas  a on a.id = s.atleta_id
    where s.partida_id = p_partida
      and s.ordem_chegada is not null
  ), '[]'::jsonb);
end;
$$;


ALTER FUNCTION public.obter_chegada(p_partida uuid) OWNER TO postgres;

--
-- Name: obter_sumula(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.obter_sumula(p_partida uuid) RETURNS jsonb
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
             'desarmes_2t',           x.desarmes_2t)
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
               coalesce(s.desarmes_2t, 0) as desarmes_2t
          from sumula s
          join partidas p on p.id = s.partida_id
          join atletas  a on a.id = s.atleta_id
         where s.partida_id = p_partida
      ) x
  ), '[]'::jsonb);
end $$;


ALTER FUNCTION public.obter_sumula(p_partida uuid) OWNER TO postgres;

--
-- Name: personalizacao_do_usuario(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.personalizacao_do_usuario(p_usuario uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select jsonb_build_object(
           'clube', coalesce(p.clube, '{}'::jsonb),
           'cards', coalesce(p.cards_config, '{}'::jsonb))
    from public.perfis p
   where p.id = p_usuario
     and auth.uid() is not null;
$$;


ALTER FUNCTION public.personalizacao_do_usuario(p_usuario uuid) OWNER TO postgres;

--
-- Name: pontos_tecnico(uuid, uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.pontos_tecnico(p_partida uuid, p_tecnico uuid) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with lado as (
    select case a.time_tecnico when 'casa' then p.time_casa_id
                               when 'visitante' then p.time_visitante_id end as time_id
      from atletas a, partidas p
     where a.id = p_tecnico and p.id = p_partida
  ),
  doTime as (
    select x.pontos,
           case upper(coalesce(at.posicoes[1], '')) when 'ATA' then 'ATA' when 'MEI' then 'MC' else 'DF' end as setor
      from torcida_pontos_base x
      join sumula s on s.partida_id = x.partida_id and s.atleta_id = x.atleta_id
      join atletas at on at.id = x.atleta_id
      join lado l on l.time_id = s.time_id
     where x.partida_id = p_partida
  ),
  qtd as (select count(*)::numeric as n from doTime)
  select case
           when p_tecnico is null then 0
           -- jogou a partida: como técnico não pontua
           when exists (select 1 from torcida_pontos_base x where x.partida_id = p_partida and x.atleta_id = p_tecnico) then 0
           when (select n from qtd) = 0 then 0
           else round(coalesce((select sum(pontos) from doTime where setor = 'ATA'), 0) / (select n from qtd), 2)
              + round(coalesce((select sum(pontos) from doTime where setor = 'MC'),  0) / (select n from qtd), 2)
              + round(coalesce((select sum(pontos) from doTime where setor = 'DF'),  0) / (select n from qtd), 2)
         end;
$$;


ALTER FUNCTION public.pontos_tecnico(p_partida uuid, p_tecnico uuid) OWNER TO postgres;

--
-- Name: pontuacao_atleta(boolean, integer, integer, integer, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.pontuacao_atleta(p_goleiro boolean, p_gols_pro integer, p_gols_contra integer, p_gols_feitos integer, p_amarelos integer, p_azuis integer, p_vermelhos integer) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    AS $$
  select
      (case when p_goleiro then 10 else 7 end)
    + p_gols_pro    * (case when p_goleiro then 1 else 2 end)
    - p_gols_contra * (case when p_goleiro then 1 else 2 end)
    + p_gols_feitos * 4
    - p_amarelos    * 2
    - p_azuis       * 3
    - p_vermelhos   * 5
$$;


ALTER FUNCTION public.pontuacao_atleta(p_goleiro boolean, p_gols_pro integer, p_gols_contra integer, p_gols_feitos integer, p_amarelos integer, p_azuis integer, p_vermelhos integer) OWNER TO postgres;

--
-- Name: pontuacao_linhas(boolean, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.pontuacao_linhas(p_goleiro boolean, p_gols_time integer, p_gols_sofridos integer, p_gols integer, p_assistencias integer, p_chutes_gol integer, p_defesas integer, p_amarelos integer, p_azuis integer, p_vermelhos integer, p_penaltis_cometidos integer, p_penaltis_perdidos integer, p_gols_contra integer) RETURNS TABLE(ordem integer, descricao text, quantidade integer, pontos numeric)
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
        (8,  'Cartão amarelo',     p_amarelos,           p_amarelos           * -2::numeric),
        (9,  'Cartão azul',        p_azuis,              p_azuis              * -3::numeric),
        (10, 'Cartão vermelho',    p_vermelhos,          p_vermelhos          * -5::numeric),
        (11, 'Pênalti cometido',   p_penaltis_cometidos, p_penaltis_cometidos * -3::numeric),
        (12, 'Pênalti perdido',    p_penaltis_perdidos,  p_penaltis_perdidos  * -3::numeric),
        (13, 'Gol contra',         p_gols_contra,        p_gols_contra        * -5::numeric)
    ) as t(ordem, descricao, quantidade, pontos)
    where t.quantidade > 0 and t.pontos <> 0
    order by t.ordem
$$;


ALTER FUNCTION public.pontuacao_linhas(p_goleiro boolean, p_gols_time integer, p_gols_sofridos integer, p_gols integer, p_assistencias integer, p_chutes_gol integer, p_defesas integer, p_amarelos integer, p_azuis integer, p_vermelhos integer, p_penaltis_cometidos integer, p_penaltis_perdidos integer, p_gols_contra integer) OWNER TO postgres;

--
-- Name: pontuacao_linhas(boolean, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.pontuacao_linhas(p_goleiro boolean, p_gols_time integer, p_gols_sofridos integer, p_gols integer, p_assistencias integer, p_chutes_gol integer, p_defesas integer, p_amarelos integer, p_azuis integer, p_vermelhos integer, p_penaltis_cometidos integer, p_penaltis_perdidos integer, p_gols_contra integer, p_passes_certos integer, p_faltas_cometidas integer, p_desarmes integer) RETURNS TABLE(ordem integer, descricao text, quantidade integer, pontos numeric)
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
        (16, 'Gol contra',         p_gols_contra,        p_gols_contra        * -5::numeric)
    ) as t(ordem, descricao, quantidade, pontos)
    where t.quantidade > 0 and t.pontos <> 0
    order by t.ordem
$$;


ALTER FUNCTION public.pontuacao_linhas(p_goleiro boolean, p_gols_time integer, p_gols_sofridos integer, p_gols integer, p_assistencias integer, p_chutes_gol integer, p_defesas integer, p_amarelos integer, p_azuis integer, p_vermelhos integer, p_penaltis_cometidos integer, p_penaltis_perdidos integer, p_gols_contra integer, p_passes_certos integer, p_faltas_cometidas integer, p_desarmes integer) OWNER TO postgres;

--
-- Name: pontuacao_ultima_rodada(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.pontuacao_ultima_rodada() RETURNS jsonb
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
           coalesce(s.desarmes, 0)            as desarmes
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
                 'passes_certos', c.passes_certos, 'faltas_cometidas', c.faltas_cometidas, 'desarmes', c.desarmes,
                 'gols_time', c.gols_time, 'gols_adversario', c.gols_adversario)
               order by c.pontos desc, c.nome)
          from calc c
      ), '[]'::jsonb))
  end;
$$;


ALTER FUNCTION public.pontuacao_ultima_rodada() OWNER TO postgres;

--
-- Name: preco_base_posicao(text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.preco_base_posicao(p text) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    AS $$
  select case upper(p)
    when 'GOL' then 5      -- goleiro (antes 0)
    when 'TEC' then 0
    when 'ZAG' then 6
    when 'LAT' then 7
    when 'MC'  then 10
    when 'MEI' then 10
    when 'ATA' then 20
  end
$$;


ALTER FUNCTION public.preco_base_posicao(p text) OWNER TO postgres;

--
-- Name: ranking_clubes(integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.ranking_clubes(p_rodada integer DEFAULT NULL::integer) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(jsonb_agg(q.x order by (q.x->>'pontos')::numeric desc, (q.x->>'torcida')::int desc, q.x->>'nome_time'), '[]'::jsonb)
  from (
    select jsonb_build_object(
      'id', p.id, 'nome_usuario', p.nome_usuario, 'nome_time', p.nome_time, 'escudo', p.escudo,
      'torcida', public.torcida_efetiva(p.id),
      'pontos', coalesce((
          select sum(t.pontos) from torcida_rodadas t
          where t.usuario_id = p.id and t.valida
            and (p_rodada is null
                 or exists (select 1 from partidas pa where pa.id = t.partida_id and pa.numero_rodada = p_rodada))
        ), 0),
      'rodadas', (
          select count(*) from torcida_rodadas t
          where t.usuario_id = p.id and t.valida
            and (p_rodada is null
                 or exists (select 1 from partidas pa where pa.id = t.partida_id and pa.numero_rodada = p_rodada))
        ),
      'apelido', coalesce(p.clube->>'apelido', ''), 'faixa_texto', coalesce(p.clube->>'faixa_texto', ''),
      'faixa_cor1', coalesce(p.clube->>'faixa_cor1', '#0b3d2e'), 'faixa_cor2', coalesce(p.clube->>'faixa_cor2', '#f5c518'),
      'coroa', coalesce((p.clube->>'coroa')::boolean, false), 'estrelas', coalesce((p.clube->>'estrelas')::int, 0),
      'eh_voce', p.id = auth.uid()) as x
    from perfis p
  ) q;
$$;


ALTER FUNCTION public.ranking_clubes(p_rodada integer) OWNER TO postgres;

--
-- Name: ranking_rodadas(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.ranking_rodadas() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(jsonb_agg(r.numero_rodada order by r.numero_rodada desc), '[]'::jsonb)
  from (
    select distinct pa.numero_rodada
    from partidas pa
    join torcida_rodadas t on t.partida_id = pa.id
    where t.valida and pa.numero_rodada is not null
  ) r;
$$;


ALTER FUNCTION public.ranking_rodadas() OWNER TO postgres;

--
-- Name: reabrir_partida(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.reabrir_partida(p_partida uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_ano integer;
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores.';
  end if;
  update public.partidas set status = 'em_andamento' where id = p_partida;
  if not found then
    raise exception 'Partida não encontrada.';
  end if;

  select extract(year from (data_hora at time zone 'America/Sao_Paulo'))::integer
    into v_ano from public.partidas where id = p_partida;
  begin
    perform public.historico_sincronizar_temporada(v_ano);
  exception when others then
    raise warning 'historico_sincronizar_temporada(%) falhou: %', v_ano, sqlerrm;
  end;
end;
$$;


ALTER FUNCTION public.reabrir_partida(p_partida uuid) OWNER TO postgres;

--
-- Name: recalcular_placar_pelada(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.recalcular_placar_pelada(p_partida uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  update partidas p
     set placar_casa = coalesce((select sum(s.gols_1t + s.gols_2t) from sumula s
                                  where s.partida_id = p.id and s.time_id = p.time_casa_id), 0)
                     + coalesce((select sum(s.gols_contra_1t + s.gols_contra_2t) from sumula s
                                  where s.partida_id = p.id and s.time_id = p.time_visitante_id), 0),
         placar_visitante = coalesce((select sum(s.gols_1t + s.gols_2t) from sumula s
                                  where s.partida_id = p.id and s.time_id = p.time_visitante_id), 0)
                          + coalesce((select sum(s.gols_contra_1t + s.gols_contra_2t) from sumula s
                                  where s.partida_id = p.id and s.time_id = p.time_casa_id), 0)
   where p.id = p_partida;
end $$;


ALTER FUNCTION public.recalcular_placar_pelada(p_partida uuid) OWNER TO postgres;

--
-- Name: registrar_atleta(text, jsonb, text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.registrar_atleta(p_nome text, p_posicoes jsonb, p_foto_url text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
declare
    v_nome text := btrim(coalesce(p_nome, ''));
    v_pos text[];
    v_id uuid;
    v_tem_posicao boolean;
    v_tipo text;
    v_valor text;
begin
    if not public._sou_admin() then raise exception 'Apenas administradores.'; end if;
    if v_nome = '' then raise exception 'Informe o nome do atleta.'; end if;

    select array_agg(distinct upper(x)) into v_pos from jsonb_array_elements_text(coalesce(p_posicoes, '[]'::jsonb)) x;
    if v_pos is null or cardinality(v_pos) = 0 then raise exception 'Escolha ao menos uma posição.'; end if;
    if exists (select 1 from unnest(v_pos) p where p not in ('GOL','LAT','ZAG','MEI','ATA','TEC')) then
        raise exception 'Posição inválida.';
    end if;
    if exists (select 1 from atletas where lower(nome) = lower(v_nome)) then
        raise exception 'Já existe um atleta com esse nome.';
    end if;

    select exists (select 1 from information_schema.columns
                   where table_schema = 'public' and table_name = 'atletas' and column_name = 'posicao')
      into v_tem_posicao;

    if v_tem_posicao then
        v_tipo := public._tipo_coluna('public.atletas', 'posicao');
        -- se for enum, usa o rótulo que começa com a sigla (ex.: GOL -> goleiro); senão grava o nome por extenso
        select e.enumlabel into v_valor
          from pg_enum e join pg_attribute a on a.atttypid = e.enumtypid
         where a.attrelid = 'public.atletas'::regclass and a.attname = 'posicao'
           and left(upper(translate(e.enumlabel, 'áãâéêíóôõúçÁÃÂÉÊÍÓÔÕÚÇ', 'aaaeeiooucAAAEEIOOUC')), 3) = v_pos[1]
         limit 1;
        v_valor := coalesce(v_valor, case v_pos[1]
            when 'GOL' then 'goleiro' when 'LAT' then 'lateral' when 'ZAG' then 'zagueiro'
            when 'MEI' then 'meia' when 'ATA' then 'atacante' else 'tecnico' end);

        execute format('insert into atletas (nome, foto_url, posicoes, posicao) values ($1, $2, $3, $4::%s) returning id', v_tipo)
            into v_id using v_nome, p_foto_url, v_pos, v_valor;
    else
        insert into atletas (nome, foto_url, posicoes) values (v_nome, p_foto_url, v_pos) returning id into v_id;
    end if;

    return jsonb_build_object('id', v_id, 'nome', v_nome, 'foto_url', p_foto_url, 'posicoes', to_jsonb(v_pos));
end $_$;


ALTER FUNCTION public.registrar_atleta(p_nome text, p_posicoes jsonb, p_foto_url text) OWNER TO postgres;

--
-- Name: rls_auto_enable(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.rls_auto_enable() RETURNS event_trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
  cmd record;
BEGIN
  FOR cmd IN
    SELECT *
    FROM pg_event_trigger_ddl_commands()
    WHERE command_tag IN ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      AND object_type IN ('table','partitioned table')
  LOOP
     IF cmd.schema_name IS NOT NULL AND cmd.schema_name IN ('public') AND cmd.schema_name NOT IN ('pg_catalog','information_schema') AND cmd.schema_name NOT LIKE 'pg_toast%' AND cmd.schema_name NOT LIKE 'pg_temp%' THEN
      BEGIN
        EXECUTE format('alter table if exists %s enable row level security', cmd.object_identity);
        RAISE LOG 'rls_auto_enable: enabled RLS on %', cmd.object_identity;
      EXCEPTION
        WHEN OTHERS THEN
          RAISE LOG 'rls_auto_enable: failed to enable RLS on %', cmd.object_identity;
      END;
     ELSE
        RAISE LOG 'rls_auto_enable: skip % (either system schema or not in enforced list: %.)', cmd.object_identity, cmd.schema_name;
     END IF;
  END LOOP;
END;
$$;


ALTER FUNCTION public.rls_auto_enable() OWNER TO postgres;

--
-- Name: salvar_camisas(uuid, jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.salvar_camisas(p_partida uuid, p_itens jsonb) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
    it jsonb;
begin
    if not exists (select 1 from public.perfis p where p.id = auth.uid() and p.eh_admin) then
        raise exception 'Só o administrador pode salvar as camisas da súmula.';
    end if;

    delete from public.sumula_camisas where partida_id = p_partida;

    for it in select * from jsonb_array_elements(coalesce(p_itens, '[]'::jsonb)) loop
        insert into public.sumula_camisas (partida_id, atleta_id, lado, numero)
        values (p_partida, (it->>'atleta_id')::uuid, it->>'lado', (it->>'numero')::int);
    end loop;
end;
$$;


ALTER FUNCTION public.salvar_camisas(p_partida uuid, p_itens jsonb) OWNER TO postgres;

--
-- Name: salvar_cards(jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.salvar_cards(p_dados jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  -- torcida mínima de cada moldura (igual ao CardsConfig.Minimo do app)
  v_min constant jsonb := '{"nenhuma":0,"ornado":3000,"rubro":5000,"grafite":4000,"marfim":5000,
                            "obsidiana":6000,"real_azul":7500,"real_verde":7500,"rubi":10000}'::jsonb;
  v_torc int;
  v_todos text := coalesce(p_dados->>'todos', '');
  v_pos jsonb := coalesce(p_dados->'posicoes', '{}'::jsonb);
  v_ind jsonb := coalesce(p_dados->'individuais', '{}'::jsonb);
  k text;
  v text;
  v_res jsonb;
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta para salvar.';
  end if;
  if jsonb_typeof(v_pos) <> 'object' or jsonb_typeof(v_ind) <> 'object' then
    raise exception 'Dados inválidos.';
  end if;
  if (select count(*) from jsonb_object_keys(v_ind)) > 60 then
    raise exception 'Cartões individuais demais.';
  end if;

  v_torc := coalesce(((public.minha_torcida())::jsonb ->> 'torcida')::int, 0);

  for v in
    select v_todos
    union all select value from jsonb_each_text(v_pos)
    union all select value from jsonb_each_text(v_ind)
  loop
    if v <> '' then
      if not (v_min ? v) then
        raise exception 'Moldura inválida: %', v;
      end if;
      if v_torc < (v_min->>v)::int then
        raise exception 'A moldura % libera com % torcedores.', v, (v_min->>v);
      end if;
    end if;
  end loop;

  for k in select jsonb_object_keys(v_pos) loop
    if k not in ('GOL','LAT','ZAG','MEI','ATA','TEC') then
      raise exception 'Posição inválida: %', k;
    end if;
  end loop;

  for k in select jsonb_object_keys(v_ind) loop
    if length(k) > 64 then
      raise exception 'Atleta inválido.';
    end if;
  end loop;

  update public.perfis
     set cards_config = jsonb_build_object('todos', v_todos, 'posicoes', v_pos, 'individuais', v_ind)
   where id = auth.uid()
   returning cards_config into v_res;

  return v_res;
end;
$$;


ALTER FUNCTION public.salvar_cards(p_dados jsonb) OWNER TO postgres;

--
-- Name: salvar_chegada(uuid, jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.salvar_chegada(p_partida uuid, p_itens jsonb) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_casa   uuid;
  v_vis    uuid;
  v_status text;
  v_itens  jsonb := coalesce(p_itens, '[]'::jsonb);
  it       jsonb;
  v_ordem  int := 0;
  v_atleta uuid;
  v_lado   text;
  v_time   uuid;
  r        record;
  v_n      int;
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
  if v_status = 'finalizada' then
    raise exception 'Partida finalizada. Reabra na tela Admin para alterar.';
  end if;
  if jsonb_typeof(v_itens) <> 'array' then
    raise exception 'Lista de chegada inválida.';
  end if;

  -- Quem saiu da chegada e não tem gols nem cartões sai também da súmula
  delete from sumula s
   where s.partida_id = p_partida
     and s.ordem_chegada is not null
     and s.atleta_id not in (select (e.value->>'atleta_id')::uuid from jsonb_array_elements(v_itens) e)
     and coalesce(s.gols_1t,0) + coalesce(s.gols_2t,0)
       + coalesce(s.amarelo_1t,0) + coalesce(s.amarelo_2t,0)
       + coalesce(s.azul_1t,0) + coalesce(s.azul_2t,0)
       + coalesce(s.vermelho_1t,0) + coalesce(s.vermelho_2t,0) = 0;

  -- Os que sobraram perdem a posição na chegada; a ordem nova é regravada abaixo
  update sumula set ordem_chegada = null where partida_id = p_partida;

  for it in select value from jsonb_array_elements(v_itens) loop
    v_ordem  := v_ordem + 1;
    v_atleta := (it->>'atleta_id')::uuid;
    v_lado   := it->>'lado';
    if v_lado not in ('casa', 'visitante') then
      raise exception 'Time inválido na lista de chegada.';
    end if;
    v_time := case when v_lado = 'casa' then v_casa else v_vis end;

    update sumula
       set numero = case when time_id = v_time then numero else null end,
           time_id = v_time,
           ordem_chegada = v_ordem,
           presente = true
     where partida_id = p_partida and atleta_id = v_atleta;

    if not found then
      insert into sumula (partida_id, atleta_id, time_id, ordem_chegada, presente)
      values (p_partida, v_atleta, v_time, v_ordem, true);
    end if;
  end loop;

  -- Número da camisa para quem ainda não tem: o menor livre no time
  for r in
    select id, time_id from sumula
     where partida_id = p_partida and numero is null
     order by ordem_chegada nulls last, id
  loop
    select min(g) into v_n
      from generate_series(1, 99) g
     where not exists (select 1 from sumula x
                        where x.partida_id = p_partida
                          and x.time_id = r.time_id
                          and x.numero = g);
    update sumula set numero = v_n where id = r.id;
  end loop;

  perform recalcular_placar_pelada(p_partida);
end $$;


ALTER FUNCTION public.salvar_chegada(p_partida uuid, p_itens jsonb) OWNER TO postgres;

--
-- Name: salvar_clube(jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.salvar_clube(p_dados jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
declare
  v_uid uuid := auth.uid();
  v_t int;
  v_hex constant text := '^#[0-9a-fA-F]{6}$';
  v_estadio text; v_apelido text; v_grito text; v_faixa text; v_f1 text; v_f2 text;
  v_campo text; v_linhas text; v_moldura text; v_min_moldura int; v_coroa boolean; v_estrelas int; v_fundo text;
  v_cam jsonb; v_camisa jsonb := null; v_mascote text; v_mcor text; v_est_modelo text; v_novo jsonb;
  v_cc1 text; v_cc2 text; v_mc text; v_ec1 text; v_ec2 text;
begin
  if v_uid is null then raise exception 'Não autenticado'; end if;
  v_t := public.torcida_efetiva(v_uid);
  p_dados := coalesce(p_dados, '{}'::jsonb);

  v_estadio := left(btrim(regexp_replace(coalesce(p_dados->>'estadio',''), '[[:cntrl:]]', '', 'g')), 30);
  v_apelido := left(btrim(regexp_replace(coalesce(p_dados->>'apelido',''), '[[:cntrl:]]', '', 'g')), 24);
  v_grito   := left(btrim(regexp_replace(coalesce(p_dados->>'grito',''),   '[[:cntrl:]]', '', 'g')), 60);
  v_faixa   := left(btrim(regexp_replace(coalesce(p_dados->>'faixa_texto',''), '[[:cntrl:]]', '', 'g')), 30);
  v_f1 := case when p_dados->>'faixa_cor1' ~ v_hex then lower(p_dados->>'faixa_cor1') else '#0b3d2e' end;
  v_f2 := case when p_dados->>'faixa_cor2' ~ v_hex then lower(p_dados->>'faixa_cor2') else '#f5c518' end;
  if (v_estadio <> '' or v_apelido <> '' or v_grito <> '' or v_faixa <> '') and v_t < 1500 then
    raise exception 'Estádio, apelido, grito e faixa liberam com 1.500 torcedores.';
  end if;

  v_campo := coalesce(p_dados->>'campo', 'classico');
  if v_campo not in ('classico','vertical','xadrez','diagonal','noturno','varzea') then v_campo := 'classico'; end if;
  v_linhas := case when p_dados->>'campo_linhas' ~ v_hex then lower(p_dados->>'campo_linhas') else '#ffffff' end;
  if (v_campo <> 'classico' or v_linhas <> '#ffffff') and v_t < 2000 then
    raise exception 'Estilos do campo liberam com 2.000 torcedores.';
  end if;

  v_moldura := coalesce(p_dados->>'moldura', 'nenhuma');
  if v_moldura not in ('nenhuma','esmeralda','esmeralda_ouro','cristal','dourada','prata','neon') then v_moldura := 'nenhuma'; end if;
  v_min_moldura := case v_moldura when 'esmeralda_ouro' then 5000 when 'cristal' then 10000 else 3000 end;
  if v_moldura <> 'nenhuma' and v_t < v_min_moldura then
    raise exception 'Esta moldura de cartão libera com % torcedores.', v_min_moldura;
  end if;

  -- cores personalizadas (vazio = padrão)
  v_cc1 := case when p_dados->>'campo_cor1'   ~ v_hex then lower(p_dados->>'campo_cor1')   else '' end;
  v_cc2 := case when p_dados->>'campo_cor2'   ~ v_hex then lower(p_dados->>'campo_cor2')   else '' end;
  v_mc  := case when p_dados->>'moldura_cor'  ~ v_hex then lower(p_dados->>'moldura_cor')  else '' end;
  v_ec1 := case when p_dados->>'estadio_cor1' ~ v_hex then lower(p_dados->>'estadio_cor1') else '' end;
  v_ec2 := case when p_dados->>'estadio_cor2' ~ v_hex then lower(p_dados->>'estadio_cor2') else '' end;
  if (v_cc1 <> '' or v_cc2 <> '') and v_t < 2000 then raise exception 'Cores do gramado liberam com 2.000 torcedores.'; end if;
  if v_mc <> '' and v_t < 3000 then raise exception 'A cor da moldura libera com 3.000 torcedores.'; end if;
  if (v_ec1 <> '' or v_ec2 <> '') and v_t < 10000 then raise exception 'As cores do estádio liberam com 10.000 torcedores.'; end if;

  v_coroa := coalesce((p_dados->>'coroa')::boolean, false);
  v_estrelas := least(greatest(coalesce((p_dados->>'estrelas')::int, 0), 0), 5);
  v_fundo := coalesce(p_dados->>'fundo_home', 'padrao');
  if v_fundo not in ('padrao','noite','aurora','gramado','arquibancada') then v_fundo := 'padrao'; end if;
  if (v_coroa or v_estrelas > 0 or v_fundo <> 'padrao') and v_t < 4000 then
    raise exception 'Coroa, estrelas e fundo da Home liberam com 4.000 torcedores.';
  end if;

  v_cam := p_dados->'camisa';
  if v_cam is not null and jsonb_typeof(v_cam) = 'object' then
    v_camisa := jsonb_build_object(
      'padrao', case when v_cam->>'padrao' in ('lisa','listras_v','listras_h','metade_v','faixa','mangas')
                     then v_cam->>'padrao' else 'listras_v' end,
      'cor1', case when v_cam->>'cor1' ~ v_hex then lower(v_cam->>'cor1') else '#0b7a3e' end,
      'cor2', case when v_cam->>'cor2' ~ v_hex then lower(v_cam->>'cor2') else '#f5c518' end,
      'cor3', case when v_cam->>'cor3' ~ v_hex then lower(v_cam->>'cor3') else '#ffffff' end);
    if v_t < 5000 then raise exception 'A camisa libera com 5.000 torcedores.'; end if;
  end if;

  v_mascote := coalesce(p_dados->>'mascote', '');
  if v_mascote not in ('','GOL1','GOL2','LAT1','LAT2','ZAG1','ZAG2','MEI1','MEI2','ATA1','ATA2','TEC') then v_mascote := ''; end if;
  v_mcor := case when p_dados->>'mascote_cor' ~ v_hex then lower(p_dados->>'mascote_cor') else '#f5c518' end;
  if v_mascote <> '' and v_t < 7500 then
    raise exception 'O mascote libera com 7.500 torcedores.';
  end if;

  -- estádio construído (moldura em volta do campo): Lenda da pelada
  v_est_modelo := coalesce(p_dados->>'estadio_modelo', '');
  if v_est_modelo not in ('','arena','anel','concreto','colosso','esmeralda') then v_est_modelo := ''; end if;
  if v_est_modelo <> '' and v_t < 10000 then
    raise exception 'O estádio libera com 10.000 torcedores.';
  end if;

  v_novo := jsonb_build_object(
    'estadio', v_estadio, 'apelido', v_apelido, 'grito', v_grito,
    'faixa_texto', v_faixa, 'faixa_cor1', v_f1, 'faixa_cor2', v_f2,
    'campo', v_campo, 'campo_linhas', v_linhas, 'moldura', v_moldura,
    'coroa', v_coroa, 'estrelas', v_estrelas, 'fundo_home', v_fundo,
    'mascote', v_mascote, 'mascote_cor', v_mcor, 'estadio_modelo', v_est_modelo,
    'campo_cor1', v_cc1, 'campo_cor2', v_cc2, 'moldura_cor', v_mc, 'estadio_cor1', v_ec1, 'estadio_cor2', v_ec2);
  if v_camisa is not null then v_novo := v_novo || jsonb_build_object('camisa', v_camisa); end if;

  update perfis set clube = v_novo where id = v_uid;
  if not found then raise exception 'Perfil não encontrado'; end if;
  return v_novo;
end $_$;


ALTER FUNCTION public.salvar_clube(p_dados jsonb) OWNER TO postgres;

--
-- Name: salvar_escalacao(jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.salvar_escalacao(p_dados jsonb) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
    v_id uuid;
begin
    if auth.uid() is null then
        raise exception 'Faça login para salvar a escalação';
    end if;
    if jsonb_typeof(p_dados->'slots') is distinct from 'array'
       or jsonb_array_length(p_dados->'slots') not between 1 and 12 then
        raise exception 'Escalação inválida: informe de 1 a 12 vagas';
    end if;

    insert into escalacoes_salvas (perfil_id, dados)
    values (auth.uid(), p_dados)
    returning id into v_id;
    return v_id;
end;
$$;


ALTER FUNCTION public.salvar_escalacao(p_dados jsonb) OWNER TO postgres;

--
-- Name: salvar_escudo(jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.salvar_escudo(p_escudo jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
declare
  v_id    uuid := auth.uid();
  v_saida jsonb;
  v_chave text;
begin
  if v_id is null then
    raise exception 'Usuário não autenticado';
  end if;

  if p_escudo is null or jsonb_typeof(p_escudo) <> 'object' then
    raise exception 'Escudo inválido';
  end if;

  -- todas as cores precisam ser hexadecimais #rrggbb
  foreach v_chave in array array['cor1','cor2','cor_borda','cor_simbolo'] loop
    if coalesce(p_escudo ->> v_chave, '') !~ '^#[0-9a-fA-F]{6}$' then
      raise exception 'Cor inválida em %', v_chave;
    end if;
  end loop;

  update public.perfis
     set escudo = p_escudo
   where id = v_id
  returning escudo into v_saida;

  if v_saida is null then
    raise exception 'Perfil não encontrado; nada foi gravado';
  end if;

  return v_saida;
end;
$_$;


ALTER FUNCTION public.salvar_escudo(p_escudo jsonb) OWNER TO postgres;

--
-- Name: salvar_escudo_cores(jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.salvar_escudo_cores(p_cores jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
declare
  v_faixa text := nullif(p_cores->>'cor_faixa', '');
  v_coroa text := nullif(p_cores->>'cor_coroa', '');
  v_lista jsonb := '[]'::jsonb;
  v_el    jsonb;
  v_cor   text;
  v_n     int := 0;
  v_res   jsonb;
begin
  if auth.uid() is null then raise exception 'Faça login para salvar o escudo.'; end if;

  if v_faixa is not null and v_faixa !~ '^#[0-9a-fA-F]{6}$' then raise exception 'Cor da faixa inválida.'; end if;
  if v_coroa is not null and v_coroa !~ '^#[0-9a-fA-F]{6}$' then raise exception 'Cor da coroa inválida.'; end if;

  for v_el in select value from jsonb_array_elements(coalesce(p_cores->'cores_simbolos', '[]'::jsonb))
  loop
    exit when v_n >= 3;                                   -- no máximo 3 elementos no escudo
    v_cor := case when jsonb_typeof(v_el) = 'string' then v_el #>> '{}' else null end;
    if v_cor is not null and v_cor !~ '^#[0-9a-fA-F]{6}$' then raise exception 'Cor de elemento inválida.'; end if;
    v_lista := v_lista || to_jsonb(v_cor);                -- null vira JSON null (usa a cor padrão dos elementos)
    v_n := v_n + 1;
  end loop;

  update public.perfis
     set escudo = coalesce(escudo, '{}'::jsonb)
                  || jsonb_build_object('cor_faixa', v_faixa, 'cor_coroa', v_coroa, 'cores_simbolos', v_lista)
   where id = auth.uid()
   returning escudo into v_res;

  return v_res;
end;
$_$;


ALTER FUNCTION public.salvar_escudo_cores(p_cores jsonb) OWNER TO postgres;

--
-- Name: salvar_nome_time(text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.salvar_nome_time(p_nome text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_nome text := btrim(coalesce(p_nome, ''));
begin
  if auth.uid() is null then raise exception 'Faça login para alterar o nome do time.'; end if;
  if char_length(v_nome) < 2 or char_length(v_nome) > 30 then
    raise exception 'O nome do time precisa ter entre 2 e 30 caracteres.';
  end if;

  update public.perfis set nome_time = v_nome where id = auth.uid();
  return v_nome;
exception
  when unique_violation then raise exception 'Já existe um time com esse nome.';
end;
$$;


ALTER FUNCTION public.salvar_nome_time(p_nome text) OWNER TO postgres;

--
-- Name: salvar_sumula(uuid, jsonb, text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.salvar_sumula(p_partida uuid, p_linhas jsonb, p_status text DEFAULT NULL::text) RETURNS void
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
           desarmes_2t           = coalesce((l->>'desarmes_2t')::smallint, 0)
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
                          desarmes, desarmes_1t, desarmes_2t)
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
              coalesce((l->>'desarmes_2t')::smallint, 0));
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


ALTER FUNCTION public.salvar_sumula(p_partida uuid, p_linhas jsonb, p_status text) OWNER TO postgres;

--
-- Name: sincronizar_torcida_todos(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.sincronizar_torcida_todos() RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  r record;
  v_ok int := 0;
  v_erro int := 0;
  v_claims_antes text := current_setting('request.jwt.claims', true);
  v_sub_antes text := current_setting('request.jwt.claim.sub', true);
begin
  -- chamada direta: só admin. Pelo gatilho, quem finaliza já é admin.
  if auth.uid() is not null and not public.is_admin() then
    raise exception 'Apenas administradores.';
  end if;

  for r in select id from public.perfis loop
    begin
      perform set_config('request.jwt.claims',
                         json_build_object('sub', r.id, 'role', 'authenticated')::text, true);
      perform set_config('request.jwt.claim.sub', r.id::text, true);
      perform public.torcida_sincronizar();
      v_ok := v_ok + 1;
    exception when others then
      v_erro := v_erro + 1;   -- um time com problema não trava os outros
      raise warning 'torcida_sincronizar falhou para %: %', r.id, sqlerrm;
    end;
  end loop;

  -- devolve a identidade original da sessão
  perform set_config('request.jwt.claims', coalesce(v_claims_antes, ''), true);
  perform set_config('request.jwt.claim.sub', coalesce(v_sub_antes, ''), true);

  return jsonb_build_object('sincronizados', v_ok, 'com_erro', v_erro);
end;
$$;


ALTER FUNCTION public.sincronizar_torcida_todos() OWNER TO postgres;

--
-- Name: tecnicos_times(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.tecnicos_times() RETURNS TABLE(id uuid, time_tecnico text)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
    select a.id, a.time_tecnico from public.atletas a where a.time_tecnico is not null;
$$;


ALTER FUNCTION public.tecnicos_times() OWNER TO postgres;

--
-- Name: temporada_assistencias(integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.temporada_assistencias(p_ano integer) RETURNS TABLE(atleta_id uuid, assistencias integer)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
#variable_conflict use_column
begin
  return query
  with base as (
    select t.atleta_id, t.assistencias
      from public.temporada_totais t where t.ano = p_ano
    union all
    select a.atleta_id, a.assistencias
      from public.temporada_jogo_atletas a
      join public.temporada_jogos j on j.id = a.jogo_id
     where extract(year from j.data) = p_ano
    union all
    select s.atleta_id, coalesce(s.assistencias_1t, 0) + coalesce(s.assistencias_2t, 0)
      from public.sumula s
      join public.partidas p on p.id = s.partida_id
     where p.status = 'finalizada'
       and extract(year from (p.data_hora at time zone 'America/Sao_Paulo')) = p_ano
  )
  select b.atleta_id, sum(b.assistencias)::int
    from base b
   group by b.atleta_id;
end $$;


ALTER FUNCTION public.temporada_assistencias(p_ano integer) OWNER TO postgres;

--
-- Name: temporada_criar_atleta(text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.temporada_criar_atleta(p_nome text) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_nome text; v_id uuid;
begin
  if not public.is_admin() then raise exception 'Apenas administradores.'; end if;
  v_nome := regexp_replace(trim(coalesce(p_nome, '')), '\s+', ' ', 'g');
  if v_nome = '' then raise exception 'Informe o nome do atleta.'; end if;
  if exists (select 1 from public.atletas a
              where public.historico_normaliza(a.nome) = public.historico_normaliza(v_nome)) then
    raise exception 'Já existe um atleta com esse nome.';
  end if;
  insert into public.atletas (nome, ativo, posicoes) values (v_nome, false, array['MEI']) returning id into v_id;
  return v_id;
end $$;


ALTER FUNCTION public.temporada_criar_atleta(p_nome text) OWNER TO postgres;

--
-- Name: temporada_excluir_jogo(bigint); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.temporada_excluir_jogo(p_id bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_admin() then raise exception 'Apenas administradores.'; end if;
  delete from public.temporada_jogos where id = p_id;
end $$;


ALTER FUNCTION public.temporada_excluir_jogo(p_id bigint) OWNER TO postgres;

--
-- Name: temporada_jogos(integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.temporada_jogos(p_ano integer) RETURNS TABLE(origem text, id text, data date, obs text, placar_vermelho integer, placar_amarelo integer, jogadores integer)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
#variable_conflict use_column
begin
  return query
  select 'papel'::text, j.id::text, j.data, j.obs,
         coalesce(sum(a.gols) filter (where a.lado = 'vermelho'), 0)::int,
         coalesce(sum(a.gols) filter (where a.lado = 'amarelo'), 0)::int,
         count(a.atleta_id)::int
    from public.temporada_jogos j
    left join public.temporada_jogo_atletas a on a.jogo_id = j.id
   where extract(year from j.data) = p_ano
   group by j.id
  union all
  select 'app'::text, p.id::text, (p.data_hora at time zone 'America/Sao_Paulo')::date, null::text,
         coalesce(p.placar_casa, 0)::int, coalesce(p.placar_visitante, 0)::int,
         (select count(*)::int from public.sumula s where s.partida_id = p.id)
    from public.partidas p
   where p.status = 'finalizada'
     and extract(year from (p.data_hora at time zone 'America/Sao_Paulo')) = p_ano;
end $$;


ALTER FUNCTION public.temporada_jogos(p_ano integer) OWNER TO postgres;

--
-- Name: temporada_resumo(integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.temporada_resumo(p_ano integer) RETURNS TABLE(atleta_id uuid, nome text, jogos integer, jogos_vermelho integer, jogos_amarelo integer, gols integer, gols_contra integer, amarelos integer, azuis integer, vermelhos integer)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
#variable_conflict use_column
begin
  return query
  with base as (
    select t.atleta_id, t.jogos, t.jogos_vermelho, t.jogos_amarelo, t.gols, t.gols_contra,
           t.amarelos, t.azuis, t.vermelhos
      from public.temporada_totais t where t.ano = p_ano
    union all
    select a.atleta_id, 1,
           case when a.lado = 'vermelho' then 1 else 0 end,
           case when a.lado = 'amarelo' then 1 else 0 end,
           a.gols, a.gols_contra, a.amarelos, a.azuis, a.vermelhos
      from public.temporada_jogo_atletas a
      join public.temporada_jogos j on j.id = a.jogo_id
     where extract(year from j.data) = p_ano
    union all
    select s.atleta_id, 1,
           case when s.time_id = p.time_casa_id then 1 else 0 end,
           case when s.time_id = p.time_visitante_id then 1 else 0 end,
           coalesce(s.gols_1t, 0) + coalesce(s.gols_2t, 0),
           coalesce(s.gols_contra_1t, 0) + coalesce(s.gols_contra_2t, 0),
           coalesce(s.amarelo_1t, 0) + coalesce(s.amarelo_2t, 0),
           coalesce(s.azul_1t, 0) + coalesce(s.azul_2t, 0),
           coalesce(s.vermelho_1t, 0) + coalesce(s.vermelho_2t, 0)
      from public.sumula s
      join public.partidas p on p.id = s.partida_id
     where p.status = 'finalizada'
       and extract(year from (p.data_hora at time zone 'America/Sao_Paulo')) = p_ano
  )
  select b.atleta_id, t.nome, sum(b.jogos)::int, sum(b.jogos_vermelho)::int, sum(b.jogos_amarelo)::int,
         sum(b.gols)::int, sum(b.gols_contra)::int, sum(b.amarelos)::int, sum(b.azuis)::int, sum(b.vermelhos)::int
    from base b join public.atletas t on t.id = b.atleta_id
   group by b.atleta_id, t.nome;
end $$;


ALTER FUNCTION public.temporada_resumo(p_ano integer) OWNER TO postgres;

--
-- Name: temporada_salvar_assistencias_jogo(bigint, jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.temporada_salvar_assistencias_jogo(p_jogo bigint, p_linhas jsonb) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    AS $$
begin
  update temporada_jogo_atletas t
     set assistencias = coalesce((l->>'assistencias')::int, 0)
    from jsonb_array_elements(p_linhas) as l
   where t.jogo_id = p_jogo
     and t.atleta_id = (l->>'atleta_id')::uuid;
end;
$$;


ALTER FUNCTION public.temporada_salvar_assistencias_jogo(p_jogo bigint, p_linhas jsonb) OWNER TO postgres;

--
-- Name: temporada_salvar_gols_contra_jogo(bigint, jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.temporada_salvar_gols_contra_jogo(p_jogo bigint, p_linhas jsonb) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_admin() then raise exception 'Apenas administradores.'; end if;

  update public.temporada_jogo_atletas set gols_contra = 0 where jogo_id = p_jogo;

  update public.temporada_jogo_atletas a
     set gols_contra = greatest(0, x.gols_contra)
    from jsonb_to_recordset(coalesce(p_linhas, '[]'::jsonb)) as x(atleta_id uuid, gols_contra int)
   where a.jogo_id = p_jogo and a.atleta_id = x.atleta_id;
end $$;


ALTER FUNCTION public.temporada_salvar_gols_contra_jogo(p_jogo bigint, p_linhas jsonb) OWNER TO postgres;

--
-- Name: temporada_salvar_jogo(bigint, date, text, jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.temporada_salvar_jogo(p_id bigint, p_data date, p_obs text, p_jogadores jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_id bigint; r jsonb;
begin
  if not public.is_admin() then raise exception 'Apenas administradores.'; end if;
  if p_data is null then raise exception 'Informe a data do jogo.'; end if;
  if jsonb_array_length(coalesce(p_jogadores, '[]'::jsonb)) = 0 then
    raise exception 'Adicione ao menos um jogador.';
  end if;

  if p_id is null then
    insert into public.temporada_jogos (data, obs) values (p_data, nullif(trim(p_obs), '')) returning id into v_id;
  else
    update public.temporada_jogos set data = p_data, obs = nullif(trim(p_obs), '')
     where id = p_id returning id into v_id;
    if v_id is null then raise exception 'Jogo não encontrado.'; end if;
    delete from public.temporada_jogo_atletas where jogo_id = v_id;
  end if;

  for r in select * from jsonb_array_elements(p_jogadores) loop
    insert into public.temporada_jogo_atletas (jogo_id, atleta_id, lado, gols, amarelos, azuis, vermelhos)
    values (v_id, (r->>'atleta_id')::uuid, r->>'lado',
            coalesce((r->>'gols')::int, 0), coalesce((r->>'amarelos')::int, 0),
            coalesce((r->>'azuis')::int, 0), coalesce((r->>'vermelhos')::int, 0));
  end loop;
  return v_id;
end $$;


ALTER FUNCTION public.temporada_salvar_jogo(p_id bigint, p_data date, p_obs text, p_jogadores jsonb) OWNER TO postgres;

--
-- Name: temporada_salvar_totais(integer, integer, jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.temporada_salvar_totais(p_ano integer, p_jogos integer, p_linhas jsonb) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare r jsonb; v_jv int; v_ja int; v_g int; v_gc int; v_am int; v_az int; v_vr int;
begin
  if not public.is_admin() then raise exception 'Apenas administradores.'; end if;
  if p_ano < 2008 then raise exception 'Ano inválido.'; end if;

  insert into public.temporada_config (ano, jogos) values (p_ano, greatest(coalesce(p_jogos, 0), 0))
  on conflict (ano) do update set jogos = excluded.jogos;

  delete from public.temporada_totais where ano = p_ano;
  for r in select * from jsonb_array_elements(coalesce(p_linhas, '[]'::jsonb)) loop
    v_jv := coalesce(nullif(r->>'jogos_vermelho', '')::int, 0);
    v_ja := coalesce(nullif(r->>'jogos_amarelo', '')::int, 0);
    v_g  := coalesce(nullif(r->>'gols', '')::int, 0);
    v_gc := coalesce(nullif(r->>'gols_contra', '')::int, 0);
    v_am := coalesce(nullif(r->>'amarelos', '')::int, 0);
    v_az := coalesce(nullif(r->>'azuis', '')::int, 0);
    v_vr := coalesce(nullif(r->>'vermelhos', '')::int, 0);
    if (v_jv + v_ja + v_g + v_gc + v_am + v_az + v_vr) > 0 then
      insert into public.temporada_totais
        (ano, atleta_id, jogos, jogos_vermelho, jogos_amarelo, gols, gols_contra, amarelos, azuis, vermelhos)
      values (p_ano, (r->>'atleta_id')::uuid, v_jv + v_ja, v_jv, v_ja, v_g, v_gc, v_am, v_az, v_vr);
    end if;
  end loop;
end $$;


ALTER FUNCTION public.temporada_salvar_totais(p_ano integer, p_jogos integer, p_linhas jsonb) OWNER TO postgres;

--
-- Name: torcida_atual(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.torcida_atual(p_usuario uuid) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select torcida_total from torcida_rodadas
                    where usuario_id = p_usuario and valida
                    order by ordem desc limit 1), 1000);
$$;


ALTER FUNCTION public.torcida_atual(p_usuario uuid) OWNER TO postgres;

--
-- Name: torcida_efetiva(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.torcida_efetiva(p_uid uuid) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select case
    when exists (select 1 from public.torcida_liberados where usuario_id = p_uid)
      then greatest(public.torcida_atual(p_uid), 10000)
    else public.torcida_atual(p_uid)
  end;
$$;


ALTER FUNCTION public.torcida_efetiva(p_uid uuid) OWNER TO postgres;

--
-- Name: torcida_sincronizar(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.torcida_sincronizar() RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if auth.uid() is null then raise exception 'Não autenticado'; end if;
  perform public.torcida_sincronizar_usuario(auth.uid());
  return public.minha_torcida();
end $$;


ALTER FUNCTION public.torcida_sincronizar() OWNER TO postgres;

--
-- Name: torcida_sincronizar_todos(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.torcida_sincronizar_todos() RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  r record;
begin
  if auth.uid() is null then raise exception 'Não autenticado'; end if;
  for r in select id from perfis loop
    begin
      perform public.torcida_sincronizar_usuario(r.id);
    exception when others then
      raise warning 'torcida_sincronizar_usuario(%) falhou: %', r.id, sqlerrm;
    end;
  end loop;
end $$;


ALTER FUNCTION public.torcida_sincronizar_todos() OWNER TO postgres;

--
-- Name: torcida_sincronizar_usuario(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.torcida_sincronizar_usuario(p_uid uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  c_inicial   constant int := 1000;
  c_estreia   constant int := 100;
  c_mult      constant int := 10;
  c_teto      constant int := 250;
  c_seq_tam   constant int := 3;
  c_seq_bonus constant int := 150;
  c_rodadao   constant numeric := 100;
  c_capitao   constant numeric := 1.5;   -- multiplicador do capitão

  v_uid uuid := p_uid;
  v_lin jsonb;
  v_criado timestamptz;
  v_atletas uuid[] := '{}';
  v_cap uuid;
  v_tec uuid;
  r record;
  k text; b int; v_ok boolean;
  v_n int := 0; v_soma numeric := 0; v_seq int := 0; v_acima int := 0; v_total int := c_inicial;
  v_media numeric; v_base int; v_bseq int; v_bconq int; v_novas text[]; v_ganhas text[] := '{}';
  v_ordem int := 0; v_dif numeric; v_subiu boolean;
begin
  if v_uid is null then raise exception 'Usuário não informado'; end if;
  perform pg_advisory_xact_lock(hashtext('torcida:' || v_uid::text));

  -- última escalação salva do usuário (igual à minha_ultima_escalacao, mas para p_uid)
  select dados || jsonb_build_object('criado_em', criado_em)
    into v_lin
    from escalacoes_salvas
   where perfil_id = v_uid
   order by criado_em desc
   limit 1;

  if v_lin is not null and jsonb_typeof(v_lin) = 'object' then
    v_criado := nullif(v_lin->>'criado_em', '')::timestamptz;
    select coalesce(array_agg(distinct (s->>'id')::uuid), '{}') into v_atletas
      from jsonb_array_elements(coalesce(v_lin->'slots', '[]'::jsonb)) s
     where nullif(s->>'id', '') is not null;
    v_cap := nullif(v_lin->>'capitao', '')::uuid;
    if v_cap is not null and not (v_cap = any(v_atletas)) then v_cap := null; end if;
    -- quem está na vaga de técnico
    select nullif(s->>'id', '')::uuid into v_tec
      from jsonb_array_elements(coalesce(v_lin->'slots', '[]'::jsonb)) s
     where s->>'pos' = 'Tecnico' and nullif(s->>'id', '') is not null
     limit 1;
  end if;

  -- 1) rodadas finalizadas ainda não registradas (grava também o capitão e o técnico da escalação)
  if cardinality(v_atletas) > 0 then
    insert into torcida_rodadas (usuario_id, partida_id, atletas, capitao_id, tecnico_id)
    select v_uid, p.id, v_atletas, v_cap, v_tec from partidas p
     where p.status::text = 'finalizada'
       and p.conta_cartola
       and (v_criado is null or p.data_hora is null or v_criado <= p.data_hora)
       and not exists (select 1 from torcida_rodadas t where t.usuario_id = v_uid and t.partida_id = p.id);
  end if;

  -- 2) pontos de cada rodada (reflete correções de súmula); o capitão vale x1,5
  --    jogadores: todos da escalação menos quem está na vaga de técnico (que conta pela regra dele)
  update torcida_rodadas t
     set valida = (p.status::text = 'finalizada' and p.conta_cartola),
         pontos = case when p.status::text = 'finalizada' and p.conta_cartola
                       then coalesce((select sum(x.pontos * case when x.atleta_id = t.capitao_id then c_capitao else 1 end)
                                        from torcida_pontos_base x
                                       where x.partida_id = t.partida_id and x.atleta_id = any(t.atletas)
                                         and x.atleta_id is distinct from t.tecnico_id), 0)
                            + public.pontos_tecnico(t.partida_id, t.tecnico_id)
                       else t.pontos end
    from partidas p
   where p.id = t.partida_id and t.usuario_id = v_uid;

  -- 3) refaz a cadeia em ordem cronológica
  for r in
    select t.partida_id, t.pontos from torcida_rodadas t join partidas p on p.id = t.partida_id
     where t.usuario_id = v_uid and t.valida
     order by p.data_hora nulls last, p.id
  loop
    v_novas := '{}'; v_bconq := 0; v_bseq := 0; v_base := 0; v_subiu := false; v_media := null;

    if v_n = 0 then
      v_base := c_estreia;
    else
      v_media := v_soma / v_n;
      v_dif := r.pontos - v_media;
      if v_dif > 0 then
        v_base := least(floor(v_dif * c_mult)::int, c_teto);
        v_subiu := true;
      end if;
    end if;

    if v_subiu then v_seq := v_seq + 1; v_acima := v_acima + 1; else v_seq := 0; end if;
    if v_subiu and v_seq % c_seq_tam = 0 then v_bseq := c_seq_bonus; end if;
    v_n := v_n + 1; v_soma := v_soma + r.pontos;

    for k, b in select * from (values ('estreia',50),('veterano',100),('maratonista',200),
                                      ('embalado',100),('imparavel',200),('regular',150),('rodadao',100)) q(chave, bonus)
    loop
      if k = any(v_ganhas) then continue; end if;
      v_ok := case k
        when 'estreia'     then v_n >= 1
        when 'veterano'    then v_n >= 5
        when 'maratonista' then v_n >= 10
        when 'embalado'    then v_seq >= 3
        when 'imparavel'   then v_seq >= 5
        when 'regular'     then v_acima >= 5
        when 'rodadao'     then r.pontos >= c_rodadao
        else false end;
      if v_ok then v_novas := v_novas || k; v_ganhas := v_ganhas || k; v_bconq := v_bconq + b; end if;
    end loop;

    v_total := v_total + v_base + v_bseq + v_bconq;
    v_ordem := v_ordem + 1;
    update torcida_rodadas
       set ordem = v_ordem, media_anterior = round(v_media, 2), ganho_base = v_base,
           bonus_sequencia = v_bseq, bonus_conquistas = v_bconq, sequencia = v_seq,
           conquistas = v_novas, torcida_total = v_total
     where usuario_id = v_uid and partida_id = r.partida_id;
  end loop;
end $$;


ALTER FUNCTION public.torcida_sincronizar_usuario(p_uid uuid) OWNER TO postgres;

--
-- Name: trg_partida_finalizada_sincroniza(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.trg_partida_finalizada_sincroniza() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  begin
    perform public.sincronizar_torcida_todos();
  exception when others then
    raise warning 'Sincronização de torcida falhou: %', sqlerrm;
  end;
  return new;
end;
$$;


ALTER FUNCTION public.trg_partida_finalizada_sincroniza() OWNER TO postgres;

--
-- Name: validar_atleta_mesma_partida(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.validar_atleta_mesma_partida() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
    if not exists (
        select 1
        from public.escalacoes e
        join public.sumula s on s.partida_id = e.partida_id
        where e.id = new.escalacao_id and s.id = new.sumula_id
    ) then
        raise exception 'Atleta não pertence à partida desta escalação';
    end if;
    return new;
end;
$$;


ALTER FUNCTION public.validar_atleta_mesma_partida() OWNER TO postgres;

--
-- Name: validar_escudo(jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.validar_escudo(e jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    AS $_$
declare
  s jsonb;
  k text;
begin
  if e is null then return true; end if;
  if jsonb_typeof(e) <> 'object' then return false; end if;

  -- cores
  foreach k in array array['cor1','cor2','cor_borda','cor_simbolo'] loop
    if coalesce(e ->> k, '') !~ '^#[0-9a-fA-F]{6}$' then return false; end if;
  end loop;

  -- chaves de forma, padrão e símbolo
  if coalesce(e ->> 'forma',   '') !~ '^[a-z0-9_]{1,40}$' then return false; end if;
  if coalesce(e ->> 'padrao',  'liso')   !~ '^[a-z0-9_]{1,40}$' then return false; end if;
  if coalesce(e ->> 'simbolo', 'nenhum') !~ '^[a-z0-9_]{1,40}$' then return false; end if;

  -- sigla: até 3 letras/números maiúsculos
  if coalesce(e ->> 'sigla', '') !~ '^[A-Z0-9]{0,3}$' then return false; end if;

  -- escala (escudos antigos)
  if e ? 'escala' then
    if jsonb_typeof(e -> 'escala') <> 'number' then return false; end if;
    if (e ->> 'escala')::numeric not between 50 and 150 then return false; end if;
  end if;

  -- camadas visíveis
  foreach k in array array['fundo','faixas','contorno'] loop
    if e ? k and jsonb_typeof(e -> k) <> 'boolean' then return false; end if;
  end loop;

  -- símbolos posicionados (até 3)
  if e ? 'simbolos' then
    if jsonb_typeof(e -> 'simbolos') <> 'array' then return false; end if;
    if jsonb_array_length(e -> 'simbolos') > 3 then return false; end if;

    for s in select * from jsonb_array_elements(e -> 'simbolos') loop
      if jsonb_typeof(s) <> 'object' then return false; end if;
      if coalesce(s ->> 'chave', '') !~ '^[a-z0-9_]{1,40}$' then return false; end if;
      if jsonb_typeof(s -> 'x') <> 'number' or (s ->> 'x')::numeric not between 0 and 100 then return false; end if;
      if jsonb_typeof(s -> 'y') <> 'number' or (s ->> 'y')::numeric not between 0 and 120 then return false; end if;
      if jsonb_typeof(s -> 'tamanho') <> 'number' or (s ->> 'tamanho')::numeric not between 1 and 60 then return false; end if;
      if s ? 'visivel' and jsonb_typeof(s -> 'visivel') <> 'boolean' then return false; end if;
    end loop;
  end if;

  return true;
end;
$_$;


ALTER FUNCTION public.validar_escudo(e jsonb) OWNER TO postgres;

--
-- Name: validar_time_da_partida(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.validar_time_da_partida() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
    if new.time_id is not null and not exists (
        select 1 from public.partidas m
        where m.id = new.partida_id
          and new.time_id in (m.time_casa_id, m.time_visitante_id)
    ) then
        raise exception 'O time informado não participa desta partida';
    end if;
    return new;
end;
$$;


ALTER FUNCTION public.validar_time_da_partida() OWNER TO postgres;

--
-- Name: escalacao_atletas_antiga; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.escalacao_atletas_antiga (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    escalacao_id uuid NOT NULL,
    sumula_id uuid NOT NULL,
    eh_capitao boolean DEFAULT false NOT NULL
);


ALTER TABLE public.escalacao_atletas_antiga OWNER TO postgres;

--
-- Name: escalacoes_antiga; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.escalacoes_antiga (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    usuario_id uuid DEFAULT auth.uid() NOT NULL,
    partida_id uuid NOT NULL,
    criado_em timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.escalacoes_antiga OWNER TO postgres;

--
-- Name: escalacoes_arquivo; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.escalacoes_arquivo (
    id bigint NOT NULL,
    perfil_id uuid NOT NULL,
    dados jsonb NOT NULL,
    criado_em timestamp with time zone NOT NULL,
    arquivada_em timestamp with time zone DEFAULT now() NOT NULL,
    partida_nova uuid
);


ALTER TABLE public.escalacoes_arquivo OWNER TO postgres;

--
-- Name: escalacoes_arquivo_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.escalacoes_arquivo ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.escalacoes_arquivo_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: escalacoes_salvas; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.escalacoes_salvas (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    perfil_id uuid NOT NULL,
    dados jsonb NOT NULL,
    criado_em timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.escalacoes_salvas OWNER TO postgres;

--
-- Name: historico_apelidos; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.historico_apelidos (
    nome_planilha text NOT NULL,
    nome_atleta text NOT NULL
);


ALTER TABLE public.historico_apelidos OWNER TO postgres;

--
-- Name: historico_artilheiros; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.historico_artilheiros AS
SELECT
    NULL::bigint AS jogador_id,
    NULL::integer AS linha_origem,
    NULL::text AS nome_planilha,
    NULL::text AS nome,
    NULL::uuid AS atleta_id,
    NULL::boolean AS ativo,
    NULL::integer AS total,
    NULL::integer AS total_anos,
    NULL::integer AS gols_outros,
    NULL::integer AS primeiro_ano,
    NULL::integer AS ultimo_ano;


ALTER VIEW public.historico_artilheiros OWNER TO postgres;

--
-- Name: historico_gols; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.historico_gols (
    jogador_id bigint NOT NULL,
    ano integer,
    gols integer NOT NULL,
    gols_base integer,
    CONSTRAINT historico_gols_ano_check CHECK (((ano >= 2008) AND (ano <= 2100))),
    CONSTRAINT historico_gols_gols_check CHECK ((gols >= 0))
);


ALTER TABLE public.historico_gols OWNER TO postgres;

--
-- Name: historico_gols_bkp2_20261009; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.historico_gols_bkp2_20261009 (
    jogador_id bigint,
    ano integer,
    gols integer,
    gols_base integer
);


ALTER TABLE public.historico_gols_bkp2_20261009 OWNER TO postgres;

--
-- Name: historico_gols_bkp_20261009; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.historico_gols_bkp_20261009 (
    jogador_id bigint,
    ano integer,
    gols integer,
    gols_base integer
);


ALTER TABLE public.historico_gols_bkp_20261009 OWNER TO postgres;

--
-- Name: historico_jogadores; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.historico_jogadores (
    id bigint NOT NULL,
    linha_origem integer NOT NULL,
    nome_planilha text NOT NULL,
    atleta_id uuid,
    ativo boolean DEFAULT false NOT NULL,
    nome text,
    joga_pelada boolean DEFAULT false NOT NULL
);


ALTER TABLE public.historico_jogadores OWNER TO postgres;

--
-- Name: partidas; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.partidas (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    numero_rodada integer NOT NULL,
    data_hora timestamp with time zone NOT NULL,
    time_casa_id uuid NOT NULL,
    time_visitante_id uuid NOT NULL,
    status public.status_partida DEFAULT 'agendada'::public.status_partida NOT NULL,
    mercado_aberto boolean DEFAULT false NOT NULL,
    placar_casa smallint DEFAULT 0 NOT NULL,
    placar_visitante smallint DEFAULT 0 NOT NULL,
    criado_por uuid DEFAULT auth.uid(),
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    conta_cartola boolean DEFAULT true NOT NULL,
    CONSTRAINT partidas_check CHECK ((time_casa_id <> time_visitante_id)),
    CONSTRAINT partidas_numero_rodada_check CHECK ((numero_rodada > 0)),
    CONSTRAINT partidas_placar_casa_check CHECK ((placar_casa >= 0)),
    CONSTRAINT partidas_placar_visitante_check CHECK ((placar_visitante >= 0))
);


ALTER TABLE public.partidas OWNER TO postgres;

--
-- Name: COLUMN partidas.conta_cartola; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.partidas.conta_cartola IS 'true = a partida pontua no Cartola (torcida, ranking). false = so estatistica da pelada.';


--
-- Name: temporada_jogos; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.temporada_jogos (
    id bigint NOT NULL,
    data date NOT NULL,
    obs text,
    criado_em timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.temporada_jogos OWNER TO postgres;

--
-- Name: temporada_totais; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.temporada_totais (
    ano integer NOT NULL,
    atleta_id uuid NOT NULL,
    jogos integer DEFAULT 0 NOT NULL,
    gols integer DEFAULT 0 NOT NULL,
    amarelos integer DEFAULT 0 NOT NULL,
    azuis integer DEFAULT 0 NOT NULL,
    vermelhos integer DEFAULT 0 NOT NULL,
    gols_contra integer DEFAULT 0 NOT NULL,
    jogos_vermelho integer DEFAULT 0 NOT NULL,
    jogos_amarelo integer DEFAULT 0 NOT NULL,
    assistencias integer DEFAULT 0 NOT NULL,
    CONSTRAINT temporada_totais_amarelos_check CHECK (((amarelos >= 0) AND (amarelos <= 99))),
    CONSTRAINT temporada_totais_azuis_check CHECK (((azuis >= 0) AND (azuis <= 99))),
    CONSTRAINT temporada_totais_gols_check CHECK (((gols >= 0) AND (gols <= 999))),
    CONSTRAINT temporada_totais_gols_contra_check CHECK (((gols_contra >= 0) AND (gols_contra <= 999))),
    CONSTRAINT temporada_totais_jogos_amarelo_check CHECK (((jogos_amarelo >= 0) AND (jogos_amarelo <= 500))),
    CONSTRAINT temporada_totais_jogos_check CHECK (((jogos >= 0) AND (jogos <= 500))),
    CONSTRAINT temporada_totais_jogos_vermelho_check CHECK (((jogos_vermelho >= 0) AND (jogos_vermelho <= 500))),
    CONSTRAINT temporada_totais_vermelhos_check CHECK (((vermelhos >= 0) AND (vermelhos <= 99)))
);


ALTER TABLE public.temporada_totais OWNER TO postgres;

--
-- Name: historico_gols_total; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.historico_gols_total AS
 WITH anos_detalhe AS (
         SELECT (EXTRACT(year FROM temporada_jogos.data))::integer AS ano
           FROM public.temporada_jogos
        UNION
         SELECT temporada_totais.ano
           FROM public.temporada_totais
        UNION
         SELECT (EXTRACT(year FROM (partidas.data_hora AT TIME ZONE 'America/Sao_Paulo'::text)))::integer AS "extract"
           FROM public.partidas
          WHERE (partidas.status = 'finalizada'::public.status_partida)
        ), mapa AS (
         SELECT DISTINCT ON (historico_jogadores.atleta_id) historico_jogadores.id,
            historico_jogadores.atleta_id
           FROM public.historico_jogadores
          WHERE (historico_jogadores.atleta_id IS NOT NULL)
          ORDER BY historico_jogadores.atleta_id, historico_jogadores.id
        )
 SELECT g.jogador_id,
    g.ano,
    g.gols,
    g.gols_base
   FROM public.historico_gols g
  WHERE ((g.ano IS NULL) OR (NOT (g.ano IN ( SELECT anos_detalhe.ano
           FROM anos_detalhe))))
UNION ALL
 SELECT m.id AS jogador_id,
    d.ano,
    t.gols,
    NULL::integer AS gols_base
   FROM ((anos_detalhe d
     CROSS JOIN LATERAL public.temporada_resumo(d.ano) t(atleta_id, nome, jogos, jogos_vermelho, jogos_amarelo, gols, gols_contra, amarelos, azuis, vermelhos))
     JOIN mapa m ON ((m.atleta_id = t.atleta_id)))
  WHERE (t.gols > 0);


ALTER VIEW public.historico_gols_total OWNER TO postgres;

--
-- Name: historico_jogadores_bkp_20261009; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.historico_jogadores_bkp_20261009 (
    id bigint,
    linha_origem integer,
    nome_planilha text,
    atleta_id uuid,
    ativo boolean,
    nome text
);


ALTER TABLE public.historico_jogadores_bkp_20261009 OWNER TO postgres;

--
-- Name: historico_jogadores_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.historico_jogadores ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.historico_jogadores_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: mercado_config; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.mercado_config (
    id boolean DEFAULT true NOT NULL,
    aberto boolean DEFAULT true NOT NULL,
    atualizado_em timestamp with time zone DEFAULT now() NOT NULL,
    atualizado_por uuid,
    CONSTRAINT mercado_config_id_check CHECK (id)
);


ALTER TABLE public.mercado_config OWNER TO postgres;

--
-- Name: ordem_chegada; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.ordem_chegada (
    partida_id uuid NOT NULL,
    atleta_id uuid NOT NULL,
    posicao integer NOT NULL,
    lado text DEFAULT 'casa'::text NOT NULL
);


ALTER TABLE public.ordem_chegada OWNER TO postgres;

--
-- Name: perfis; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.perfis (
    id uuid NOT NULL,
    nome_usuario text NOT NULL,
    nome_time text NOT NULL,
    eh_admin boolean DEFAULT false NOT NULL,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    escudo jsonb,
    clube jsonb DEFAULT '{}'::jsonb NOT NULL,
    cards_config jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT perfis_escudo_valido CHECK (public.validar_escudo(escudo)),
    CONSTRAINT perfis_nome_time_check CHECK (((char_length(nome_time) >= 2) AND (char_length(nome_time) <= 40))),
    CONSTRAINT perfis_nome_usuario_check CHECK ((nome_usuario ~ '^[a-z0-9_.]{3,20}$'::text))
);


ALTER TABLE public.perfis OWNER TO postgres;

--
-- Name: COLUMN perfis.escudo; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.perfis.escudo IS 'Configuração do escudo do time (JSON). Desenhado em SVG pelo app.';


--
-- Name: sumula; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.sumula (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    partida_id uuid NOT NULL,
    atleta_id uuid NOT NULL,
    ordem_chegada smallint,
    time_id uuid,
    presente boolean DEFAULT true NOT NULL,
    gols_1t smallint DEFAULT 0 NOT NULL,
    gols_2t smallint DEFAULT 0 NOT NULL,
    amarelo_1t smallint DEFAULT 0 NOT NULL,
    amarelo_2t smallint DEFAULT 0 NOT NULL,
    azul_1t smallint DEFAULT 0 NOT NULL,
    azul_2t smallint DEFAULT 0 NOT NULL,
    vermelho_1t smallint DEFAULT 0 NOT NULL,
    vermelho_2t smallint DEFAULT 0 NOT NULL,
    numero smallint,
    gols_contra_1t smallint DEFAULT 0 NOT NULL,
    gols_contra_2t smallint DEFAULT 0 NOT NULL,
    assistencias smallint DEFAULT 0 NOT NULL,
    chutes_gol smallint DEFAULT 0 NOT NULL,
    defesas smallint DEFAULT 0 NOT NULL,
    penaltis_cometidos smallint DEFAULT 0 NOT NULL,
    penaltis_perdidos smallint DEFAULT 0 NOT NULL,
    assistencias_1t smallint DEFAULT 0 NOT NULL,
    assistencias_2t smallint DEFAULT 0 NOT NULL,
    chutes_gol_1t smallint DEFAULT 0 NOT NULL,
    chutes_gol_2t smallint DEFAULT 0 NOT NULL,
    defesas_1t smallint DEFAULT 0 NOT NULL,
    defesas_2t smallint DEFAULT 0 NOT NULL,
    penaltis_cometidos_1t smallint DEFAULT 0 NOT NULL,
    penaltis_cometidos_2t smallint DEFAULT 0 NOT NULL,
    penaltis_perdidos_1t smallint DEFAULT 0 NOT NULL,
    penaltis_perdidos_2t smallint DEFAULT 0 NOT NULL,
    gols_assistidos jsonb DEFAULT '[]'::jsonb NOT NULL,
    passes_certos smallint DEFAULT 0 NOT NULL,
    passes_certos_1t smallint DEFAULT 0 NOT NULL,
    passes_certos_2t smallint DEFAULT 0 NOT NULL,
    faltas_cometidas smallint DEFAULT 0 NOT NULL,
    faltas_cometidas_1t smallint DEFAULT 0 NOT NULL,
    faltas_cometidas_2t smallint DEFAULT 0 NOT NULL,
    desarmes smallint DEFAULT 0 NOT NULL,
    desarmes_1t smallint DEFAULT 0 NOT NULL,
    desarmes_2t smallint DEFAULT 0 NOT NULL,
    CONSTRAINT sumula_amarelo_1t_check CHECK ((amarelo_1t >= 0)),
    CONSTRAINT sumula_amarelo_2t_check CHECK ((amarelo_2t >= 0)),
    CONSTRAINT sumula_assistencias_check CHECK (((assistencias >= 0) AND (assistencias <= 30))),
    CONSTRAINT sumula_azul_1t_check CHECK ((azul_1t >= 0)),
    CONSTRAINT sumula_azul_2t_check CHECK ((azul_2t >= 0)),
    CONSTRAINT sumula_chutes_gol_check CHECK (((chutes_gol >= 0) AND (chutes_gol <= 99))),
    CONSTRAINT sumula_defesas_check CHECK (((defesas >= 0) AND (defesas <= 99))),
    CONSTRAINT sumula_gols_1t_check CHECK ((gols_1t >= 0)),
    CONSTRAINT sumula_gols_2t_check CHECK ((gols_2t >= 0)),
    CONSTRAINT sumula_gols_contra_1t_check CHECK (((gols_contra_1t >= 0) AND (gols_contra_1t <= 20))),
    CONSTRAINT sumula_gols_contra_2t_check CHECK (((gols_contra_2t >= 0) AND (gols_contra_2t <= 20))),
    CONSTRAINT sumula_numero_check CHECK (((numero >= 1) AND (numero <= 99))),
    CONSTRAINT sumula_numero_ck CHECK (((numero IS NULL) OR ((numero >= 1) AND (numero <= 99)))),
    CONSTRAINT sumula_ordem_chegada_check CHECK (((ordem_chegada IS NULL) OR (ordem_chegada >= 1))),
    CONSTRAINT sumula_penaltis_cometidos_check CHECK (((penaltis_cometidos >= 0) AND (penaltis_cometidos <= 20))),
    CONSTRAINT sumula_penaltis_perdidos_check CHECK (((penaltis_perdidos >= 0) AND (penaltis_perdidos <= 20))),
    CONSTRAINT sumula_vermelho_1t_check CHECK ((vermelho_1t >= 0)),
    CONSTRAINT sumula_vermelho_2t_check CHECK ((vermelho_2t >= 0))
);


ALTER TABLE public.sumula OWNER TO postgres;

--
-- Name: pontos_atleta_partida; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.pontos_atleta_partida AS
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
               FROM public.pontuacao_linhas(('GOL'::text = ANY (a.posicoes)), (COALESCE(pro.gols, 0) + COALESCE(con.gols_contra, 0)), (COALESCE(con.gols, 0) + COALESCE(pro.gols_contra, 0)), ((s.gols_1t + s.gols_2t))::integer, (s.assistencias)::integer, (s.chutes_gol)::integer, (s.defesas)::integer, ((s.amarelo_1t + s.amarelo_2t))::integer, ((s.azul_1t + s.azul_2t))::integer, ((s.vermelho_1t + s.vermelho_2t))::integer, (s.penaltis_cometidos)::integer, (s.penaltis_perdidos)::integer, ((s.gols_contra_1t + s.gols_contra_2t))::integer, (s.passes_certos)::integer, (s.faltas_cometidas)::integer, (s.desarmes)::integer) l(ordem, descricao, quantidade, pontos)), (0)::numeric)
            ELSE (0)::numeric
        END)::numeric(8,2) AS pontos
   FROM (((public.sumula s
     JOIN public.atletas a ON ((a.id = s.atleta_id)))
     LEFT JOIN gols_lado pro ON (((pro.partida_id = s.partida_id) AND (pro.time_id = s.time_id))))
     LEFT JOIN gols_lado con ON (((con.partida_id = s.partida_id) AND (con.time_id IS DISTINCT FROM s.time_id))));


ALTER VIEW public.pontos_atleta_partida OWNER TO postgres;

--
-- Name: regras_pontuacao_antiga; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.regras_pontuacao_antiga (
    id boolean DEFAULT true NOT NULL,
    pontos_presenca numeric(6,2) DEFAULT 1 NOT NULL,
    pontos_gol numeric(6,2) DEFAULT 8 NOT NULL,
    pontos_amarelo numeric(6,2) DEFAULT '-2'::integer NOT NULL,
    pontos_azul numeric(6,2) DEFAULT '-3'::integer NOT NULL,
    pontos_vermelho numeric(6,2) DEFAULT '-5'::integer NOT NULL,
    multiplicador_capitao numeric(4,2) DEFAULT 1.5 NOT NULL,
    atualizado_em timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT regras_pontuacao_id_check CHECK (id),
    CONSTRAINT regras_pontuacao_multiplicador_capitao_check CHECK ((multiplicador_capitao >= (0)::numeric))
);


ALTER TABLE public.regras_pontuacao_antiga OWNER TO postgres;

--
-- Name: TABLE regras_pontuacao_antiga; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.regras_pontuacao_antiga IS 'Valores PADRÃO para novas partidas. Cada partida guarda sua própria cópia (partidas.regra_*).';


--
-- Name: sumula_camisas; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.sumula_camisas (
    partida_id uuid NOT NULL,
    atleta_id uuid NOT NULL,
    lado text NOT NULL,
    numero integer NOT NULL,
    CONSTRAINT sumula_camisas_numero_check CHECK ((numero >= 1))
);


ALTER TABLE public.sumula_camisas OWNER TO postgres;

--
-- Name: temporada_config; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.temporada_config (
    ano integer NOT NULL,
    jogos integer DEFAULT 0 NOT NULL,
    CONSTRAINT temporada_config_jogos_check CHECK (((jogos >= 0) AND (jogos <= 500)))
);


ALTER TABLE public.temporada_config OWNER TO postgres;

--
-- Name: temporada_jogo_atletas; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.temporada_jogo_atletas (
    jogo_id bigint NOT NULL,
    atleta_id uuid NOT NULL,
    lado text NOT NULL,
    gols integer DEFAULT 0 NOT NULL,
    amarelos integer DEFAULT 0 NOT NULL,
    azuis integer DEFAULT 0 NOT NULL,
    vermelhos integer DEFAULT 0 NOT NULL,
    gols_contra integer DEFAULT 0 NOT NULL,
    assistencias integer DEFAULT 0 NOT NULL,
    CONSTRAINT temporada_jogo_atletas_amarelos_check CHECK (((amarelos >= 0) AND (amarelos <= 9))),
    CONSTRAINT temporada_jogo_atletas_azuis_check CHECK (((azuis >= 0) AND (azuis <= 9))),
    CONSTRAINT temporada_jogo_atletas_gols_check CHECK (((gols >= 0) AND (gols <= 99))),
    CONSTRAINT temporada_jogo_atletas_gols_contra_check CHECK (((gols_contra >= 0) AND (gols_contra <= 99))),
    CONSTRAINT temporada_jogo_atletas_lado_check CHECK ((lado = ANY (ARRAY['vermelho'::text, 'amarelo'::text]))),
    CONSTRAINT temporada_jogo_atletas_vermelhos_check CHECK (((vermelhos >= 0) AND (vermelhos <= 9)))
);


ALTER TABLE public.temporada_jogo_atletas OWNER TO postgres;

--
-- Name: temporada_jogos_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.temporada_jogos ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.temporada_jogos_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: times_reais; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.times_reais (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    nome text NOT NULL,
    cor_hex text NOT NULL,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT times_reais_cor_hex_check CHECK ((cor_hex ~ '^#[0-9A-Fa-f]{6}$'::text))
);


ALTER TABLE public.times_reais OWNER TO postgres;

--
-- Name: torcida_liberados; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.torcida_liberados (
    usuario_id uuid NOT NULL
);


ALTER TABLE public.torcida_liberados OWNER TO postgres;

--
-- Name: torcida_pontos_base; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.torcida_pontos_base AS
 SELECT atleta_id,
    partida_id,
    pontos
   FROM public.pontos_atleta_partida;


ALTER VIEW public.torcida_pontos_base OWNER TO postgres;

--
-- Name: torcida_rodadas; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.torcida_rodadas (
    usuario_id uuid NOT NULL,
    partida_id uuid NOT NULL,
    ordem integer,
    atletas uuid[] DEFAULT '{}'::uuid[] NOT NULL,
    valida boolean DEFAULT true NOT NULL,
    pontos numeric(10,2) DEFAULT 0 NOT NULL,
    media_anterior numeric(10,2),
    ganho_base integer DEFAULT 0 NOT NULL,
    bonus_sequencia integer DEFAULT 0 NOT NULL,
    bonus_conquistas integer DEFAULT 0 NOT NULL,
    sequencia integer DEFAULT 0 NOT NULL,
    conquistas text[] DEFAULT '{}'::text[] NOT NULL,
    torcida_total integer DEFAULT 1000 NOT NULL,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    capitao_id uuid,
    tecnico_id uuid
);


ALTER TABLE public.torcida_rodadas OWNER TO postgres;

--
-- Name: atletas atletas_nome_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.atletas
    ADD CONSTRAINT atletas_nome_key UNIQUE (nome);


--
-- Name: atletas atletas_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.atletas
    ADD CONSTRAINT atletas_pkey PRIMARY KEY (id);


--
-- Name: escalacao_atletas_antiga escalacao_atletas_escalacao_id_sumula_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.escalacao_atletas_antiga
    ADD CONSTRAINT escalacao_atletas_escalacao_id_sumula_id_key UNIQUE (escalacao_id, sumula_id);


--
-- Name: escalacao_atletas_antiga escalacao_atletas_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.escalacao_atletas_antiga
    ADD CONSTRAINT escalacao_atletas_pkey PRIMARY KEY (id);


--
-- Name: escalacoes_arquivo escalacoes_arquivo_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.escalacoes_arquivo
    ADD CONSTRAINT escalacoes_arquivo_pkey PRIMARY KEY (id);


--
-- Name: escalacoes_antiga escalacoes_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.escalacoes_antiga
    ADD CONSTRAINT escalacoes_pkey PRIMARY KEY (id);


--
-- Name: escalacoes_salvas escalacoes_salvas_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.escalacoes_salvas
    ADD CONSTRAINT escalacoes_salvas_pkey PRIMARY KEY (id);


--
-- Name: escalacoes_antiga escalacoes_usuario_id_partida_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.escalacoes_antiga
    ADD CONSTRAINT escalacoes_usuario_id_partida_id_key UNIQUE (usuario_id, partida_id);


--
-- Name: historico_apelidos historico_apelidos_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.historico_apelidos
    ADD CONSTRAINT historico_apelidos_pkey PRIMARY KEY (nome_planilha);


--
-- Name: historico_jogadores historico_jogadores_linha_origem_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.historico_jogadores
    ADD CONSTRAINT historico_jogadores_linha_origem_key UNIQUE (linha_origem);


--
-- Name: historico_jogadores historico_jogadores_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.historico_jogadores
    ADD CONSTRAINT historico_jogadores_pkey PRIMARY KEY (id);


--
-- Name: mercado_config mercado_config_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.mercado_config
    ADD CONSTRAINT mercado_config_pkey PRIMARY KEY (id);


--
-- Name: ordem_chegada ordem_chegada_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ordem_chegada
    ADD CONSTRAINT ordem_chegada_pkey PRIMARY KEY (partida_id, atleta_id);


--
-- Name: partidas partidas_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.partidas
    ADD CONSTRAINT partidas_pkey PRIMARY KEY (id);


--
-- Name: perfis perfis_nome_usuario_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.perfis
    ADD CONSTRAINT perfis_nome_usuario_key UNIQUE (nome_usuario);


--
-- Name: perfis perfis_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.perfis
    ADD CONSTRAINT perfis_pkey PRIMARY KEY (id);


--
-- Name: regras_pontuacao_antiga regras_pontuacao_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.regras_pontuacao_antiga
    ADD CONSTRAINT regras_pontuacao_pkey PRIMARY KEY (id);


--
-- Name: sumula_camisas sumula_camisas_partida_id_lado_numero_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.sumula_camisas
    ADD CONSTRAINT sumula_camisas_partida_id_lado_numero_key UNIQUE (partida_id, lado, numero);


--
-- Name: sumula_camisas sumula_camisas_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.sumula_camisas
    ADD CONSTRAINT sumula_camisas_pkey PRIMARY KEY (partida_id, atleta_id);


--
-- Name: sumula sumula_partida_id_atleta_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.sumula
    ADD CONSTRAINT sumula_partida_id_atleta_id_key UNIQUE (partida_id, atleta_id);


--
-- Name: sumula sumula_partida_id_ordem_chegada_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.sumula
    ADD CONSTRAINT sumula_partida_id_ordem_chegada_key UNIQUE (partida_id, ordem_chegada) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: sumula sumula_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.sumula
    ADD CONSTRAINT sumula_pkey PRIMARY KEY (id);


--
-- Name: temporada_config temporada_config_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.temporada_config
    ADD CONSTRAINT temporada_config_pkey PRIMARY KEY (ano);


--
-- Name: temporada_jogo_atletas temporada_jogo_atletas_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.temporada_jogo_atletas
    ADD CONSTRAINT temporada_jogo_atletas_pkey PRIMARY KEY (jogo_id, atleta_id);


--
-- Name: temporada_jogos temporada_jogos_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.temporada_jogos
    ADD CONSTRAINT temporada_jogos_pkey PRIMARY KEY (id);


--
-- Name: temporada_totais temporada_totais_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.temporada_totais
    ADD CONSTRAINT temporada_totais_pkey PRIMARY KEY (ano, atleta_id);


--
-- Name: times_reais times_reais_nome_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.times_reais
    ADD CONSTRAINT times_reais_nome_key UNIQUE (nome);


--
-- Name: times_reais times_reais_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.times_reais
    ADD CONSTRAINT times_reais_pkey PRIMARY KEY (id);


--
-- Name: torcida_liberados torcida_liberados_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.torcida_liberados
    ADD CONSTRAINT torcida_liberados_pkey PRIMARY KEY (usuario_id);


--
-- Name: torcida_rodadas torcida_rodadas_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.torcida_rodadas
    ADD CONSTRAINT torcida_rodadas_pkey PRIMARY KEY (usuario_id, partida_id);


--
-- Name: escalacoes_salvas_perfil_idx; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX escalacoes_salvas_perfil_idx ON public.escalacoes_salvas USING btree (perfil_id, criado_em DESC);


--
-- Name: historico_gols_uk; Type: INDEX; Schema: public; Owner: postgres
--

CREATE UNIQUE INDEX historico_gols_uk ON public.historico_gols USING btree (jogador_id, COALESCE(ano, 0));


--
-- Name: partidas_numero_rodada_idx; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX partidas_numero_rodada_idx ON public.partidas USING btree (numero_rodada);


--
-- Name: partidas_status_data_hora_idx; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX partidas_status_data_hora_idx ON public.partidas USING btree (status, data_hora);


--
-- Name: sumula_partida_id_idx; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX sumula_partida_id_idx ON public.sumula USING btree (partida_id);


--
-- Name: um_capitao_por_escalacao; Type: INDEX; Schema: public; Owner: postgres
--

CREATE UNIQUE INDEX um_capitao_por_escalacao ON public.escalacao_atletas_antiga USING btree (escalacao_id) WHERE eh_capitao;


--
-- Name: historico_artilheiros _RETURN; Type: RULE; Schema: public; Owner: postgres
--

CREATE OR REPLACE VIEW public.historico_artilheiros AS
 SELECT j.id AS jogador_id,
    j.linha_origem,
    j.nome_planilha,
    COALESCE(j.nome, a.nome, initcap(lower(j.nome_planilha))) AS nome,
    j.atleta_id,
    j.ativo,
    (sum(g.gols))::integer AS total,
    (sum(g.gols) FILTER (WHERE (g.ano IS NOT NULL)))::integer AS total_anos,
    (sum(g.gols) FILTER (WHERE (g.ano IS NULL)))::integer AS gols_outros,
    min(g.ano) AS primeiro_ano,
    max(g.ano) AS ultimo_ano
   FROM ((public.historico_jogadores j
     LEFT JOIN public.atletas a ON ((a.id = j.atleta_id)))
     LEFT JOIN public.historico_gols_total g ON ((g.jogador_id = j.id)))
  GROUP BY j.id, a.nome;


--
-- Name: escalacao_atletas_antiga escalacao_atletas_limite; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER escalacao_atletas_limite BEFORE INSERT ON public.escalacao_atletas_antiga FOR EACH ROW EXECUTE FUNCTION public.limitar_atletas_escalacao();


--
-- Name: escalacao_atletas_antiga escalacao_atletas_mesma_partida; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER escalacao_atletas_mesma_partida BEFORE INSERT OR UPDATE ON public.escalacao_atletas_antiga FOR EACH ROW EXECUTE FUNCTION public.validar_atleta_mesma_partida();


--
-- Name: partidas partida_finalizada_sincroniza; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER partida_finalizada_sincroniza AFTER UPDATE OF status ON public.partidas FOR EACH ROW WHEN ((((new.status)::text = 'finalizada'::text) AND ((old.status)::text IS DISTINCT FROM 'finalizada'::text))) EXECUTE FUNCTION public.trg_partida_finalizada_sincroniza();


--
-- Name: partidas partidas_fechar_mercado; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER partidas_fechar_mercado BEFORE INSERT OR UPDATE ON public.partidas FOR EACH ROW EXECUTE FUNCTION public.fechar_mercado_ao_iniciar();


--
-- Name: sumula sumula_definir_ordem; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER sumula_definir_ordem BEFORE INSERT ON public.sumula FOR EACH ROW EXECUTE FUNCTION public.definir_ordem_chegada();


--
-- Name: sumula sumula_validar_time; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER sumula_validar_time BEFORE INSERT OR UPDATE ON public.sumula FOR EACH ROW EXECUTE FUNCTION public.validar_time_da_partida();


--
-- Name: atletas trg_historico_atleta; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_historico_atleta AFTER INSERT ON public.atletas FOR EACH ROW EXECUTE FUNCTION public._historico_gatilho_atleta();


--
-- Name: partidas trg_historico_partidas; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_historico_partidas AFTER UPDATE OF status ON public.partidas FOR EACH STATEMENT EXECUTE FUNCTION public._historico_gatilho();


--
-- Name: sumula trg_historico_sumula; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_historico_sumula AFTER INSERT OR DELETE OR UPDATE ON public.sumula FOR EACH STATEMENT EXECUTE FUNCTION public._historico_gatilho();


--
-- Name: escalacao_atletas_antiga escalacao_atletas_escalacao_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.escalacao_atletas_antiga
    ADD CONSTRAINT escalacao_atletas_escalacao_id_fkey FOREIGN KEY (escalacao_id) REFERENCES public.escalacoes_antiga(id) ON DELETE CASCADE;


--
-- Name: escalacao_atletas_antiga escalacao_atletas_sumula_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.escalacao_atletas_antiga
    ADD CONSTRAINT escalacao_atletas_sumula_id_fkey FOREIGN KEY (sumula_id) REFERENCES public.sumula(id) ON DELETE CASCADE;


--
-- Name: escalacoes_antiga escalacoes_partida_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.escalacoes_antiga
    ADD CONSTRAINT escalacoes_partida_id_fkey FOREIGN KEY (partida_id) REFERENCES public.partidas(id) ON DELETE CASCADE;


--
-- Name: escalacoes_salvas escalacoes_salvas_perfil_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.escalacoes_salvas
    ADD CONSTRAINT escalacoes_salvas_perfil_id_fkey FOREIGN KEY (perfil_id) REFERENCES public.perfis(id) ON DELETE CASCADE;


--
-- Name: escalacoes_antiga escalacoes_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.escalacoes_antiga
    ADD CONSTRAINT escalacoes_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.perfis(id) ON DELETE CASCADE;


--
-- Name: historico_gols historico_gols_jogador_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.historico_gols
    ADD CONSTRAINT historico_gols_jogador_id_fkey FOREIGN KEY (jogador_id) REFERENCES public.historico_jogadores(id) ON DELETE CASCADE;


--
-- Name: historico_jogadores historico_jogadores_atleta_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.historico_jogadores
    ADD CONSTRAINT historico_jogadores_atleta_id_fkey FOREIGN KEY (atleta_id) REFERENCES public.atletas(id) ON DELETE SET NULL;


--
-- Name: ordem_chegada ordem_chegada_atleta_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ordem_chegada
    ADD CONSTRAINT ordem_chegada_atleta_id_fkey FOREIGN KEY (atleta_id) REFERENCES public.atletas(id) ON DELETE CASCADE;


--
-- Name: ordem_chegada ordem_chegada_partida_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ordem_chegada
    ADD CONSTRAINT ordem_chegada_partida_id_fkey FOREIGN KEY (partida_id) REFERENCES public.partidas(id) ON DELETE CASCADE;


--
-- Name: partidas partidas_criado_por_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.partidas
    ADD CONSTRAINT partidas_criado_por_fkey FOREIGN KEY (criado_por) REFERENCES public.perfis(id);


--
-- Name: partidas partidas_time_casa_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.partidas
    ADD CONSTRAINT partidas_time_casa_id_fkey FOREIGN KEY (time_casa_id) REFERENCES public.times_reais(id);


--
-- Name: partidas partidas_time_visitante_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.partidas
    ADD CONSTRAINT partidas_time_visitante_id_fkey FOREIGN KEY (time_visitante_id) REFERENCES public.times_reais(id);


--
-- Name: perfis perfis_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.perfis
    ADD CONSTRAINT perfis_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;


--
-- Name: sumula sumula_atleta_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.sumula
    ADD CONSTRAINT sumula_atleta_id_fkey FOREIGN KEY (atleta_id) REFERENCES public.atletas(id);


--
-- Name: sumula sumula_partida_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.sumula
    ADD CONSTRAINT sumula_partida_id_fkey FOREIGN KEY (partida_id) REFERENCES public.partidas(id) ON DELETE CASCADE;


--
-- Name: sumula sumula_time_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.sumula
    ADD CONSTRAINT sumula_time_id_fkey FOREIGN KEY (time_id) REFERENCES public.times_reais(id);


--
-- Name: temporada_jogo_atletas temporada_jogo_atletas_atleta_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.temporada_jogo_atletas
    ADD CONSTRAINT temporada_jogo_atletas_atleta_id_fkey FOREIGN KEY (atleta_id) REFERENCES public.atletas(id);


--
-- Name: temporada_jogo_atletas temporada_jogo_atletas_jogo_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.temporada_jogo_atletas
    ADD CONSTRAINT temporada_jogo_atletas_jogo_id_fkey FOREIGN KEY (jogo_id) REFERENCES public.temporada_jogos(id) ON DELETE CASCADE;


--
-- Name: temporada_totais temporada_totais_atleta_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.temporada_totais
    ADD CONSTRAINT temporada_totais_atleta_id_fkey FOREIGN KEY (atleta_id) REFERENCES public.atletas(id);


--
-- Name: torcida_rodadas torcida_rodadas_partida_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.torcida_rodadas
    ADD CONSTRAINT torcida_rodadas_partida_id_fkey FOREIGN KEY (partida_id) REFERENCES public.partidas(id) ON DELETE CASCADE;


--
-- Name: torcida_rodadas torcida_rodadas_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.torcida_rodadas
    ADD CONSTRAINT torcida_rodadas_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.perfis(id) ON DELETE CASCADE;


--
-- Name: atletas; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.atletas ENABLE ROW LEVEL SECURITY;

--
-- Name: atletas atletas_admin; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY atletas_admin ON public.atletas TO authenticated USING (public.eh_admin()) WITH CHECK (public.eh_admin());


--
-- Name: atletas atletas_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY atletas_leitura ON public.atletas FOR SELECT TO authenticated USING (true);


--
-- Name: escalacao_atletas_antiga; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.escalacao_atletas_antiga ENABLE ROW LEVEL SECURITY;

--
-- Name: escalacao_atletas_antiga escalacao_atletas_atualizar_propria; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY escalacao_atletas_atualizar_propria ON public.escalacao_atletas_antiga FOR UPDATE TO authenticated USING (public.dono_escalacao_aberta(escalacao_id)) WITH CHECK (public.dono_escalacao_aberta(escalacao_id));


--
-- Name: escalacao_atletas_antiga escalacao_atletas_excluir_propria; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY escalacao_atletas_excluir_propria ON public.escalacao_atletas_antiga FOR DELETE TO authenticated USING (public.dono_escalacao_aberta(escalacao_id));


--
-- Name: escalacao_atletas_antiga escalacao_atletas_inserir_propria; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY escalacao_atletas_inserir_propria ON public.escalacao_atletas_antiga FOR INSERT TO authenticated WITH CHECK (public.dono_escalacao_aberta(escalacao_id));


--
-- Name: escalacao_atletas_antiga escalacao_atletas_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY escalacao_atletas_leitura ON public.escalacao_atletas_antiga FOR SELECT TO authenticated USING (true);


--
-- Name: escalacoes_antiga; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.escalacoes_antiga ENABLE ROW LEVEL SECURITY;

--
-- Name: escalacoes_arquivo; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.escalacoes_arquivo ENABLE ROW LEVEL SECURITY;

--
-- Name: escalacoes_antiga escalacoes_excluir_propria; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY escalacoes_excluir_propria ON public.escalacoes_antiga FOR DELETE TO authenticated USING (((usuario_id = auth.uid()) AND public.mercado_esta_aberto(partida_id)));


--
-- Name: escalacoes_antiga escalacoes_inserir_propria; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY escalacoes_inserir_propria ON public.escalacoes_antiga FOR INSERT TO authenticated WITH CHECK (((usuario_id = auth.uid()) AND public.mercado_esta_aberto(partida_id)));


--
-- Name: escalacoes_antiga escalacoes_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY escalacoes_leitura ON public.escalacoes_antiga FOR SELECT TO authenticated USING (true);


--
-- Name: escalacoes_salvas; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.escalacoes_salvas ENABLE ROW LEVEL SECURITY;

--
-- Name: escalacoes_salvas escalacoes_salvas_ler_propria; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY escalacoes_salvas_ler_propria ON public.escalacoes_salvas FOR SELECT TO authenticated USING ((perfil_id = auth.uid()));


--
-- Name: historico_apelidos hist_ape_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY hist_ape_leitura ON public.historico_apelidos FOR SELECT TO authenticated USING (true);


--
-- Name: historico_gols hist_gol_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY hist_gol_leitura ON public.historico_gols FOR SELECT TO authenticated USING (true);


--
-- Name: historico_jogadores hist_jog_admin_escrita; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY hist_jog_admin_escrita ON public.historico_jogadores FOR UPDATE TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());


--
-- Name: historico_jogadores hist_jog_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY hist_jog_leitura ON public.historico_jogadores FOR SELECT TO authenticated USING (true);


--
-- Name: historico_apelidos; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.historico_apelidos ENABLE ROW LEVEL SECURITY;

--
-- Name: historico_gols; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.historico_gols ENABLE ROW LEVEL SECURITY;

--
-- Name: historico_gols_bkp2_20261009; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.historico_gols_bkp2_20261009 ENABLE ROW LEVEL SECURITY;

--
-- Name: historico_gols_bkp_20261009; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.historico_gols_bkp_20261009 ENABLE ROW LEVEL SECURITY;

--
-- Name: historico_jogadores; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.historico_jogadores ENABLE ROW LEVEL SECURITY;

--
-- Name: historico_jogadores_bkp_20261009; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.historico_jogadores_bkp_20261009 ENABLE ROW LEVEL SECURITY;

--
-- Name: mercado_config; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.mercado_config ENABLE ROW LEVEL SECURITY;

--
-- Name: ordem_chegada; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.ordem_chegada ENABLE ROW LEVEL SECURITY;

--
-- Name: ordem_chegada ordem_chegada_admin; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY ordem_chegada_admin ON public.ordem_chegada TO authenticated USING (public._sou_admin()) WITH CHECK (public._sou_admin());


--
-- Name: partidas; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.partidas ENABLE ROW LEVEL SECURITY;

--
-- Name: partidas partidas_admin; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY partidas_admin ON public.partidas TO authenticated USING (public.eh_admin()) WITH CHECK (public.eh_admin());


--
-- Name: partidas partidas_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY partidas_leitura ON public.partidas FOR SELECT TO authenticated USING (true);


--
-- Name: perfis; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.perfis ENABLE ROW LEVEL SECURITY;

--
-- Name: perfis perfis_atualizar_proprio; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY perfis_atualizar_proprio ON public.perfis FOR UPDATE TO authenticated USING ((id = auth.uid())) WITH CHECK ((id = auth.uid()));


--
-- Name: perfis perfis_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY perfis_leitura ON public.perfis FOR SELECT TO authenticated USING (true);


--
-- Name: regras_pontuacao_antiga regras_admin_update; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY regras_admin_update ON public.regras_pontuacao_antiga FOR UPDATE TO authenticated USING (public.eh_admin()) WITH CHECK (public.eh_admin());


--
-- Name: regras_pontuacao_antiga regras_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY regras_leitura ON public.regras_pontuacao_antiga FOR SELECT TO authenticated USING (true);


--
-- Name: regras_pontuacao_antiga; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.regras_pontuacao_antiga ENABLE ROW LEVEL SECURITY;

--
-- Name: sumula; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.sumula ENABLE ROW LEVEL SECURITY;

--
-- Name: sumula sumula_admin; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY sumula_admin ON public.sumula TO authenticated USING (public.eh_admin()) WITH CHECK (public.eh_admin());


--
-- Name: sumula_camisas; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.sumula_camisas ENABLE ROW LEVEL SECURITY;

--
-- Name: sumula sumula_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY sumula_leitura ON public.sumula FOR SELECT TO authenticated USING (true);


--
-- Name: temporada_config temp_cfg_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY temp_cfg_leitura ON public.temporada_config FOR SELECT TO authenticated USING (true);


--
-- Name: temporada_jogo_atletas temp_jogo_atl_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY temp_jogo_atl_leitura ON public.temporada_jogo_atletas FOR SELECT TO authenticated USING (true);


--
-- Name: temporada_jogos temp_jogos_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY temp_jogos_leitura ON public.temporada_jogos FOR SELECT TO authenticated USING (true);


--
-- Name: temporada_totais temp_tot_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY temp_tot_leitura ON public.temporada_totais FOR SELECT TO authenticated USING (true);


--
-- Name: temporada_config; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.temporada_config ENABLE ROW LEVEL SECURITY;

--
-- Name: temporada_jogo_atletas; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.temporada_jogo_atletas ENABLE ROW LEVEL SECURITY;

--
-- Name: temporada_jogos; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.temporada_jogos ENABLE ROW LEVEL SECURITY;

--
-- Name: temporada_totais; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.temporada_totais ENABLE ROW LEVEL SECURITY;

--
-- Name: times_reais; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.times_reais ENABLE ROW LEVEL SECURITY;

--
-- Name: times_reais times_reais_admin; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY times_reais_admin ON public.times_reais TO authenticated USING (public.eh_admin()) WITH CHECK (public.eh_admin());


--
-- Name: times_reais times_reais_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY times_reais_leitura ON public.times_reais FOR SELECT TO authenticated USING (true);


--
-- Name: torcida_liberados; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.torcida_liberados ENABLE ROW LEVEL SECURITY;

--
-- Name: torcida_rodadas; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.torcida_rodadas ENABLE ROW LEVEL SECURITY;

--
-- Name: torcida_rodadas torcida_rodadas_leitura; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY torcida_rodadas_leitura ON public.torcida_rodadas FOR SELECT TO authenticated USING (true);


--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: pg_database_owner
--

GRANT USAGE ON SCHEMA public TO postgres;
GRANT USAGE ON SCHEMA public TO anon;
GRANT USAGE ON SCHEMA public TO authenticated;
GRANT USAGE ON SCHEMA public TO service_role;


--
-- Name: FUNCTION _definir_status(p_partida uuid, p_status text); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public._definir_status(p_partida uuid, p_status text) TO anon;
GRANT ALL ON FUNCTION public._definir_status(p_partida uuid, p_status text) TO authenticated;
GRANT ALL ON FUNCTION public._definir_status(p_partida uuid, p_status text) TO service_role;


--
-- Name: FUNCTION _historico_garantir_jogador(p_atleta uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public._historico_garantir_jogador(p_atleta uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public._historico_garantir_jogador(p_atleta uuid) TO service_role;


--
-- Name: FUNCTION _historico_gatilho(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public._historico_gatilho() FROM PUBLIC;
GRANT ALL ON FUNCTION public._historico_gatilho() TO service_role;


--
-- Name: FUNCTION _historico_gatilho_atleta(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public._historico_gatilho_atleta() FROM PUBLIC;
GRANT ALL ON FUNCTION public._historico_gatilho_atleta() TO service_role;


--
-- Name: FUNCTION _historico_recalcular(p_ano integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public._historico_recalcular(p_ano integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public._historico_recalcular(p_ano integer) TO service_role;


--
-- Name: TABLE atletas; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.atletas TO authenticated;
GRANT ALL ON TABLE public.atletas TO service_role;


--
-- Name: FUNCTION _posicoes_atleta(a public.atletas); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public._posicoes_atleta(a public.atletas) TO anon;
GRANT ALL ON FUNCTION public._posicoes_atleta(a public.atletas) TO authenticated;
GRANT ALL ON FUNCTION public._posicoes_atleta(a public.atletas) TO service_role;


--
-- Name: FUNCTION _recalcular_placar(p_partida uuid); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public._recalcular_placar(p_partida uuid) TO anon;
GRANT ALL ON FUNCTION public._recalcular_placar(p_partida uuid) TO authenticated;
GRANT ALL ON FUNCTION public._recalcular_placar(p_partida uuid) TO service_role;


--
-- Name: FUNCTION _sou_admin(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public._sou_admin() FROM PUBLIC;
GRANT ALL ON FUNCTION public._sou_admin() TO authenticated;
GRANT ALL ON FUNCTION public._sou_admin() TO service_role;


--
-- Name: FUNCTION _time_real(p_nome text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public._time_real(p_nome text) FROM PUBLIC;
GRANT ALL ON FUNCTION public._time_real(p_nome text) TO authenticated;
GRANT ALL ON FUNCTION public._time_real(p_nome text) TO service_role;


--
-- Name: FUNCTION _tipo_coluna(p_tabela regclass, p_coluna text); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public._tipo_coluna(p_tabela regclass, p_coluna text) TO anon;
GRANT ALL ON FUNCTION public._tipo_coluna(p_tabela regclass, p_coluna text) TO authenticated;
GRANT ALL ON FUNCTION public._tipo_coluna(p_tabela regclass, p_coluna text) TO service_role;


--
-- Name: FUNCTION admin_atletas(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.admin_atletas() FROM PUBLIC;
GRANT ALL ON FUNCTION public.admin_atletas() TO authenticated;
GRANT ALL ON FUNCTION public.admin_atletas() TO service_role;


--
-- Name: FUNCTION admin_atletas_todos(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.admin_atletas_todos() FROM PUBLIC;
GRANT ALL ON FUNCTION public.admin_atletas_todos() TO anon;
GRANT ALL ON FUNCTION public.admin_atletas_todos() TO authenticated;
GRANT ALL ON FUNCTION public.admin_atletas_todos() TO service_role;


--
-- Name: FUNCTION admin_historico(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.admin_historico() FROM PUBLIC;
GRANT ALL ON FUNCTION public.admin_historico() TO anon;
GRANT ALL ON FUNCTION public.admin_historico() TO authenticated;
GRANT ALL ON FUNCTION public.admin_historico() TO service_role;


--
-- Name: FUNCTION admin_partidas(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.admin_partidas() FROM PUBLIC;
GRANT ALL ON FUNCTION public.admin_partidas() TO authenticated;
GRANT ALL ON FUNCTION public.admin_partidas() TO service_role;


--
-- Name: FUNCTION admin_partidas_totais(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.admin_partidas_totais() FROM PUBLIC;
GRANT ALL ON FUNCTION public.admin_partidas_totais() TO anon;
GRANT ALL ON FUNCTION public.admin_partidas_totais() TO authenticated;
GRANT ALL ON FUNCTION public.admin_partidas_totais() TO service_role;


--
-- Name: FUNCTION criar_partida(p_data_hora timestamp with time zone, p_numero_rodada integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.criar_partida(p_data_hora timestamp with time zone, p_numero_rodada integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.criar_partida(p_data_hora timestamp with time zone, p_numero_rodada integer) TO authenticated;
GRANT ALL ON FUNCTION public.criar_partida(p_data_hora timestamp with time zone, p_numero_rodada integer) TO service_role;


--
-- Name: FUNCTION criar_perfil_novo_usuario(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.criar_perfil_novo_usuario() FROM PUBLIC;
GRANT ALL ON FUNCTION public.criar_perfil_novo_usuario() TO service_role;


--
-- Name: FUNCTION definir_atleta_ativo(p_atleta uuid, p_ativo boolean); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.definir_atleta_ativo(p_atleta uuid, p_ativo boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.definir_atleta_ativo(p_atleta uuid, p_ativo boolean) TO anon;
GRANT ALL ON FUNCTION public.definir_atleta_ativo(p_atleta uuid, p_ativo boolean) TO authenticated;
GRANT ALL ON FUNCTION public.definir_atleta_ativo(p_atleta uuid, p_ativo boolean) TO service_role;


--
-- Name: FUNCTION definir_mercado(p_aberto boolean); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.definir_mercado(p_aberto boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.definir_mercado(p_aberto boolean) TO authenticated;
GRANT ALL ON FUNCTION public.definir_mercado(p_aberto boolean) TO service_role;


--
-- Name: FUNCTION definir_ordem_chegada(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.definir_ordem_chegada() FROM PUBLIC;
GRANT ALL ON FUNCTION public.definir_ordem_chegada() TO service_role;


--
-- Name: FUNCTION definir_time_tecnico(p_atleta uuid, p_time text); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.definir_time_tecnico(p_atleta uuid, p_time text) TO anon;
GRANT ALL ON FUNCTION public.definir_time_tecnico(p_atleta uuid, p_time text) TO authenticated;
GRANT ALL ON FUNCTION public.definir_time_tecnico(p_atleta uuid, p_time text) TO service_role;


--
-- Name: FUNCTION dono_escalacao_aberta(p_escalacao_id uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.dono_escalacao_aberta(p_escalacao_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.dono_escalacao_aberta(p_escalacao_id uuid) TO service_role;
GRANT ALL ON FUNCTION public.dono_escalacao_aberta(p_escalacao_id uuid) TO authenticated;


--
-- Name: FUNCTION editar_atleta(p_atleta uuid, p_nome text, p_posicoes text[], p_foto_url text, p_remover_foto boolean); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.editar_atleta(p_atleta uuid, p_nome text, p_posicoes text[], p_foto_url text, p_remover_foto boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.editar_atleta(p_atleta uuid, p_nome text, p_posicoes text[], p_foto_url text, p_remover_foto boolean) TO anon;
GRANT ALL ON FUNCTION public.editar_atleta(p_atleta uuid, p_nome text, p_posicoes text[], p_foto_url text, p_remover_foto boolean) TO authenticated;
GRANT ALL ON FUNCTION public.editar_atleta(p_atleta uuid, p_nome text, p_posicoes text[], p_foto_url text, p_remover_foto boolean) TO service_role;


--
-- Name: FUNCTION eh_admin(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.eh_admin() FROM PUBLIC;
GRANT ALL ON FUNCTION public.eh_admin() TO service_role;
GRANT ALL ON FUNCTION public.eh_admin() TO authenticated;


--
-- Name: FUNCTION escalacao_do_usuario(p_usuario uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.escalacao_do_usuario(p_usuario uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.escalacao_do_usuario(p_usuario uuid) TO anon;
GRANT ALL ON FUNCTION public.escalacao_do_usuario(p_usuario uuid) TO authenticated;
GRANT ALL ON FUNCTION public.escalacao_do_usuario(p_usuario uuid) TO service_role;


--
-- Name: FUNCTION escudo_valido(e jsonb); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.escudo_valido(e jsonb) TO anon;
GRANT ALL ON FUNCTION public.escudo_valido(e jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.escudo_valido(e jsonb) TO service_role;


--
-- Name: FUNCTION extrato_atleta(p_atleta uuid); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.extrato_atleta(p_atleta uuid) TO anon;
GRANT ALL ON FUNCTION public.extrato_atleta(p_atleta uuid) TO authenticated;
GRANT ALL ON FUNCTION public.extrato_atleta(p_atleta uuid) TO service_role;


--
-- Name: FUNCTION fechar_mercado_ao_iniciar(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fechar_mercado_ao_iniciar() FROM PUBLIC;
GRANT ALL ON FUNCTION public.fechar_mercado_ao_iniciar() TO service_role;


--
-- Name: FUNCTION finalizar_partida(p_partida uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.finalizar_partida(p_partida uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.finalizar_partida(p_partida uuid) TO anon;
GRANT ALL ON FUNCTION public.finalizar_partida(p_partida uuid) TO authenticated;
GRANT ALL ON FUNCTION public.finalizar_partida(p_partida uuid) TO service_role;


--
-- Name: FUNCTION historico_comparar_temporada(p_ano integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.historico_comparar_temporada(p_ano integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.historico_comparar_temporada(p_ano integer) TO anon;
GRANT ALL ON FUNCTION public.historico_comparar_temporada(p_ano integer) TO authenticated;
GRANT ALL ON FUNCTION public.historico_comparar_temporada(p_ano integer) TO service_role;


--
-- Name: FUNCTION historico_definir_joga_pelada(p_id bigint, p_joga boolean); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.historico_definir_joga_pelada(p_id bigint, p_joga boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.historico_definir_joga_pelada(p_id bigint, p_joga boolean) TO authenticated;
GRANT ALL ON FUNCTION public.historico_definir_joga_pelada(p_id bigint, p_joga boolean) TO service_role;


--
-- Name: FUNCTION historico_excluir_jogador(p_id bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.historico_excluir_jogador(p_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.historico_excluir_jogador(p_id bigint) TO anon;
GRANT ALL ON FUNCTION public.historico_excluir_jogador(p_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.historico_excluir_jogador(p_id bigint) TO service_role;


--
-- Name: FUNCTION historico_juntar(p_origem bigint, p_destino bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.historico_juntar(p_origem bigint, p_destino bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.historico_juntar(p_origem bigint, p_destino bigint) TO anon;
GRANT ALL ON FUNCTION public.historico_juntar(p_origem bigint, p_destino bigint) TO authenticated;
GRANT ALL ON FUNCTION public.historico_juntar(p_origem bigint, p_destino bigint) TO service_role;


--
-- Name: FUNCTION historico_normaliza(t text); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.historico_normaliza(t text) TO anon;
GRANT ALL ON FUNCTION public.historico_normaliza(t text) TO authenticated;
GRANT ALL ON FUNCTION public.historico_normaliza(t text) TO service_role;


--
-- Name: FUNCTION historico_pelada_listar(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.historico_pelada_listar() FROM PUBLIC;
GRANT ALL ON FUNCTION public.historico_pelada_listar() TO authenticated;
GRANT ALL ON FUNCTION public.historico_pelada_listar() TO service_role;


--
-- Name: FUNCTION historico_recruzar(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.historico_recruzar() FROM PUBLIC;
GRANT ALL ON FUNCTION public.historico_recruzar() TO anon;
GRANT ALL ON FUNCTION public.historico_recruzar() TO authenticated;
GRANT ALL ON FUNCTION public.historico_recruzar() TO service_role;


--
-- Name: FUNCTION historico_salvar_jogador(p_id bigint, p_nome text, p_atleta_id uuid, p_ativo boolean, p_gols jsonb); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.historico_salvar_jogador(p_id bigint, p_nome text, p_atleta_id uuid, p_ativo boolean, p_gols jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.historico_salvar_jogador(p_id bigint, p_nome text, p_atleta_id uuid, p_ativo boolean, p_gols jsonb) TO anon;
GRANT ALL ON FUNCTION public.historico_salvar_jogador(p_id bigint, p_nome text, p_atleta_id uuid, p_ativo boolean, p_gols jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.historico_salvar_jogador(p_id bigint, p_nome text, p_atleta_id uuid, p_ativo boolean, p_gols jsonb) TO service_role;


--
-- Name: FUNCTION historico_sincronizar_temporada(p_ano integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.historico_sincronizar_temporada(p_ano integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.historico_sincronizar_temporada(p_ano integer) TO anon;
GRANT ALL ON FUNCTION public.historico_sincronizar_temporada(p_ano integer) TO authenticated;
GRANT ALL ON FUNCTION public.historico_sincronizar_temporada(p_ano integer) TO service_role;


--
-- Name: FUNCTION iniciar_nova_rodada(p_partida uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.iniciar_nova_rodada(p_partida uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.iniciar_nova_rodada(p_partida uuid) TO authenticated;
GRANT ALL ON FUNCTION public.iniciar_nova_rodada(p_partida uuid) TO service_role;


--
-- Name: FUNCTION is_admin(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.is_admin() FROM PUBLIC;
GRANT ALL ON FUNCTION public.is_admin() TO anon;
GRANT ALL ON FUNCTION public.is_admin() TO authenticated;
GRANT ALL ON FUNCTION public.is_admin() TO service_role;


--
-- Name: FUNCTION limitar_atletas_escalacao(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.limitar_atletas_escalacao() FROM PUBLIC;
GRANT ALL ON FUNCTION public.limitar_atletas_escalacao() TO service_role;


--
-- Name: FUNCTION mercado_atletas(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.mercado_atletas() FROM PUBLIC;
GRANT ALL ON FUNCTION public.mercado_atletas() TO authenticated;
GRANT ALL ON FUNCTION public.mercado_atletas() TO service_role;


--
-- Name: FUNCTION mercado_esta_aberto(p_partida_id uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.mercado_esta_aberto(p_partida_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.mercado_esta_aberto(p_partida_id uuid) TO service_role;
GRANT ALL ON FUNCTION public.mercado_esta_aberto(p_partida_id uuid) TO authenticated;


--
-- Name: FUNCTION mercado_status(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.mercado_status() FROM PUBLIC;
GRANT ALL ON FUNCTION public.mercado_status() TO authenticated;
GRANT ALL ON FUNCTION public.mercado_status() TO service_role;


--
-- Name: FUNCTION meus_cards(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.meus_cards() FROM PUBLIC;
GRANT ALL ON FUNCTION public.meus_cards() TO anon;
GRANT ALL ON FUNCTION public.meus_cards() TO authenticated;
GRANT ALL ON FUNCTION public.meus_cards() TO service_role;


--
-- Name: FUNCTION minha_torcida(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.minha_torcida() FROM PUBLIC;
GRANT ALL ON FUNCTION public.minha_torcida() TO anon;
GRANT ALL ON FUNCTION public.minha_torcida() TO authenticated;
GRANT ALL ON FUNCTION public.minha_torcida() TO service_role;


--
-- Name: FUNCTION minha_ultima_escalacao(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.minha_ultima_escalacao() FROM PUBLIC;
GRANT ALL ON FUNCTION public.minha_ultima_escalacao() TO authenticated;
GRANT ALL ON FUNCTION public.minha_ultima_escalacao() TO service_role;


--
-- Name: FUNCTION obter_camisas(p_partida uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.obter_camisas(p_partida uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.obter_camisas(p_partida uuid) TO authenticated;
GRANT ALL ON FUNCTION public.obter_camisas(p_partida uuid) TO service_role;


--
-- Name: FUNCTION obter_chegada(p_partida uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.obter_chegada(p_partida uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.obter_chegada(p_partida uuid) TO anon;
GRANT ALL ON FUNCTION public.obter_chegada(p_partida uuid) TO authenticated;
GRANT ALL ON FUNCTION public.obter_chegada(p_partida uuid) TO service_role;


--
-- Name: FUNCTION obter_sumula(p_partida uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.obter_sumula(p_partida uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.obter_sumula(p_partida uuid) TO authenticated;
GRANT ALL ON FUNCTION public.obter_sumula(p_partida uuid) TO service_role;


--
-- Name: FUNCTION personalizacao_do_usuario(p_usuario uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.personalizacao_do_usuario(p_usuario uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.personalizacao_do_usuario(p_usuario uuid) TO anon;
GRANT ALL ON FUNCTION public.personalizacao_do_usuario(p_usuario uuid) TO authenticated;
GRANT ALL ON FUNCTION public.personalizacao_do_usuario(p_usuario uuid) TO service_role;


--
-- Name: FUNCTION pontos_tecnico(p_partida uuid, p_tecnico uuid); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.pontos_tecnico(p_partida uuid, p_tecnico uuid) TO anon;
GRANT ALL ON FUNCTION public.pontos_tecnico(p_partida uuid, p_tecnico uuid) TO authenticated;
GRANT ALL ON FUNCTION public.pontos_tecnico(p_partida uuid, p_tecnico uuid) TO service_role;


--
-- Name: FUNCTION pontuacao_atleta(p_goleiro boolean, p_gols_pro integer, p_gols_contra integer, p_gols_feitos integer, p_amarelos integer, p_azuis integer, p_vermelhos integer); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.pontuacao_atleta(p_goleiro boolean, p_gols_pro integer, p_gols_contra integer, p_gols_feitos integer, p_amarelos integer, p_azuis integer, p_vermelhos integer) TO anon;
GRANT ALL ON FUNCTION public.pontuacao_atleta(p_goleiro boolean, p_gols_pro integer, p_gols_contra integer, p_gols_feitos integer, p_amarelos integer, p_azuis integer, p_vermelhos integer) TO authenticated;
GRANT ALL ON FUNCTION public.pontuacao_atleta(p_goleiro boolean, p_gols_pro integer, p_gols_contra integer, p_gols_feitos integer, p_amarelos integer, p_azuis integer, p_vermelhos integer) TO service_role;


--
-- Name: FUNCTION pontuacao_linhas(p_goleiro boolean, p_gols_time integer, p_gols_sofridos integer, p_gols integer, p_assistencias integer, p_chutes_gol integer, p_defesas integer, p_amarelos integer, p_azuis integer, p_vermelhos integer, p_penaltis_cometidos integer, p_penaltis_perdidos integer, p_gols_contra integer); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.pontuacao_linhas(p_goleiro boolean, p_gols_time integer, p_gols_sofridos integer, p_gols integer, p_assistencias integer, p_chutes_gol integer, p_defesas integer, p_amarelos integer, p_azuis integer, p_vermelhos integer, p_penaltis_cometidos integer, p_penaltis_perdidos integer, p_gols_contra integer) TO anon;
GRANT ALL ON FUNCTION public.pontuacao_linhas(p_goleiro boolean, p_gols_time integer, p_gols_sofridos integer, p_gols integer, p_assistencias integer, p_chutes_gol integer, p_defesas integer, p_amarelos integer, p_azuis integer, p_vermelhos integer, p_penaltis_cometidos integer, p_penaltis_perdidos integer, p_gols_contra integer) TO authenticated;
GRANT ALL ON FUNCTION public.pontuacao_linhas(p_goleiro boolean, p_gols_time integer, p_gols_sofridos integer, p_gols integer, p_assistencias integer, p_chutes_gol integer, p_defesas integer, p_amarelos integer, p_azuis integer, p_vermelhos integer, p_penaltis_cometidos integer, p_penaltis_perdidos integer, p_gols_contra integer) TO service_role;


--
-- Name: FUNCTION pontuacao_linhas(p_goleiro boolean, p_gols_time integer, p_gols_sofridos integer, p_gols integer, p_assistencias integer, p_chutes_gol integer, p_defesas integer, p_amarelos integer, p_azuis integer, p_vermelhos integer, p_penaltis_cometidos integer, p_penaltis_perdidos integer, p_gols_contra integer, p_passes_certos integer, p_faltas_cometidas integer, p_desarmes integer); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.pontuacao_linhas(p_goleiro boolean, p_gols_time integer, p_gols_sofridos integer, p_gols integer, p_assistencias integer, p_chutes_gol integer, p_defesas integer, p_amarelos integer, p_azuis integer, p_vermelhos integer, p_penaltis_cometidos integer, p_penaltis_perdidos integer, p_gols_contra integer, p_passes_certos integer, p_faltas_cometidas integer, p_desarmes integer) TO anon;
GRANT ALL ON FUNCTION public.pontuacao_linhas(p_goleiro boolean, p_gols_time integer, p_gols_sofridos integer, p_gols integer, p_assistencias integer, p_chutes_gol integer, p_defesas integer, p_amarelos integer, p_azuis integer, p_vermelhos integer, p_penaltis_cometidos integer, p_penaltis_perdidos integer, p_gols_contra integer, p_passes_certos integer, p_faltas_cometidas integer, p_desarmes integer) TO authenticated;
GRANT ALL ON FUNCTION public.pontuacao_linhas(p_goleiro boolean, p_gols_time integer, p_gols_sofridos integer, p_gols integer, p_assistencias integer, p_chutes_gol integer, p_defesas integer, p_amarelos integer, p_azuis integer, p_vermelhos integer, p_penaltis_cometidos integer, p_penaltis_perdidos integer, p_gols_contra integer, p_passes_certos integer, p_faltas_cometidas integer, p_desarmes integer) TO service_role;


--
-- Name: FUNCTION pontuacao_ultima_rodada(); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.pontuacao_ultima_rodada() TO anon;
GRANT ALL ON FUNCTION public.pontuacao_ultima_rodada() TO authenticated;
GRANT ALL ON FUNCTION public.pontuacao_ultima_rodada() TO service_role;


--
-- Name: FUNCTION preco_base_posicao(p text); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.preco_base_posicao(p text) TO anon;
GRANT ALL ON FUNCTION public.preco_base_posicao(p text) TO authenticated;
GRANT ALL ON FUNCTION public.preco_base_posicao(p text) TO service_role;


--
-- Name: FUNCTION ranking_clubes(p_rodada integer); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.ranking_clubes(p_rodada integer) TO anon;
GRANT ALL ON FUNCTION public.ranking_clubes(p_rodada integer) TO authenticated;
GRANT ALL ON FUNCTION public.ranking_clubes(p_rodada integer) TO service_role;


--
-- Name: FUNCTION ranking_rodadas(); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.ranking_rodadas() TO anon;
GRANT ALL ON FUNCTION public.ranking_rodadas() TO authenticated;
GRANT ALL ON FUNCTION public.ranking_rodadas() TO service_role;


--
-- Name: FUNCTION reabrir_partida(p_partida uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.reabrir_partida(p_partida uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.reabrir_partida(p_partida uuid) TO anon;
GRANT ALL ON FUNCTION public.reabrir_partida(p_partida uuid) TO authenticated;
GRANT ALL ON FUNCTION public.reabrir_partida(p_partida uuid) TO service_role;


--
-- Name: FUNCTION recalcular_placar_pelada(p_partida uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.recalcular_placar_pelada(p_partida uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.recalcular_placar_pelada(p_partida uuid) TO service_role;


--
-- Name: FUNCTION registrar_atleta(p_nome text, p_posicoes jsonb, p_foto_url text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.registrar_atleta(p_nome text, p_posicoes jsonb, p_foto_url text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.registrar_atleta(p_nome text, p_posicoes jsonb, p_foto_url text) TO authenticated;
GRANT ALL ON FUNCTION public.registrar_atleta(p_nome text, p_posicoes jsonb, p_foto_url text) TO service_role;


--
-- Name: FUNCTION rls_auto_enable(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.rls_auto_enable() FROM PUBLIC;
GRANT ALL ON FUNCTION public.rls_auto_enable() TO service_role;


--
-- Name: FUNCTION salvar_camisas(p_partida uuid, p_itens jsonb); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.salvar_camisas(p_partida uuid, p_itens jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.salvar_camisas(p_partida uuid, p_itens jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.salvar_camisas(p_partida uuid, p_itens jsonb) TO service_role;


--
-- Name: FUNCTION salvar_cards(p_dados jsonb); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.salvar_cards(p_dados jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.salvar_cards(p_dados jsonb) TO anon;
GRANT ALL ON FUNCTION public.salvar_cards(p_dados jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.salvar_cards(p_dados jsonb) TO service_role;


--
-- Name: FUNCTION salvar_chegada(p_partida uuid, p_itens jsonb); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.salvar_chegada(p_partida uuid, p_itens jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.salvar_chegada(p_partida uuid, p_itens jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.salvar_chegada(p_partida uuid, p_itens jsonb) TO service_role;


--
-- Name: FUNCTION salvar_clube(p_dados jsonb); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.salvar_clube(p_dados jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.salvar_clube(p_dados jsonb) TO anon;
GRANT ALL ON FUNCTION public.salvar_clube(p_dados jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.salvar_clube(p_dados jsonb) TO service_role;


--
-- Name: FUNCTION salvar_escalacao(p_dados jsonb); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.salvar_escalacao(p_dados jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.salvar_escalacao(p_dados jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.salvar_escalacao(p_dados jsonb) TO service_role;


--
-- Name: FUNCTION salvar_escudo(p_escudo jsonb); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.salvar_escudo(p_escudo jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.salvar_escudo(p_escudo jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.salvar_escudo(p_escudo jsonb) TO service_role;


--
-- Name: FUNCTION salvar_escudo_cores(p_cores jsonb); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.salvar_escudo_cores(p_cores jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.salvar_escudo_cores(p_cores jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.salvar_escudo_cores(p_cores jsonb) TO service_role;


--
-- Name: FUNCTION salvar_nome_time(p_nome text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.salvar_nome_time(p_nome text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.salvar_nome_time(p_nome text) TO authenticated;
GRANT ALL ON FUNCTION public.salvar_nome_time(p_nome text) TO service_role;


--
-- Name: FUNCTION salvar_sumula(p_partida uuid, p_linhas jsonb, p_status text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.salvar_sumula(p_partida uuid, p_linhas jsonb, p_status text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.salvar_sumula(p_partida uuid, p_linhas jsonb, p_status text) TO authenticated;
GRANT ALL ON FUNCTION public.salvar_sumula(p_partida uuid, p_linhas jsonb, p_status text) TO service_role;


--
-- Name: FUNCTION sincronizar_torcida_todos(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.sincronizar_torcida_todos() FROM PUBLIC;
GRANT ALL ON FUNCTION public.sincronizar_torcida_todos() TO anon;
GRANT ALL ON FUNCTION public.sincronizar_torcida_todos() TO authenticated;
GRANT ALL ON FUNCTION public.sincronizar_torcida_todos() TO service_role;


--
-- Name: FUNCTION tecnicos_times(); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.tecnicos_times() TO anon;
GRANT ALL ON FUNCTION public.tecnicos_times() TO authenticated;
GRANT ALL ON FUNCTION public.tecnicos_times() TO service_role;


--
-- Name: FUNCTION temporada_assistencias(p_ano integer); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.temporada_assistencias(p_ano integer) TO anon;
GRANT ALL ON FUNCTION public.temporada_assistencias(p_ano integer) TO authenticated;
GRANT ALL ON FUNCTION public.temporada_assistencias(p_ano integer) TO service_role;


--
-- Name: FUNCTION temporada_criar_atleta(p_nome text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.temporada_criar_atleta(p_nome text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.temporada_criar_atleta(p_nome text) TO anon;
GRANT ALL ON FUNCTION public.temporada_criar_atleta(p_nome text) TO authenticated;
GRANT ALL ON FUNCTION public.temporada_criar_atleta(p_nome text) TO service_role;


--
-- Name: FUNCTION temporada_excluir_jogo(p_id bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.temporada_excluir_jogo(p_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.temporada_excluir_jogo(p_id bigint) TO anon;
GRANT ALL ON FUNCTION public.temporada_excluir_jogo(p_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.temporada_excluir_jogo(p_id bigint) TO service_role;


--
-- Name: FUNCTION temporada_jogos(p_ano integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.temporada_jogos(p_ano integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.temporada_jogos(p_ano integer) TO anon;
GRANT ALL ON FUNCTION public.temporada_jogos(p_ano integer) TO authenticated;
GRANT ALL ON FUNCTION public.temporada_jogos(p_ano integer) TO service_role;


--
-- Name: FUNCTION temporada_resumo(p_ano integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.temporada_resumo(p_ano integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.temporada_resumo(p_ano integer) TO anon;
GRANT ALL ON FUNCTION public.temporada_resumo(p_ano integer) TO authenticated;
GRANT ALL ON FUNCTION public.temporada_resumo(p_ano integer) TO service_role;


--
-- Name: FUNCTION temporada_salvar_assistencias_jogo(p_jogo bigint, p_linhas jsonb); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.temporada_salvar_assistencias_jogo(p_jogo bigint, p_linhas jsonb) TO anon;
GRANT ALL ON FUNCTION public.temporada_salvar_assistencias_jogo(p_jogo bigint, p_linhas jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.temporada_salvar_assistencias_jogo(p_jogo bigint, p_linhas jsonb) TO service_role;


--
-- Name: FUNCTION temporada_salvar_gols_contra_jogo(p_jogo bigint, p_linhas jsonb); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.temporada_salvar_gols_contra_jogo(p_jogo bigint, p_linhas jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.temporada_salvar_gols_contra_jogo(p_jogo bigint, p_linhas jsonb) TO anon;
GRANT ALL ON FUNCTION public.temporada_salvar_gols_contra_jogo(p_jogo bigint, p_linhas jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.temporada_salvar_gols_contra_jogo(p_jogo bigint, p_linhas jsonb) TO service_role;


--
-- Name: FUNCTION temporada_salvar_jogo(p_id bigint, p_data date, p_obs text, p_jogadores jsonb); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.temporada_salvar_jogo(p_id bigint, p_data date, p_obs text, p_jogadores jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.temporada_salvar_jogo(p_id bigint, p_data date, p_obs text, p_jogadores jsonb) TO anon;
GRANT ALL ON FUNCTION public.temporada_salvar_jogo(p_id bigint, p_data date, p_obs text, p_jogadores jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.temporada_salvar_jogo(p_id bigint, p_data date, p_obs text, p_jogadores jsonb) TO service_role;


--
-- Name: FUNCTION temporada_salvar_totais(p_ano integer, p_jogos integer, p_linhas jsonb); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.temporada_salvar_totais(p_ano integer, p_jogos integer, p_linhas jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.temporada_salvar_totais(p_ano integer, p_jogos integer, p_linhas jsonb) TO anon;
GRANT ALL ON FUNCTION public.temporada_salvar_totais(p_ano integer, p_jogos integer, p_linhas jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.temporada_salvar_totais(p_ano integer, p_jogos integer, p_linhas jsonb) TO service_role;


--
-- Name: FUNCTION torcida_atual(p_usuario uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.torcida_atual(p_usuario uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.torcida_atual(p_usuario uuid) TO anon;
GRANT ALL ON FUNCTION public.torcida_atual(p_usuario uuid) TO authenticated;
GRANT ALL ON FUNCTION public.torcida_atual(p_usuario uuid) TO service_role;


--
-- Name: FUNCTION torcida_efetiva(p_uid uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.torcida_efetiva(p_uid uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.torcida_efetiva(p_uid uuid) TO authenticated;
GRANT ALL ON FUNCTION public.torcida_efetiva(p_uid uuid) TO service_role;


--
-- Name: FUNCTION torcida_sincronizar(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.torcida_sincronizar() FROM PUBLIC;
GRANT ALL ON FUNCTION public.torcida_sincronizar() TO anon;
GRANT ALL ON FUNCTION public.torcida_sincronizar() TO authenticated;
GRANT ALL ON FUNCTION public.torcida_sincronizar() TO service_role;


--
-- Name: FUNCTION torcida_sincronizar_todos(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.torcida_sincronizar_todos() FROM PUBLIC;
GRANT ALL ON FUNCTION public.torcida_sincronizar_todos() TO authenticated;
GRANT ALL ON FUNCTION public.torcida_sincronizar_todos() TO service_role;


--
-- Name: FUNCTION torcida_sincronizar_usuario(p_uid uuid); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.torcida_sincronizar_usuario(p_uid uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.torcida_sincronizar_usuario(p_uid uuid) TO service_role;


--
-- Name: FUNCTION trg_partida_finalizada_sincroniza(); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.trg_partida_finalizada_sincroniza() TO anon;
GRANT ALL ON FUNCTION public.trg_partida_finalizada_sincroniza() TO authenticated;
GRANT ALL ON FUNCTION public.trg_partida_finalizada_sincroniza() TO service_role;


--
-- Name: FUNCTION validar_atleta_mesma_partida(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.validar_atleta_mesma_partida() FROM PUBLIC;
GRANT ALL ON FUNCTION public.validar_atleta_mesma_partida() TO service_role;


--
-- Name: FUNCTION validar_escudo(e jsonb); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.validar_escudo(e jsonb) TO anon;
GRANT ALL ON FUNCTION public.validar_escudo(e jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.validar_escudo(e jsonb) TO service_role;


--
-- Name: FUNCTION validar_time_da_partida(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.validar_time_da_partida() FROM PUBLIC;
GRANT ALL ON FUNCTION public.validar_time_da_partida() TO service_role;


--
-- Name: TABLE escalacao_atletas_antiga; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.escalacao_atletas_antiga TO authenticated;
GRANT ALL ON TABLE public.escalacao_atletas_antiga TO service_role;


--
-- Name: TABLE escalacoes_antiga; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.escalacoes_antiga TO authenticated;
GRANT ALL ON TABLE public.escalacoes_antiga TO service_role;


--
-- Name: TABLE escalacoes_arquivo; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.escalacoes_arquivo TO authenticated;
GRANT ALL ON TABLE public.escalacoes_arquivo TO service_role;


--
-- Name: SEQUENCE escalacoes_arquivo_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.escalacoes_arquivo_id_seq TO anon;
GRANT ALL ON SEQUENCE public.escalacoes_arquivo_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.escalacoes_arquivo_id_seq TO service_role;


--
-- Name: TABLE escalacoes_salvas; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.escalacoes_salvas TO authenticated;
GRANT ALL ON TABLE public.escalacoes_salvas TO service_role;


--
-- Name: TABLE historico_apelidos; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.historico_apelidos TO authenticated;
GRANT ALL ON TABLE public.historico_apelidos TO service_role;


--
-- Name: TABLE historico_artilheiros; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.historico_artilheiros TO authenticated;
GRANT ALL ON TABLE public.historico_artilheiros TO service_role;


--
-- Name: TABLE historico_gols; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.historico_gols TO authenticated;
GRANT ALL ON TABLE public.historico_gols TO service_role;


--
-- Name: TABLE historico_gols_bkp2_20261009; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.historico_gols_bkp2_20261009 TO authenticated;
GRANT ALL ON TABLE public.historico_gols_bkp2_20261009 TO service_role;


--
-- Name: TABLE historico_gols_bkp_20261009; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.historico_gols_bkp_20261009 TO authenticated;
GRANT ALL ON TABLE public.historico_gols_bkp_20261009 TO service_role;


--
-- Name: TABLE historico_jogadores; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.historico_jogadores TO authenticated;
GRANT ALL ON TABLE public.historico_jogadores TO service_role;


--
-- Name: TABLE partidas; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.partidas TO authenticated;
GRANT ALL ON TABLE public.partidas TO service_role;


--
-- Name: TABLE temporada_jogos; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.temporada_jogos TO authenticated;
GRANT ALL ON TABLE public.temporada_jogos TO service_role;


--
-- Name: TABLE temporada_totais; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.temporada_totais TO authenticated;
GRANT ALL ON TABLE public.temporada_totais TO service_role;


--
-- Name: TABLE historico_gols_total; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.historico_gols_total TO authenticated;
GRANT ALL ON TABLE public.historico_gols_total TO service_role;


--
-- Name: TABLE historico_jogadores_bkp_20261009; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.historico_jogadores_bkp_20261009 TO authenticated;
GRANT ALL ON TABLE public.historico_jogadores_bkp_20261009 TO service_role;


--
-- Name: SEQUENCE historico_jogadores_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.historico_jogadores_id_seq TO anon;
GRANT ALL ON SEQUENCE public.historico_jogadores_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.historico_jogadores_id_seq TO service_role;


--
-- Name: TABLE mercado_config; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.mercado_config TO authenticated;
GRANT ALL ON TABLE public.mercado_config TO service_role;


--
-- Name: TABLE ordem_chegada; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.ordem_chegada TO authenticated;
GRANT ALL ON TABLE public.ordem_chegada TO service_role;


--
-- Name: TABLE perfis; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.perfis TO authenticated;
GRANT ALL ON TABLE public.perfis TO service_role;


--
-- Name: COLUMN perfis.nome_time; Type: ACL; Schema: public; Owner: postgres
--

GRANT UPDATE(nome_time) ON TABLE public.perfis TO authenticated;


--
-- Name: TABLE sumula; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.sumula TO authenticated;
GRANT ALL ON TABLE public.sumula TO service_role;


--
-- Name: TABLE pontos_atleta_partida; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.pontos_atleta_partida TO authenticated;
GRANT ALL ON TABLE public.pontos_atleta_partida TO service_role;


--
-- Name: TABLE regras_pontuacao_antiga; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.regras_pontuacao_antiga TO authenticated;
GRANT ALL ON TABLE public.regras_pontuacao_antiga TO service_role;


--
-- Name: TABLE sumula_camisas; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.sumula_camisas TO service_role;


--
-- Name: TABLE temporada_config; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.temporada_config TO authenticated;
GRANT ALL ON TABLE public.temporada_config TO service_role;


--
-- Name: TABLE temporada_jogo_atletas; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.temporada_jogo_atletas TO authenticated;
GRANT ALL ON TABLE public.temporada_jogo_atletas TO service_role;


--
-- Name: SEQUENCE temporada_jogos_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.temporada_jogos_id_seq TO anon;
GRANT ALL ON SEQUENCE public.temporada_jogos_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.temporada_jogos_id_seq TO service_role;


--
-- Name: TABLE times_reais; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.times_reais TO authenticated;
GRANT ALL ON TABLE public.times_reais TO service_role;


--
-- Name: TABLE torcida_liberados; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.torcida_liberados TO service_role;


--
-- Name: TABLE torcida_pontos_base; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.torcida_pontos_base TO service_role;


--
-- Name: TABLE torcida_rodadas; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.torcida_rodadas TO authenticated;
GRANT ALL ON TABLE public.torcida_rodadas TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: supabase_admin
--

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: supabase_admin
--

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: supabase_admin
--

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO service_role;


--
-- PostgreSQL database dump complete
--


