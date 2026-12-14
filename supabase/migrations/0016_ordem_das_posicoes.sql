-- =====================================================================
-- 0016_ordem_das_posicoes.sql
-- =====================================================================
-- A ORDEM DAS POSIÇÕES DO ATLETA (Admin › Editar atleta: principal,
-- secundária e terciária). atletas.posicoes passa a guardar as posições
-- nessa ordem: a primeira é a principal. O app já usa a primeira como a
-- posição do atleta (a carta, a silhueta, o Top 5 por posição da
-- retrospectiva), mas editar_atleta e registrar_atleta guardam em ordem
-- alfabética. Esta função grava a ordem escolhida depois de salvar.
--
-- ordenar_posicoes_atleta(p_atleta, p_posicoes): só admin. Grava as
-- posições na ordem dada (sem repetidas, MC vira MEI). Devolve o array.
--
-- Rode no SQL Editor do Supabase, depois da 0015. Pode rodar mais de uma vez.
-- Até rodar, o app salva o atleta normalmente e avisa que a ordem não foi gravada.
-- =====================================================================

CREATE OR REPLACE FUNCTION public.ordenar_posicoes_atleta(p_atleta uuid, p_posicoes text[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_pos text[];
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem editar atletas.';
  end if;

  -- normaliza (maiúsculas, MC vira MEI), tira repetidas e mantém a ordem da primeira vez
  select coalesce(array_agg(u.p order by u.o), '{}')
    into v_pos
    from (select distinct on (s.p) s.p, s.o
            from (select case when upper(btrim(x)) = 'MC' then 'MEI' else upper(btrim(x)) end as p, o
                    from unnest(coalesce(p_posicoes, '{}')) with ordinality as t(x, o)
                   where btrim(x) <> '') s
           order by s.p, s.o) u;

  if coalesce(array_length(v_pos, 1), 0) = 0 then
    raise exception 'Escolha ao menos uma posição.';
  end if;
  if exists (select 1 from unnest(v_pos) p where p not in ('GOL', 'LAT', 'ZAG', 'MEI', 'ATA', 'TEC')) then
    raise exception 'Posição inválida.';
  end if;

  update atletas set posicoes = v_pos where id = p_atleta;
  if not found then
    raise exception 'Atleta não encontrado.';
  end if;

  return to_jsonb(v_pos);
end;
$$;

ALTER FUNCTION public.ordenar_posicoes_atleta(uuid, text[]) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.ordenar_posicoes_atleta(uuid, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ordenar_posicoes_atleta(uuid, text[]) TO authenticated;
