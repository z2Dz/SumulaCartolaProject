-- =====================================================================
-- 0014_medalhas_e_votacao.sql
-- =====================================================================
-- Trazido do Rivvals (migrations 0056, 0059, 0060, 0066 e 0067 de lá):
--
-- 1. VOTAÇÃO PÓS-JOGO. Depois de cada jogo, quem jogou (presente na súmula
--    e com a conta ligada ao atleta) vota em OUTRO atleta que jogou, uma vez
--    em cada categoria ligada pelo admin (Craque, Garçom, Bola murcha,
--    Delegado, Reclamão, Mascarado, Cone e Pipoqueiro). A lista também está
--    em Models/Medalhas.cs (CategoriasDeVoto): manter as duas iguais.
--      * abre quando a partida começa (em andamento) e fecha 10 MINUTOS
--        DEPOIS DE O ADMIN FINALIZAR (igual ao Rivvals). Dá para trocar ou
--        desfazer o voto enquanto estiver aberta;
--      * o resultado (o mais votado; empate = todos) só aparece depois de
--        fechar, para ninguém votar "no que está ganhando";
--      * reabrir e finalizar de novo (correção da súmula) não reabre a
--        votação: vale a primeira vez que foi finalizada (finalizada_em).
--
-- 2. VITRINE DE MEDALHAS. Cada um escolhe até 3 medalhas para aparecer na
--    carta do perfil (atletas.medalhas_expostas). null = nunca escolheu (o
--    app mostra as 3 melhores); '{}' = escolheu não mostrar nenhuma.
--    As medalhas em si são calculadas no app (Models/Medalhas.cs), com os
--    números das Estatísticas e os prêmios da votação: nada pesado no banco.
--
-- Tudo passa por funções (security definer): as tabelas novas têm RLS
-- ligado e nenhuma política. Rode depois da 0013.
-- =====================================================================

-- ----- Quando a partida foi finalizada pela PRIMEIRA vez -----
alter table public.partidas add column if not exists finalizada_em timestamptz;

comment on column public.partidas.finalizada_em is
  'A primeira vez que a partida foi finalizada (0014). A votação pós-jogo fecha 10 minutos depois.';

-- As já finalizadas: a votação delas nasce fechada.
update public.partidas set finalizada_em = data_hora
 where status = 'finalizada' and finalizada_em is null;

create or replace function public.trg_partida_finalizada_em()
returns trigger
language plpgsql
set search_path to 'public'
as $$
begin
  if new.status = 'finalizada' and new.finalizada_em is null then
    new.finalizada_em := now();
  end if;
  return new;
end;
$$;

drop trigger if exists partida_finalizada_em on public.partidas;
create trigger partida_finalizada_em before update of status on public.partidas
  for each row execute function public.trg_partida_finalizada_em();

-- ----- As categorias ligadas pelo admin (uma linha só; nasce com o Craque) -----
create table if not exists public.votacao_config (
  id boolean primary key default true check (id),
  categorias text[] not null default array['craque']::text[],
  constraint votacao_config_categorias_validas check (categorias <@ array[
    'craque', 'garcom', 'bola_murcha', 'fominha', 'reclamao', 'mascarado', 'cone', 'pipoqueiro']::text[])
);
insert into public.votacao_config (id) values (true) on conflict (id) do nothing;
alter table public.votacao_config enable row level security;
revoke all on table public.votacao_config from anon, authenticated;

-- ----- Os votos: um por eleitor em cada categoria de cada partida -----
create table if not exists public.votos_partida (
  partida_id uuid not null references public.partidas (id) on delete cascade,
  eleitor_id uuid not null references public.atletas (id) on delete cascade,   -- o atleta de quem votou
  votado_id  uuid not null references public.atletas (id) on delete cascade,   -- o atleta escolhido
  categoria  text not null,
  votado_em  timestamptz not null default now(),
  primary key (partida_id, eleitor_id, categoria),
  constraint votos_partida_nao_em_si check (eleitor_id <> votado_id),
  constraint votos_partida_categoria_valida check (categoria in (
    'craque', 'garcom', 'bola_murcha', 'fominha', 'reclamao', 'mascarado', 'cone', 'pipoqueiro'))
);
create index if not exists votos_partida_votado on public.votos_partida (votado_id);
alter table public.votos_partida enable row level security;
revoke all on table public.votos_partida from anon, authenticated;

-- ----- A vitrine de medalhas -----
alter table public.atletas add column if not exists medalhas_expostas text[];
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'atletas_medalhas_expostas_max') then
    alter table public.atletas add constraint atletas_medalhas_expostas_max
      check (medalhas_expostas is null or cardinality(medalhas_expostas) <= 3);
  end if;
end $$;

comment on column public.atletas.medalhas_expostas is
  'A vitrine da carta (0014): até 3 chaves de medalha escolhidas pelo dono. null = nunca escolheu (o app mostra as 3 melhores).';

-- A ordem das categorias (os elogios primeiro), usada nas respostas.
create or replace function public._categorias_de_voto()
returns text[]
language sql immutable
as $$
  select array['craque', 'garcom', 'bola_murcha', 'fominha', 'reclamao', 'mascarado', 'cone', 'pipoqueiro']::text[];
$$;

-- =====================================================================
-- votacao_atual(): a votação do último jogo (até 3 dias depois de fechar).
-- null = nenhuma agora (ou nenhuma categoria ligada, ou fechou sem votos).
-- =====================================================================
create or replace function public.votacao_atual()
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  v_eu      uuid;
  v_p       public.partidas%rowtype;
  v_fecha   timestamptz;
  v_aberta  boolean;
  v_jogou   boolean;
  v_ligadas text[];
  v_mostrar text[];
  v_cats    jsonb;
begin
  if auth.uid() is null then
    return null;
  end if;

  select a.id into v_eu from public.atletas a where a.usuario_id = auth.uid();

  select p.* into v_p
    from public.partidas p
   where p.status in ('em_andamento', 'finalizada')
     and (p.finalizada_em is null or p.finalizada_em + interval '10 minutes' > now() - interval '3 days')
     and exists (select 1 from public.sumula s where s.partida_id = p.id and s.presente)
   order by p.data_hora desc, p.criado_em desc
   limit 1;
  if not found then
    return null;
  end if;

  v_fecha  := v_p.finalizada_em + interval '10 minutes';   -- null = ainda não finalizada
  v_aberta := v_fecha is null or v_fecha > now();
  v_jogou  := v_eu is not null and exists (
    select 1 from public.sumula s where s.partida_id = v_p.id and s.atleta_id = v_eu and s.presente);

  select c.categorias into v_ligadas from public.votacao_config c where c.id;

  -- Aberta: as ligadas agora. Fechada: as que tiveram voto (mesmo se desligadas depois).
  if v_aberta then
    v_mostrar := array(select x from unnest(public._categorias_de_voto()) with ordinality t(x, n)
                        where x = any(coalesce(v_ligadas, '{}')) order by n);
  else
    v_mostrar := array(select x from unnest(public._categorias_de_voto()) with ordinality t(x, n)
                        where exists (select 1 from public.votos_partida v where v.partida_id = v_p.id and v.categoria = x)
                        order by n);
  end if;
  if cardinality(v_mostrar) = 0 then
    return null;
  end if;

  with contagem as (
    select v.categoria, v.votado_id, count(*)::int as n
      from public.votos_partida v
     where v.partida_id = v_p.id
     group by v.categoria, v.votado_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'chave', c.x,
           'meu_voto', (select v.votado_id from public.votos_partida v
                         where v.partida_id = v_p.id and v.eleitor_id = v_eu and v.categoria = c.x),
           'votos', (select count(*) from public.votos_partida v where v.partida_id = v_p.id and v.categoria = c.x),
           'vencedores', case when v_aberta then '[]'::jsonb else coalesce((
               select jsonb_agg(jsonb_build_object('atleta_id', a.id, 'nome', a.nome, 'foto_url', a.foto_url, 'votos', k.n)
                                order by a.nome)
                 from contagem k join public.atletas a on a.id = k.votado_id
                where k.categoria = c.x
                  and k.n = (select max(k2.n) from contagem k2 where k2.categoria = c.x)), '[]'::jsonb) end
         ) order by c.n), '[]'::jsonb)
    into v_cats
    from unnest(v_mostrar) with ordinality c(x, n);

  return jsonb_build_object(
    'partida_id',  v_p.id,
    'data_hora',   v_p.data_hora,
    'aberta',      v_aberta,
    'fecha_em',    v_fecha,
    'posso_votar', v_aberta and v_jogou,
    'jogou',       v_jogou,
    'votantes',    (select count(distinct v.eleitor_id) from public.votos_partida v where v.partida_id = v_p.id),
    'candidatos',  case when v_aberta and v_jogou then coalesce((
                     select jsonb_agg(jsonb_build_object('atleta_id', a.id, 'nome', a.nome, 'foto_url', a.foto_url,
                                                         'posicoes', to_jsonb(a.posicoes)) order by a.nome)
                       from public.sumula s join public.atletas a on a.id = s.atleta_id
                      where s.partida_id = v_p.id and s.presente and s.atleta_id <> v_eu), '[]'::jsonb)
                   else '[]'::jsonb end,
    'categorias',  v_cats
  );
end;
$$;

-- =====================================================================
-- votar(partida, categoria, atleta): vota ou troca o voto; atleta null = desfaz.
-- =====================================================================
create or replace function public.votar(p_partida uuid, p_categoria text, p_atleta uuid)
returns void
language plpgsql security definer
set search_path to 'public'
as $$
declare
  v_eu uuid;
  v_p  public.partidas%rowtype;
begin
  select a.id into v_eu from public.atletas a where a.usuario_id = auth.uid();
  if auth.uid() is null or v_eu is null then
    raise exception 'Sua conta ainda não está ligada a um atleta.';
  end if;

  select * into v_p from public.partidas where id = p_partida;
  if not found or v_p.status not in ('em_andamento', 'finalizada')
     or (v_p.finalizada_em is not null and v_p.finalizada_em + interval '10 minutes' <= now()) then
    raise exception 'A votação deste jogo já fechou.';
  end if;

  if not exists (select 1 from public.votacao_config c where c.id and p_categoria = any(c.categorias)) then
    raise exception 'Essa votação não está ligada.';
  end if;

  if not exists (select 1 from public.sumula s where s.partida_id = p_partida and s.atleta_id = v_eu and s.presente) then
    raise exception 'Só quem jogou vota.';
  end if;

  if p_atleta is null then
    delete from public.votos_partida
     where partida_id = p_partida and eleitor_id = v_eu and categoria = p_categoria;
    return;
  end if;

  if p_atleta = v_eu then
    raise exception 'Não dá para votar em você mesmo.';
  end if;
  if not exists (select 1 from public.sumula s where s.partida_id = p_partida and s.atleta_id = p_atleta and s.presente) then
    raise exception 'Esse atleta não jogou.';
  end if;

  insert into public.votos_partida (partida_id, eleitor_id, votado_id, categoria)
  values (p_partida, v_eu, p_atleta, p_categoria)
  on conflict (partida_id, eleitor_id, categoria)
  do update set votado_id = excluded.votado_id, votado_em = now();
end;
$$;

-- =====================================================================
-- votacao_premios(): os vencedores de todas as votações FECHADAS (para as
-- medalhas "Craque da galera"...). [{partida_id, data_hora, categoria, atleta_id}]
-- =====================================================================
create or replace function public.votacao_premios()
returns jsonb
language sql stable security definer
set search_path to 'public'
as $$
  with contagem as (
    select v.partida_id, v.categoria, v.votado_id, count(*) as n
      from public.votos_partida v
      join public.partidas p on p.id = v.partida_id
     where p.finalizada_em is not null and p.finalizada_em + interval '10 minutes' <= now()
       and p.status <> 'cancelada'
     group by v.partida_id, v.categoria, v.votado_id
  ), maximo as (
    select partida_id, categoria, max(n) as n from contagem group by partida_id, categoria
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'partida_id', c.partida_id, 'data_hora', p.data_hora, 'categoria', c.categoria, 'atleta_id', c.votado_id)
         order by p.data_hora), '[]'::jsonb)
    from contagem c
    join maximo m on m.partida_id = c.partida_id and m.categoria = c.categoria and m.n = c.n
    join public.partidas p on p.id = c.partida_id;
$$;

-- ----- As categorias ligadas: todos leem, só o admin muda -----
create or replace function public.votacao_categorias()
returns text[]
language sql stable security definer
set search_path to 'public'
as $$
  select coalesce((select c.categorias from public.votacao_config c where c.id), array['craque']::text[]);
$$;

create or replace function public.salvar_votacao_categorias(p_categorias text[])
returns text[]
language plpgsql security definer
set search_path to 'public'
as $$
declare
  v_lista text[];
begin
  if not public.is_admin() then
    raise exception 'Só o admin escolhe as votações.';
  end if;
  -- Só as conhecidas, sem repetir, na ordem do catálogo.
  v_lista := array(select x from unnest(public._categorias_de_voto()) with ordinality t(x, n)
                    where x = any(coalesce(p_categorias, '{}')) order by n);
  insert into public.votacao_config (id, categorias) values (true, v_lista)
  on conflict (id) do update set categorias = excluded.categorias;
  return v_lista;
end;
$$;

-- ----- A vitrine: todos leem; cada um muda só a do seu atleta -----
create or replace function public.vitrines_de_medalhas()
returns jsonb
language sql stable security definer
set search_path to 'public'
as $$
  select coalesce(jsonb_object_agg(a.id, to_jsonb(a.medalhas_expostas)), '{}'::jsonb)
    from public.atletas a
   where a.medalhas_expostas is not null;
$$;

create or replace function public.salvar_vitrine(p_chaves text[])
returns void
language plpgsql security definer
set search_path to 'public'
as $$
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta.';
  end if;
  if cardinality(coalesce(p_chaves, '{}')) > 3 then
    raise exception 'Escolha até 3 medalhas.';
  end if;
  if (select count(distinct x) from unnest(coalesce(p_chaves, '{}')) x) <> cardinality(coalesce(p_chaves, '{}')) then
    raise exception 'Medalha repetida.';
  end if;
  if exists (select 1 from unnest(coalesce(p_chaves, '{}')) x where x !~ '^[a-z_]{1,40}$') then
    raise exception 'Medalha desconhecida.';
  end if;

  update public.atletas set medalhas_expostas = coalesce(p_chaves, '{}') where usuario_id = auth.uid();
  if not found then
    raise exception 'Sua conta ainda não está ligada a um atleta.';
  end if;
end;
$$;

-- ----- Permissões: só quem está logado chama -----
revoke all on function public.votacao_atual()                    from public, anon;
revoke all on function public.votar(uuid, text, uuid)             from public, anon;
revoke all on function public.votacao_premios()                  from public, anon;
revoke all on function public.votacao_categorias()               from public, anon;
revoke all on function public.salvar_votacao_categorias(text[])  from public, anon;
revoke all on function public.vitrines_de_medalhas()             from public, anon;
revoke all on function public.salvar_vitrine(text[])             from public, anon;

grant execute on function public.votacao_atual()                   to authenticated;
grant execute on function public.votar(uuid, text, uuid)            to authenticated;
grant execute on function public.votacao_premios()                 to authenticated;
grant execute on function public.votacao_categorias()              to authenticated;
grant execute on function public.salvar_votacao_categorias(text[]) to authenticated;
grant execute on function public.vitrines_de_medalhas()            to authenticated;
grant execute on function public.salvar_vitrine(text[])            to authenticated;
