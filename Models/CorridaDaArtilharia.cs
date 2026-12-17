namespace SumulaCartolaProject.Models;

/// <summary>
/// O vídeo da corrida da artilharia (Estatísticas › Resumos › Temporada, só admin): os gols de cada um somados jogo a
/// jogo. O js/cartao.js (gravarCorrida) desenha as barras dos 10 primeiros andando e trocando de lugar e grava o vídeo.
/// </summary>
/// <param name="Atletas">Quem aparece em algum momento entre os 10 primeiros (até 24, os de mais gols no fim).</param>
/// <param name="Passos">Um por jogo, em ordem: a data e os gols somados até ali, na ordem de Atletas.</param>
public sealed record CorridaDaArtilharia(string Titulo, string Subtitulo, List<CorredorDaCorrida> Atletas, List<PassoDaCorrida> Passos);

public sealed record CorredorDaCorrida(string Nome, VagaNoCartao Foto);

public sealed record PassoDaCorrida(string Rotulo, List<int> Gols);

public static class MontarCorrida
{
    private const int NaTela = 10, MaxCorredores = 24;

    /// <summary>null = sem jogos com gol no período.</summary>
    public static CorridaDaArtilharia? Da(TelaEstatisticas tela, int? ano)
    {
        var jogos = tela.Jogos.Where(j => j.DataHora is not null && j.QuemJogou.Count > 0)
            .OrderBy(j => j.DataHora).ThenBy(j => j.Id).ToList();
        if (jogos.Count == 0 || jogos.All(j => j.QuemJogou.All(q => q.Gols == 0))) return null;

        // Os gols somados depois de cada jogo
        var soma = new Dictionary<Guid, int>();
        var fotos = new List<Dictionary<Guid, int>>();
        foreach (var j in jogos)
        {
            foreach (var q in j.QuemJogou.Where(q => q.Gols > 0)) soma[q.AtletaId] = soma.GetValueOrDefault(q.AtletaId) + q.Gols;
            fotos.Add(new Dictionary<Guid, int>(soma));
        }

        // Quem chega a aparecer entre os 10 em algum jogo (os de mais gols no fim, se forem muitos)
        var aparecem = new HashSet<Guid>();
        foreach (var f in fotos)
            foreach (var id in f.OrderByDescending(x => x.Value).Take(NaTela).Select(x => x.Key)) aparecem.Add(id);
        var ids = aparecem.OrderByDescending(id => soma.GetValueOrDefault(id)).Take(MaxCorredores).ToList();

        var cadastro = tela.Atletas.GroupBy(a => a.AtletaId).ToDictionary(g => g.Key, g => g.First());
        var corredores = ids.Select(id =>
        {
            cadastro.TryGetValue(id, out var a);
            var nome = a?.Nome ?? jogos.SelectMany(j => j.QuemJogou).FirstOrDefault(q => q.AtletaId == id)?.Nome ?? "?";
            return new CorredorDaCorrida(nome, CartaoCompartilhado.Vaga(nome, a?.FotoUrl,
                PosicoesAtleta.Sigla(a?.Posicoes.FirstOrDefault()), null, null, null, false));
        }).ToList();

        var passos = jogos.Select((j, i) => new PassoDaCorrida(
            j.DataHora!.Value.ToLocalTime().ToString("dd/MM/yyyy"),
            ids.Select(id => fotos[i].GetValueOrDefault(id)).ToList())).ToList();

        var periodo = ano?.ToString() ?? "de todos os tempos";
        return new CorridaDaArtilharia($"Artilharia {periodo}", $"Retrospectiva {ano?.ToString() ?? ""}".Trim(), corredores, passos);
    }
}

/// <summary>
/// O vídeo da retrospectiva (Estatísticas › Resumos › Vídeo, só admin): algumas imagens da retrospectiva, animadas,
/// com a corrida da artilharia no meio. O js/cartao.js (gravarRetrospectiva) anima cada cena e grava o vídeo.
/// </summary>
/// <param name="Periodo">"2026" (ou "Geral"): o número grande da abertura.</param>
/// <param name="Resumo">A linha do encerramento ("38 jogos · 152 gols · 41 atletas").</param>
/// <param name="Cenas">Na ordem do vídeo. A cena "corrida" vem sem cartão (usa a Corrida).</param>
/// <param name="Mosaico">As fotos de quem jogou no período (os que mais jogaram primeiro): o mosaico do encerramento.</param>
public sealed record VideoDaRetrospectiva(string Periodo, int? Ano, string Resumo, List<CenaDoVideo> Cenas, CorridaDaArtilharia? Corrida,
    List<VagaNoCartao> Mosaico);

public sealed record CenaDoVideo(string Chave, CartaoCompartilhado? Cartao);

public static class MontarVideoDaRetrospectiva
{
    /// <summary>As cenas, na ordem (as chaves das imagens de Models/Retrospectiva.cs). Imagem que não existe no período fica de fora.</summary>
    public static readonly string[] Ordem =
        ["capa", "calendario", "corrida", "craque", "ataque", "historico", "goleada", "selecao"];

    /// <summary>No máximo quantas fotos no mosaico do encerramento.</summary>
    private const int MaxNoMosaico = 96;

    /// <summary>imagens = as da retrospectiva (CalculoDaRetrospectiva.Montar). null = nada para mostrar.</summary>
    public static VideoDaRetrospectiva? Da(TelaEstatisticas tela, int? ano, IReadOnlyList<ImagemRetro> imagens)
    {
        var escolhidas = imagens.Where(i => Ordem.Contains(i.Chave)).GroupBy(i => i.Chave).Select(g => g.First()).ToList();
        if (escolhidas.Count == 0) return null;
        var cartoes = CalculoDaRetrospectiva.Cartoes(escolhidas, ano);
        var porChave = escolhidas.Select((im, i) => (im.Chave, Cartao: cartoes[i])).ToDictionary(x => x.Chave, x => x.Cartao);
        var corrida = MontarCorrida.Da(tela, ano);

        var cenas = new List<CenaDoVideo>();
        foreach (var chave in Ordem)
        {
            if (chave == "corrida") { if (corrida is not null) cenas.Add(new(chave, null)); }
            else if (porChave.TryGetValue(chave, out var cartao) && cartao is not null) cenas.Add(new(chave, cartao));
        }

        var jogos = tela.Jogos.Where(j => j.QuemJogou.Count > 0 || j.PlacarVermelho + j.PlacarAmarelo > 0).ToList();
        var gols = jogos.Sum(j => j.PlacarVermelho + j.PlacarAmarelo);
        var atletas = tela.Atletas.Count(a => a.Jogos > 0);
        var resumo = $"{jogos.Count} {(jogos.Count == 1 ? "jogo" : "jogos")} · {gols} gols · {atletas} atletas";
        var mosaico = tela.Atletas.Where(a => a.Jogos > 0).OrderByDescending(a => a.Jogos).ThenBy(a => a.Nome).Take(MaxNoMosaico)
            .Select(a => CartaoCompartilhado.Vaga(a.Nome, a.FotoUrl, PosicoesAtleta.Sigla(a.Posicoes.FirstOrDefault()), null, null, null, false))
            .ToList();
        return new VideoDaRetrospectiva(ano?.ToString() ?? "Geral", ano, resumo, cenas, corrida, mosaico);
    }
}
