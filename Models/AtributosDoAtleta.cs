namespace SumulaCartolaProject.Models;

/// <summary>
/// As notas do radar da ficha do atleta (ATT, TEC, TAC, DEF, CRE, de 0 a 100), no estilo do Rivvals.
/// Tudo sai dos lances das súmulas finalizadas, sem nada novo no banco.
///
/// ATT, TEC, DEF e CRE: cada lance vale um peso, soma POR JOGO e compara com uma régua fixa
/// (o tanto por jogo que vale nota 100). Nota = 100 × raiz(o dele ÷ a régua), no máximo 100.
/// A raiz "aperta" a escala: quem faz metade da régua fica com 71, não com 50.
/// TAC: aproveitamento, presença (jogos dele ÷ jogos do período) e disciplina (cartões e faltas tiram).
/// Atributo que ninguém tem lance (ex.: ninguém marcou defesas) fica sem nota ("–").
/// </summary>
public static class AtributosDoAtleta
{
    public static readonly IReadOnlyList<(string Sigla, string Nome)> Lista =
    [
        ("ATT", "Ataque"),
        ("TEC", "Técnico"),
        ("TAC", "Tático"),
        ("DEF", "Defesa"),
        ("CRE", "Criatividade"),
    ];

    private static readonly Dictionary<string, double> PesosAtaque = new()
    {
        [LancesSumula.Gol] = 3, [LancesSumula.ChuteGol] = 1,
    };

    private static readonly Dictionary<string, double> PesosTecnico = new()
    {
        [LancesSumula.Gol] = 1, [LancesSumula.Assistencia] = 1, [LancesSumula.PasseCerto] = 1, [LancesSumula.ChuteGol] = 0.5,
        [LancesSumula.PenaltiPerdido] = -2, [LancesSumula.GolContra] = -1,
        [LancesSumula.PasseErrado] = -0.5,   // migração 0010, igual ao Rivvals
    };

    private static readonly Dictionary<string, double> PesosDefesa = new()
    {
        [LancesSumula.Desarme] = 2, [LancesSumula.Defesa] = 2,
        [LancesSumula.GolContra] = -2, [LancesSumula.PenaltiCometido] = -1,
    };

    private static readonly Dictionary<string, double> PesosCriatividade = new()
    {
        [LancesSumula.Assistencia] = 3, [LancesSumula.PasseCerto] = 0.5,
    };

    // O quanto cada cartão (ou falta) por jogo tira do Tático, em pontos de 0 a 100.
    private static readonly Dictionary<string, double> CartoesNoTatico = new()
    {
        [LancesSumula.Amarelo] = 10, [LancesSumula.Azul] = 15, [LancesSumula.Vermelho] = 25, [LancesSumula.FaltaCometida] = 2,
    };

    /// <summary>O que conta em cada atributo, na ordem da Lista (aparece ao tocar na sigla).</summary>
    public static readonly IReadOnlyList<string> Explicacoes =
    [
        "Gols + chutes ao gol, por jogo. Nota 100: 2 gols por jogo.",
        "Gols + assistências + passes certos + chutes ao gol − pênaltis perdidos − gols contra − passes errados, por jogo. Nota 100: 10 lances certos por jogo.",
        "Vitórias + presença nos jogos − cartões e faltas cometidas.",
        "Desarmes + defesas − gols contra − pênaltis cometidos, por jogo. Nota 100: 5 desarmes ou defesas por jogo.",
        "Assistências + passes certos, por jogo. Nota 100: 2 assistências por jogo.",
    ];

    // Quanto por jogo, já com os pesos, vale nota 100 (o TAC é à parte).
    private static readonly double[] Reguas = [6, 10, 0, 10, 6];

    private static readonly Dictionary<string, double>?[] PesosNaOrdem = [PesosAtaque, PesosTecnico, null, PesosDefesa, PesosCriatividade];

    /// <summary>As notas do atleta (na ordem da Lista). null = ninguém tem lance desse atributo.</summary>
    public static int?[] Do(TelaEstatisticas tela, AtletaEstatistica a)
    {
        var jogosDoPeriodo = Math.Max(tela.Jogos.Count, 1);
        var notas = new int?[Lista.Count];
        for (var i = 0; i < notas.Length; i++)
        {
            var pesos = PesosNaOrdem[i];
            if (pesos is null)
            {
                notas[i] = Tatico(a, jogosDoPeriodo);
                continue;
            }
            var existe = tela.Atletas.Any(x => pesos.Keys.Any(k => x.Lance(k) > 0));
            if (!existe) { notas[i] = null; continue; }

            var porJogo = Math.Max(0, pesos.Sum(p => a.Lance(p.Key) * p.Value)) / Math.Max(a.Jogos, 1);
            notas[i] = (int)Math.Round(100 * Math.Sqrt(Math.Min(1, porJogo / Reguas[i])));
        }
        return notas;
    }

    /// <summary>Média das notas que existem (a "nota geral" da carta). null = sem nota.</summary>
    public static int? Geral(int?[] notas) =>
        notas.Where(n => n is not null).Select(n => n!.Value).ToList() is { Count: > 0 } existem
            ? (int)Math.Round(existem.Average())
            : null;

    private static int Tatico(AtletaEstatistica a, int jogosDoPeriodo)
    {
        var presenca = Math.Min(100, 100.0 * a.Jogos / jogosDoPeriodo);
        var base_ = a.ComResultado > 0
            ? 0.6 * (100.0 * (a.Vitorias * 3 + a.Empates) / (a.ComResultado * 3)) + 0.4 * presenca
            : presenca;
        var cartoes = CartoesNoTatico.Sum(c => a.Lance(c.Key) * c.Value) / Math.Max(a.Jogos, 1);
        return (int)Math.Round(Math.Clamp(base_ - cartoes, 0, 100));
    }
}
