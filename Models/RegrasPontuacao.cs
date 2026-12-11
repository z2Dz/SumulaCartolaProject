namespace SumulaCartolaProject.Models;

/// <summary>Uma linha das regras: o que vale e quanto. Chave = o lance da súmula (para o desenho); null = ponto automático.</summary>
public record RegraPonto(string? Chave, string Nome, decimal Pontos, string? Detalhe = null);

/// <summary>
/// As regras de pontuação do Cartola, para a tela Regras e o "?" da Escalação.
/// OS NÚMEROS ESTÃO NO BANCO, na função pontuacao_linhas (a de 16 parâmetros, usada pela view
/// pontos_atleta_partida): se mudar lá, mude aqui.
/// </summary>
public static class RegrasPontuacao
{
    public const decimal MultiplicadorCapitao = 1.5m;

    /// <summary>Os pontos que não são lances: o app calcula sozinho a partir do placar.</summary>
    public static readonly IReadOnlyList<RegraPonto> Automaticos =
    [
        new(null, "Jogou a partida", 4, "goleiro começa com 8"),
        new(null, "Gol do time", 0.5m, "por gol, só jogador de linha"),
        new(null, "Gol sofrido pelo time", -0.5m, "por gol; o goleiro perde 1"),
    ];

    /// <summary>Os lances marcados na súmula. Positivos primeiro, depois os negativos.</summary>
    public static readonly IReadOnlyList<RegraPonto> Lances =
    [
        new(LancesSumula.Gol, "Gol", 5),
        new(LancesSumula.Assistencia, "Assistência", 3),
        new(LancesSumula.Desarme, "Desarme", 1.5m),
        new(LancesSumula.Defesa, "Defesa", 1),
        new(LancesSumula.ChuteGol, "Chute ao gol", 0.5m),
        new(LancesSumula.PasseCerto, "Passe certo", 0.5m),
        new(LancesSumula.PasseErrado, "Passe errado", -0.5m),
        new(LancesSumula.FaltaCometida, "Falta cometida", -0.8m),
        new(LancesSumula.Amarelo, "Cartão amarelo", -2),
        new(LancesSumula.Azul, "Cartão azul", -3),
        new(LancesSumula.PenaltiCometido, "Pênalti cometido", -3),
        new(LancesSumula.PenaltiPerdido, "Pênalti perdido", -3),
        new(LancesSumula.Vermelho, "Cartão vermelho", -5),
        new(LancesSumula.GolContra, "Gol contra", -5, "e o gol conta para o adversário"),
    ];

    /// <summary>Preço inicial de cada posição (preco_base_posicao no banco).</summary>
    public static readonly IReadOnlyList<(string Posicao, decimal Preco)> PrecoInicial =
    [
        ("Goleiro", 5), ("Zagueiro", 6), ("Lateral", 7), ("Meia", 10), ("Atacante", 20),
    ];

    /// <summary>"+5", "+0,5", "−0,8": com sinal e vírgula, sem zeros sobrando.</summary>
    public static string ComSinal(decimal pontos)
    {
        var numero = Math.Abs(pontos).ToString("0.##", new System.Globalization.CultureInfo("pt-BR"));
        return pontos < 0 ? $"−{numero}" : $"+{numero}";
    }
}
