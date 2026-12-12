using System.Runtime.CompilerServices;

namespace SumulaCartolaProject.Models;

/// <summary>
/// A NOTA DA TEMPORADA da tabela de Gols (de 5 a 10, estilo site de estatística). É MISTA e COMPARADA AO GRUPO:
///   1. Desempenho por jogo (70%): soma de (lance × peso) ÷ jogos dele. Todos os lances dividem por todos os jogos
///      do período, então passes e desarmes (que só existem nas súmulas do app) valem na proporção dos jogos lance a
///      lance e ninguém sai ganhando ou perdendo por ter jogado mais no papel ou no app. Para quem jogou pouco não
///      ficar com nota extrema, entram 5 jogos "neutros" com a média da pelada. Esse número vira a POSIÇÃO dele no
///      grupo (0 = o pior da pelada, 1 = o melhor).
///   2. Temporada (30%): a soma de (lance × peso) no ano inteiro, comparada com o maior da pelada (1 = o maior).
///   Nota = 5 + 5 × (0,7 × desempenho + 0,3 × temporada), com uma casa.
/// Presença e vitórias NÃO entram (igual ao radar).
/// </summary>
public static class NotaDaTemporada
{
    public const double Base = 5.0;            // a nota de quem é o último em tudo
    public const double PesoDesempenho = 0.7;   // o resto (0,3) é a temporada
    public const int JogosNeutros = 5;          // a "proteção" para quem jogou pouco

    public static readonly IReadOnlyDictionary<string, double> Pesos = new Dictionary<string, double>
    {
        [LancesSumula.Gol] = 2.0,
        [LancesSumula.Assistencia] = 0.7,
        [LancesSumula.ChuteGol] = 0.15,
        [LancesSumula.PasseCerto] = 0.05,
        [LancesSumula.Desarme] = 0.25,
        [LancesSumula.Defesa] = 0.3,
        [LancesSumula.PasseErrado] = -0.1,
        [LancesSumula.FaltaCometida] = -0.15,
        [LancesSumula.GolContra] = -1.0,
        [LancesSumula.PenaltiCometido] = -0.6,
        [LancesSumula.PenaltiPerdido] = -0.7,
        [LancesSumula.Amarelo] = -0.4,
        [LancesSumula.Azul] = -0.6,
        [LancesSumula.Vermelho] = -1.5,
    };

    /// <summary>A nota (uma casa) do atleta, comparada aos outros da tela. null = sem jogo no período.</summary>
    public static double? Do(TelaEstatisticas tela, AtletaEstatistica a) =>
        DoGrupo(tela).TryGetValue(a.AtletaId, out var n) ? n : null;

    // As notas de todos saem de uma vez e ficam guardadas enquanto a tela (o objeto) existir
    private static readonly ConditionalWeakTable<TelaEstatisticas, Dictionary<Guid, double>> Guardadas = new();

    private static Dictionary<Guid, double> DoGrupo(TelaEstatisticas tela) => Guardadas.GetValue(tela, Calcular);

    /// <summary>Soma de (lance × peso) no período.</summary>
    private static double Pontos(AtletaEstatistica a) => Pesos.Sum(p => a.Lance(p.Key) * p.Value);

    private static Dictionary<Guid, double> Calcular(TelaEstatisticas tela)
    {
        var jogaram = tela.Atletas.Where(a => a.Jogos > 0).ToList();
        var notas = new Dictionary<Guid, double>();
        if (jogaram.Count == 0) return notas;

        // 1. Desempenho por jogo, com os jogos neutros (a média da pelada) para quem jogou pouco
        var mediaPelada = jogaram.Sum(Pontos) / jogaram.Sum(a => a.Jogos);
        var porJogo = jogaram.ToDictionary(a => a.AtletaId,
            a => (Pontos(a) + mediaPelada * JogosNeutros) / (a.Jogos + JogosNeutros));

        // 2. Temporada: o total do ano contra o maior da pelada
        var maiorTotal = jogaram.Max(a => Math.Max(0, Pontos(a)));

        var outros = Math.Max(1, jogaram.Count - 1);
        foreach (var a in jogaram)
        {
            var meu = porJogo[a.AtletaId];
            // Posição no grupo: quantos ficaram abaixo (empate conta meio)
            var abaixo = porJogo.Values.Count(v => v < meu - 1e-9);
            var empates = porJogo.Values.Count(v => Math.Abs(v - meu) <= 1e-9) - 1;
            var desempenho = jogaram.Count == 1 ? 0.5 : (abaixo + 0.5 * empates) / outros;
            var temporada = maiorTotal > 0 ? Math.Max(0, Pontos(a)) / maiorTotal : 0;

            var nota = Base + 5 * (PesoDesempenho * desempenho + (1 - PesoDesempenho) * temporada);
            notas[a.AtletaId] = Math.Round(Math.Clamp(nota, 3, 10), 1);
        }
        return notas;
    }

    /// <summary>A faixa de cor da nota (classe CSS): azul 9+, verde 8+, verde-claro 7+, amarelo 6,5+, laranja 6+, vermelho.</summary>
    public static string Faixa(double nota) => nota switch
    {
        >= 9 => "n9",
        >= 8 => "n8",
        >= 7 => "n7",
        >= 6.5 => "n65",
        >= 6 => "n6",
        _ => "n5",
    };

    /// <summary>
    /// Os resultados dos últimos jogos DELE no período (até <paramref name="quantos"/>), do mais antigo para o mais
    /// recente: 'V', 'E' ou 'D'. Sai das súmulas que a tela de estatísticas juntou (app + papel).
    /// </summary>
    public static List<char> Forma(TelaEstatisticas tela, Guid atletaId, int quantos = 5)
    {
        var lista = new List<char>();
        foreach (var j in tela.Jogos.OrderByDescending(j => j.DataHora ?? DateTimeOffset.MinValue))
        {
            var q = j.QuemJogou.FirstOrDefault(x => x.AtletaId == atletaId);
            if (q is null) continue;
            var dif = q.Lado == TimePelada.Vermelho ? j.PlacarVermelho - j.PlacarAmarelo : j.PlacarAmarelo - j.PlacarVermelho;
            lista.Add(dif > 0 ? 'V' : dif == 0 ? 'E' : 'D');
            if (lista.Count == quantos) break;
        }
        lista.Reverse();
        return lista;
    }
}
