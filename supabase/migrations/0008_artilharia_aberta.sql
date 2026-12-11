-- 0008: a Artilharia (aba de Estatísticas, a antiga página Histórico de gols) aberta para quem NÃO entrou.
-- Só LEITURA, e só do histórico de gols: a view dos artilheiros, os gols por ano e a lista de quem joga na pelada.
-- O resumo da temporada (temporada_resumo, temporada_assistencias) já era liberado para anon.
-- Pode rodar de novo sem problema.

grant select on public.historico_artilheiros to anon;
grant select on public.historico_gols to anon;

drop policy if exists hist_gol_leitura_anon on public.historico_gols;
create policy hist_gol_leitura_anon on public.historico_gols for select to anon using (true);

grant execute on function public.historico_pelada_listar() to anon;
