-- =====================================================================
-- 0002_vinculo_conta_atleta.sql
-- Liga a conta de um usuário (perfis) a um atleta da pelada.
-- Só o admin vincula e desvincula. Cada conta tem no máximo um atleta
-- e cada atleta no máximo uma conta.
--
-- Rodar uma vez no SQL Editor do Supabase. Pode rodar de novo sem erro.
-- =====================================================================

-- ----- Coluna -----
alter table public.atletas
  add column if not exists usuario_id uuid;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'atletas_usuario_id_fkey') then
    alter table public.atletas
      add constraint atletas_usuario_id_fkey
      foreign key (usuario_id) references public.perfis(id) on delete set null;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'atletas_usuario_id_key') then
    alter table public.atletas
      add constraint atletas_usuario_id_key unique (usuario_id);
  end if;
end $$;

-- ----- Admin: contas com o atleta de cada uma -----
create or replace function public.admin_contas()
returns table (id uuid, nome_usuario text, nome_time text, atleta_id uuid, atleta_nome text)
language plpgsql stable security definer
set search_path to 'public'
as $$
begin
  if not public.eh_admin() then
    raise exception 'Apenas administradores.';
  end if;

  return query
    select p.id, p.nome_usuario, p.nome_time, a.id, a.nome
      from public.perfis p
      left join public.atletas a on a.usuario_id = p.id
     order by lower(p.nome_usuario);
end;
$$;

-- ----- Admin: vincular (p_usuario = conta) ou desvincular (p_usuario = null) -----
create or replace function public.vincular_conta_atleta(p_atleta uuid, p_usuario uuid)
returns void
language plpgsql security definer
set search_path to 'public'
as $$
declare
  v_outro text;
begin
  if not public.eh_admin() then
    raise exception 'Apenas administradores podem vincular contas.';
  end if;

  if not exists (select 1 from public.atletas where id = p_atleta) then
    raise exception 'Atleta não encontrado.';
  end if;

  if p_usuario is not null then
    if not exists (select 1 from public.perfis where id = p_usuario) then
      raise exception 'Conta não encontrada.';
    end if;

    select a.nome into v_outro
      from public.atletas a
     where a.usuario_id = p_usuario and a.id <> p_atleta;

    if v_outro is not null then
      raise exception 'Essa conta já está vinculada a %. Desvincule de lá primeiro.', v_outro;
    end if;
  end if;

  update public.atletas set usuario_id = p_usuario where id = p_atleta;
end;
$$;

-- ----- Usuário: o próprio atleta, com os números das partidas finalizadas -----
-- Devolve null se a conta não tem atleta vinculado.
create or replace function public.meu_atleta()
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  v_atleta public.atletas%rowtype;
  v_totais jsonb;
begin
  if auth.uid() is null then
    return null;
  end if;

  select * into v_atleta from public.atletas where usuario_id = auth.uid();
  if not found then
    return null;
  end if;

  with linhas as (
    select s.*,
           case
             when s.time_id = p.time_casa_id      then sign(p.placar_casa - p.placar_visitante)
             when s.time_id = p.time_visitante_id then sign(p.placar_visitante - p.placar_casa)
           end as resultado
      from public.sumula s
      join public.partidas p on p.id = s.partida_id
     where s.atleta_id = v_atleta.id
       and s.presente
       and p.status = 'finalizada'
  )
  select jsonb_build_object(
           'jogos',        count(*),
           'vitorias',     count(*) filter (where resultado > 0),
           'empates',      count(*) filter (where resultado = 0),
           'derrotas',     count(*) filter (where resultado < 0),
           'gols',         coalesce(sum(gols_1t + gols_2t), 0),
           'assistencias', coalesce(sum(assistencias), 0),
           'desarmes',     coalesce(sum(desarmes), 0),
           'defesas',      coalesce(sum(defesas), 0),
           'amarelos',     coalesce(sum(amarelo_1t + amarelo_2t), 0),
           'azuis',        coalesce(sum(azul_1t + azul_2t), 0),
           'vermelhos',    coalesce(sum(vermelho_1t + vermelho_2t), 0)
         )
    into v_totais
    from linhas;

  return jsonb_build_object(
    'id',       v_atleta.id,
    'nome',     v_atleta.nome,
    'foto_url', v_atleta.foto_url,
    'posicoes', to_jsonb(v_atleta.posicoes),
    'totais',   v_totais
  );
end;
$$;

-- ----- Permissões: só quem está logado chama -----
revoke all on function public.admin_contas()                    from public, anon;
revoke all on function public.vincular_conta_atleta(uuid, uuid) from public, anon;
revoke all on function public.meu_atleta()                      from public, anon;
grant execute on function public.admin_contas()                    to authenticated;
grant execute on function public.vincular_conta_atleta(uuid, uuid) to authenticated;
grant execute on function public.meu_atleta()                      to authenticated;
