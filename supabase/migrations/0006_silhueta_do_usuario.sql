-- 0006: o usuário escolhe a silhueta do próprio jogador (vinda do Rivvals).
--
-- A silhueta fica no foto_url do atleta, com um endereço do app: 'img/silhuetas/07.webp?cor=azul'
-- (Models/Silhuetas.cs). Assim ela aparece em todas as telas que já mostram a foto.
--   * o usuário só mexe no atleta vinculado à conta dele (0002);
--   * foto de verdade (enviada pelo admin) o usuário não troca: só o admin, pela edição do atleta;
--   * null tira a silhueta (volta a silhueta da posição).
-- O admin escolhe a silhueta de qualquer atleta pela função editar_atleta, que já existia.
--
-- Pode rodar mais de uma vez. Precisa da 0002 (atletas.usuario_id).

create or replace function public.definir_minha_silhueta(p_foto_url text)
returns text
language plpgsql
security definer
set search_path to 'public'
as $$
declare
    v_atleta uuid;
    v_atual  text;
begin
    if auth.uid() is null then
        raise exception 'Entre na sua conta.';
    end if;

    select id, foto_url into v_atleta, v_atual from atletas where usuario_id = auth.uid();
    if v_atleta is null then
        raise exception 'Sua conta ainda não está vinculada a um jogador. Peça ao admin.';
    end if;

    if p_foto_url is not null
       and p_foto_url !~ '^img/silhuetas/(0[1-9]|1[0-6])\.webp\?cor=[a-z]{3,12}$' then
        raise exception 'Silhueta inválida.';
    end if;

    if v_atual is not null and v_atual <> '' and v_atual not like 'img/silhuetas/%' then
        raise exception 'Seu jogador já tem foto. Para trocar pela silhueta, peça ao admin.';
    end if;

    update atletas set foto_url = p_foto_url where id = v_atleta;
    return p_foto_url;
end;
$$;

revoke all on function public.definir_minha_silhueta(text) from public, anon;
grant execute on function public.definir_minha_silhueta(text) to authenticated;
