namespace SumulaCartolaProject.Models;

/// <summary>
/// O PATRIMÔNIO (igual ao Rivvals, 11/12/2026): o quanto cada um tem para escalar.
/// Começa em <see cref="Inicial"/> e, depois de cada rodada que contou para a pessoa, soma a valorização
/// (ou desvalorização) dos atletas que ela escalou NAQUELA rodada, sempre entre <see cref="Minimo"/> e
/// <see cref="Maximo"/>. O técnico não entra: ele não custa nada.
/// A variação de cada atleta em cada partida é a da regra de preço (Valorizacao.Aplicar, no ServicoMercado).
/// Quem escalou quem em cada rodada vem da torcida_rodadas (patrimonio_escalacoes, migração 0011).
/// </summary>
public static class Patrimonio
{
    public const decimal Inicial = Valorizacao.Orcamento;
    public const decimal Minimo = 80m;
    public const decimal Maximo = 125m;

    /// <summary>O que uma pessoa escalou numa rodada que contou.</summary>
    public sealed record EscalacaoDaRodada(string UsuarioId, string PartidaId, IReadOnlyList<string> Atletas, string? TecnicoId);

    /// <summary>Uma rodada no extrato do patrimônio.</summary>
    public sealed record Rodada(string PartidaId, decimal Antes, decimal Depois)
    {
        public decimal Variacao => Depois - Antes;
    }

    /// <summary>O patrimônio de uma pessoa agora e a variação da última rodada dela.</summary>
    public sealed record Resumo(decimal Atual, IReadOnlyList<Rodada> Rodadas)
    {
        public decimal? UltimaVariacao => Rodadas.Count > 0 ? Rodadas[^1].Variacao : null;
        public static Resumo Novo => new(Inicial, Array.Empty<Rodada>());
    }

    /// <summary>
    /// Refaz o patrimônio de cada pessoa rodada a rodada. <paramref name="escalacoes"/> em ordem cronológica;
    /// <paramref name="variacao"/> diz quanto um atleta valorizou numa partida (0 se não jogou ou saiu do mercado).
    /// </summary>
    public static Dictionary<string, Resumo> Calcular(IEnumerable<EscalacaoDaRodada> escalacoes, Func<string, string, decimal> variacao)
    {
        var atual = new Dictionary<string, decimal>();
        var rodadas = new Dictionary<string, List<Rodada>>();
        foreach (var e in escalacoes)
        {
            var antes = atual.TryGetValue(e.UsuarioId, out var p) ? p : Inicial;
            var soma = e.Atletas.Where(a => a != e.TecnicoId).Distinct().Sum(a => variacao(a, e.PartidaId));
            var depois = Math.Clamp(antes + soma, Minimo, Maximo);
            atual[e.UsuarioId] = depois;
            if (!rodadas.TryGetValue(e.UsuarioId, out var lista)) rodadas[e.UsuarioId] = lista = new();
            lista.Add(new Rodada(e.PartidaId, antes, depois));
        }
        return atual.ToDictionary(x => x.Key, x => new Resumo(x.Value, rodadas[x.Key]));
    }
}
