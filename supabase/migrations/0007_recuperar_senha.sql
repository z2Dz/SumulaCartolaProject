-- 0007: recuperar a senha SEM e-mail (o login é por nome de usuário; o e-mail usuario@amigos.app é inventado,
-- então o "esqueci minha senha" do Supabase não tem para onde mandar o link).
--
-- Como funciona:
--   1. a pessoa avisa o admin (WhatsApp, pessoalmente);
--   2. o admin gera um CÓDIGO para a conta dela (Admin > Recuperar senha) e manda para ela;
--   3. no login, "Esqueci minha senha": ela digita o usuário, o código e a senha nova.
-- O código vale 24 horas, serve uma vez só e é apagado depois de 5 tentativas erradas.
-- Só o hash do código fica guardado (bcrypt). Trocar a senha encerra as sessões abertas da conta.
--
-- Pode rodar mais de uma vez. Usa a extensão pgcrypto (já vem no Supabase, no schema extensions).

create table if not exists public.recuperacoes_senha (
  usuario_id  uuid primary key references auth.users(id) on delete cascade,
  codigo_hash text not null,
  expira_em   timestamptz not null,
  tentativas  smallint not null default 0,
  criado_por  uuid references auth.users(id) on delete set null,
  criado_em   timestamptz not null default now()
);

-- Ninguém lê nem escreve direto: só pelas funções abaixo.
alter table public.recuperacoes_senha enable row level security;
revoke all on public.recuperacoes_senha from anon, authenticated;

-- ----- Admin: gera o código de uma conta (troca o anterior, se houver) -----
create or replace function public.admin_gerar_codigo_senha(p_usuario uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path to 'public'
as $$
declare
  v_letras constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';   -- sem 0/O, 1/I/L
  v_bytes  bytea := extensions.gen_random_bytes(8);
  v_codigo text := '';
  v_expira timestamptz := now() + interval '24 hours';
begin
  if not public.eh_admin() then
    raise exception 'Apenas administradores.';
  end if;
  if not exists (select 1 from auth.users where id = p_usuario) then
    raise exception 'Conta não encontrada.';
  end if;

  for i in 0..7 loop
    v_codigo := v_codigo || substr(v_letras, (get_byte(v_bytes, i) % length(v_letras)) + 1, 1);
  end loop;

  insert into public.recuperacoes_senha (usuario_id, codigo_hash, expira_em, tentativas, criado_por, criado_em)
  values (p_usuario, extensions.crypt(v_codigo, extensions.gen_salt('bf', 8)), v_expira, 0, auth.uid(), now())
  on conflict (usuario_id) do update
     set codigo_hash = excluded.codigo_hash, expira_em = excluded.expira_em, tentativas = 0,
         criado_por = excluded.criado_por, criado_em = excluded.criado_em;

  return jsonb_build_object('codigo', v_codigo, 'expira_em', v_expira);
end;
$$;

revoke all on function public.admin_gerar_codigo_senha(uuid) from public, anon;
grant execute on function public.admin_gerar_codigo_senha(uuid) to authenticated;

-- ----- Qualquer um (sem login): troca a senha com o código -----
-- Devolve null quando deu certo, ou o texto do erro. (Não usa raise para o erro do código: o raise
-- desfaria a contagem de tentativas.) Usuário que não existe recebe a mesma mensagem de código errado.
create or replace function public.redefinir_senha_com_codigo(p_nome_usuario text, p_codigo text, p_nova_senha text)
returns text
language plpgsql
volatile
security definer
set search_path to 'public'
as $$
declare
  v_usuario uuid;
  v_rec     public.recuperacoes_senha%rowtype;
  v_codigo  text := upper(regexp_replace(coalesce(p_codigo, ''), '[^A-Za-z0-9]', '', 'g'));
  c_erro    constant text := 'Usuário ou código inválido, ou o código já venceu. Peça um código novo ao admin.';
begin
  if length(coalesce(p_nova_senha, '')) < 6 then
    return 'A senha deve ter pelo menos 6 caracteres.';
  end if;
  if length(p_nova_senha) > 72 then
    return 'A senha pode ter no máximo 72 caracteres.';
  end if;

  select id into v_usuario from public.perfis where nome_usuario = lower(btrim(coalesce(p_nome_usuario, '')));
  if v_usuario is null then
    return c_erro;
  end if;

  select * into v_rec from public.recuperacoes_senha where usuario_id = v_usuario for update;
  if not found then
    return c_erro;
  end if;
  if v_rec.expira_em < now() or v_rec.tentativas >= 5 then
    delete from public.recuperacoes_senha where usuario_id = v_usuario;
    return c_erro;
  end if;

  if extensions.crypt(v_codigo, v_rec.codigo_hash) <> v_rec.codigo_hash then
    if v_rec.tentativas + 1 >= 5 then
      delete from public.recuperacoes_senha where usuario_id = v_usuario;
    else
      update public.recuperacoes_senha set tentativas = tentativas + 1 where usuario_id = v_usuario;
    end if;
    return c_erro;
  end if;

  update auth.users
     set encrypted_password = extensions.crypt(p_nova_senha, extensions.gen_salt('bf', 10)),
         updated_at = now()
   where id = v_usuario;

  -- quem estava logado na conta (talvez outra pessoa) sai
  -- (as tabelas mudam entre versões do Supabase: só apaga as que existirem)
  if to_regclass('auth.refresh_tokens') is not null then
    execute 'delete from auth.refresh_tokens where user_id::text = $1::text' using v_usuario;
  end if;
  if to_regclass('auth.sessions') is not null then
    execute 'delete from auth.sessions where user_id = $1' using v_usuario;
  end if;

  delete from public.recuperacoes_senha where usuario_id = v_usuario;
  return null;
end;
$$;

revoke all on function public.redefinir_senha_com_codigo(text, text, text) from public;
grant execute on function public.redefinir_senha_com_codigo(text, text, text) to anon, authenticated;
