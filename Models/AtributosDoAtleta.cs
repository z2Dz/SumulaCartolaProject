namespace SumulaCartolaProject.Models;

/// <summary>
/// As notas do radar da ficha do atleta (ATT, TEC, TAC, DEF, CRE, de 0 a 100), no estilo do Rivvals.
/// Tudo sai dos LANCES das súmulas do período (app + papel), sem nada novo no banco.
/// Presença e vitórias/empates/derrotas NÃO entram: o radar mede só o que ele fez em campo.
///
/// Cada lance vale um peso e vira MÉDIA POR JOGO, contando só os jogos em que esse lance podia ser marcado
/// (gols, assistências e cartões: todas as súmulas; passes, desarmes, defesas...: só as lance a lance do app).
/// A soma compara com uma régua fixa (o tanto por jogo que vale nota 100). Nota = 100 × raiz(o dele ÷ a régua),
/// no máximo 100. A raiz "aperta" a escala: quem faz metade da régua fica com 71, não com 50.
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

    // Tático: jogo coletivo (passe certo, desarme) menos o que atrapalha o time (passe errado, falta, cartão).
    private static readonly Dictionary<string, double> PesosTatico = new()
    {
        [LancesSumula.PasseCerto] = 1, [LancesSumula.Desarme] = 1.5,
        [LancesSumula.PasseErrado] = -0.5, [LancesSumula.FaltaCometida] = -1,
        [LancesSumula.Amarelo] = -2, [LancesSumula.Azul] = -3, [LancesSumula.Vermelho] = -5,
    };

    /// <summary>O que conta em cada atributo, na ordem da Lista (aparece ao tocar na sigla).</summary>
    public static readonly IReadOnlyList<string> Explicacoes =
    [
        "Gols + chutes ao gol, por jogo. Nota 100: 2 gols por jogo.",
        "Gols + assistências + passes certos + chutes ao gol − pênaltis perdidos − gols contra − passes errados, por jogo. Nota 100: 10 lances certos por jogo.",
        "Passes certos + desarmes − passes errados − faltas cometidas − cartões, por jogo. Nota 100: 8 por jogo.",
        "Desarmes + defesas − gols contra − pênaltis cometidos, por jogo. Nota 100: 5 desarmes ou defesas por jogo.",
        "Assistências + passes certos, por jogo. Nota 100: 2 assistências por jogo.",
    ];

    /// <summary>
    /// A nota mínima do radar: a nota sai de Piso a 100 em vez de 0 a 100 (nota = Piso + (100 − Piso) × a da régua ÷ 100).
    /// Os lances do radar (passes, desarmes, defesas...) só começaram a ser marcados no fim de 2026, então as notas
    /// ficavam baixas demais; o piso "infla" todo mundo sem mudar a ordem. 0 = sem piso.
    /// </summary>
    public const int Piso = 45;

    // Quanto por jogo, já com os pesos, vale nota 100.
    private static readonly double[] Reguas = [6, 10, 8, 10, 6];

    private static readonly Dictionary<string, double>[] PesosNaOrdem = [PesosAtaque, PesosTecnico, PesosTatico, PesosDefesa, PesosCriatividade];

    /// <summary>As notas do atleta (na ordem da Lista). null = ninguém tem lance desse atributo.</summary>
    public static int?[] Do(TelaEstatisticas tela, AtletaEstatistica a)
    {
        var notas = new int?[Lista.Count];
        for (var i = 0; i < notas.Length; i++)
        {
            var pesos = PesosNaOrdem[i];
            // Só os lances bons decidem se o atributo existe (cartão sozinho não dá nota de Tático)
            var existe = tela.Atletas.Any(x => pesos.Any(k => k.Value > 0 && x.Lance(k.Key) > 0));
            // ...e ele precisa ter jogo em que esses lances podiam ser marcados (quem só jogou no papel fica sem Defesa)
            if (!existe || pesos.Where(k => k.Value > 0).All(k => a.JogosDoLance(k.Key) == 0)) { notas[i] = null; continue; }

            var porJogo = Math.Max(0, pesos.Sum(p => a.PorJogo(p.Key) * p.Value));
            var daRegua = 100 * Math.Sqrt(Math.Min(1, porJogo / Reguas[i]));
            notas[i] = (int)Math.Round(Piso + (100 - Piso) * daRegua / 100);
        }
        return notas;
    }

    /// <summary>Média das notas que existem (a "nota geral" da carta). null = sem nota.</summary>
    public static int? Geral(int?[] notas) =>
        notas.Where(n => n is not null).Select(n => n!.Value).ToList() is { Count: > 0 } existem
            ? (int)Math.Round(existem.Average())
            : null;
}
