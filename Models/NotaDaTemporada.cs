using System.Runtime.CompilerServices;

namespace SumulaCartolaProject.Models;

/// <summary>
/// A NOTA DA TEMPORADA da tabela de Gols (de 5 a 10, estilo site de estatística). É MISTA e COMPARADA AO GRUPO:
///   1. Desempenho por jogo (60%): soma de (lance × peso) ÷ jogos dele. Todos os lances dividem por todos os jogos
///      do período, então passes e desarmes (que só existem nas súmulas do app) valem na proporção dos jogos lance a
///      lance e ninguém sai ganhando ou perdendo por ter jogado mais no papel ou no app. Para quem jogou pouco não
///      ficar com nota extrema, entram jogos "neutros" com a média da pelada: METADE DA MÉDIA DE JOGOS do período
///      (no mínimo 5). Assim quem jogou poucos jogos fica perto da média até mostrar o contrário, e quem jogou muito
///      quase não muda. Esse número vira a POSIÇÃO dele no grupo (0 = o pior da pelada, 1 = o melhor).
///   2. Temporada (40%): a soma de (lance × peso) no ano inteiro, comparada com o maior da pelada (1 = o maior).
///   Nota = 5 + 5 × (0,6 × desempenho + 0,4 × temporada), com uma casa.
/// (Até 14/12/2026 eram 5 jogos neutros fixos e 70/30: quem jogou pouco e foi bem passava quem jogou muito.)
/// Presença e vitórias NÃO entram (igual ao radar).
/// </summary>
public static class NotaDaTemporada
{
    public const double Base = 5.0;            // a nota de quem é o último em tudo
    public const double PesoDesempenho = 0.6;   // o resto (0,4) é a temporada
    public const int MinimoDeJogosNeutros = 5;  // a "proteção" para quem jogou pouco: no mínimo 5 jogos neutros

    /// <summary>A colocação no grupo, de 0 a 1, suavizada para grupos pequenos: entra 1 "atleta médio" acima e 1
    /// abaixo de todo mundo. Com 2 goleiros, em vez de 1 e 0 (tudo ou nada) ficam 0,67 e 0,33; com 20 atletas,
    /// o melhor fica com 0,95. abaixo = quantos ficaram abaixo dele; empates contam meio.</summary>
    public static double Colocacao(int abaixo, int empates, int tamanhoDoGrupo) =>
        tamanhoDoGrupo <= 1 ? 0.5 : (abaixo + 0.5 * empates + 1) / (tamanhoDoGrupo + 1);

    /// <summary>Os jogos neutros do período: metade da média de jogos de quem jogou (no mínimo 5).</summary>
    public static int JogosNeutros(TelaEstatisticas tela)
    {
        var jogaram = tela.Atletas.Where(a => a.Jogos > 0).ToList();
        if (jogaram.Count == 0) return MinimoDeJogosNeutros;
        return Math.Max(MinimoDeJogosNeutros, (int)Math.Round(jogaram.Average(a => a.Jogos) / 2));
    }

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
        var neutros = JogosNeutros(tela);
        var mediaPelada = jogaram.Sum(Pontos) / jogaram.Sum(a => a.Jogos);
        var porJogo = jogaram.ToDictionary(a => a.AtletaId,
            a => (Pontos(a) + mediaPelada * neutros) / (a.Jogos + neutros));

        // 2. Temporada: o total do ano contra o maior da pelada
        var maiorTotal = jogaram.Max(a => Math.Max(0, Pontos(a)));

        foreach (var a in jogaram)
        {
            var meu = porJogo[a.AtletaId];
            // Posição no grupo: quantos ficaram abaixo (empate conta meio)
            var abaixo = porJogo.Values.Count(v => v < meu - 1e-9);
            var empates = porJogo.Values.Count(v => Math.Abs(v - meu) <= 1e-9) - 1;
            var desempenho = Colocacao(abaixo, empates, jogaram.Count);
            var temporada = maiorTotal > 0 ? Math.Max(0, Pontos(a)) / maiorTotal : 0;

            var nota = Base + 5 * (PesoDesempenho * desempenho + (1 - PesoDesempenho) * temporada);
            notas[a.AtletaId] = Math.Round(Math.Clamp(nota, 3, 10), 1);
        }
        return notas;
    }

    // =================================================================
    // A NOTA NA POSIÇÃO (o Top 5 por posição da retrospectiva). A nota de cima compara todo mundo com a pelada
    // inteira e o gol pesa muito: atacante e meia ficam sempre no alto, zagueiro e lateral embaixo. Esta compara
    // o atleta só com quem tem a mesma posição PRINCIPAL e usa os pesos da posição; para goleiro, zagueiro e
    // lateral entra também a defesa: os gols que o time dele sofreu por jogo (menos = melhor).
    //   Ataque e meio: 5 + 5 × (0,6 × desempenho + 0,4 × temporada)
    //   Defesa e gol:  5 + 5 × (0,4 × desempenho + 0,25 × temporada + 0,35 × gols sofridos)
    // Desempenho, temporada e gols sofridos são a posição dele DENTRO da posição (0 = o pior, 1 = o melhor),
    // com os mesmos jogos neutros da nota da temporada para quem jogou pouco.
    // =================================================================
    private static readonly Dictionary<string, double> Negativos = new()
    {
        [LancesSumula.PasseErrado] = -0.1,
        [LancesSumula.FaltaCometida] = -0.15,
        [LancesSumula.GolContra] = -1.0,
        [LancesSumula.PenaltiCometido] = -0.6,
        [LancesSumula.PenaltiPerdido] = -0.7,
        [LancesSumula.Amarelo] = -0.4,
        [LancesSumula.Azul] = -0.6,
        [LancesSumula.Vermelho] = -1.5,
    };

    private static Dictionary<string, double> ComNegativos(Dictionary<string, double> positivos)
    {
        foreach (var (k, v) in Negativos) positivos.TryAdd(k, v);
        return positivos;
    }

    public static readonly IReadOnlyDictionary<string, IReadOnlyDictionary<string, double>> PesosDaPosicao =
        new Dictionary<string, IReadOnlyDictionary<string, double>>
        {
            ["ATA"] = ComNegativos(new() { [LancesSumula.Gol] = 2.0, [LancesSumula.Assistencia] = 0.8, [LancesSumula.ChuteGol] = 0.15, [LancesSumula.PasseCerto] = 0.05, [LancesSumula.Desarme] = 0.1 }),
            ["MEI"] = ComNegativos(new() { [LancesSumula.Gol] = 1.5, [LancesSumula.Assistencia] = 1.2, [LancesSumula.ChuteGol] = 0.1, [LancesSumula.PasseCerto] = 0.1, [LancesSumula.Desarme] = 0.25 }),
            ["LAT"] = ComNegativos(new() { [LancesSumula.Gol] = 1.2, [LancesSumula.Assistencia] = 1.0, [LancesSumula.PasseCerto] = 0.08, [LancesSumula.Desarme] = 0.5, [LancesSumula.ChuteGol] = 0.05 }),
            ["ZAG"] = ComNegativos(new() { [LancesSumula.Gol] = 1.0, [LancesSumula.Assistencia] = 0.6, [LancesSumula.PasseCerto] = 0.06, [LancesSumula.Desarme] = 0.6 }),
            ["GOL"] = ComNegativos(new() { [LancesSumula.Defesa] = 0.6, [LancesSumula.Gol] = 1.0, [LancesSumula.Assistencia] = 0.6, [LancesSumula.PasseCerto] = 0.05 }),
        };

    private static bool Defensiva(string sigla) => sigla is "GOL" or "ZAG" or "LAT";

    /// <summary>
    /// A nota (uma casa) do atleta na posição (GOL, ZAG, LAT, MEI, ATA), comparada só com quem tem essa posição
    /// como principal (ele entra no grupo mesmo que a dele seja outra). null = sem jogo no período ou posição sem pesos.
    /// </summary>
    public static double? NaPosicao(TelaEstatisticas tela, AtletaEstatistica a, string sigla)
    {
        if (a.Jogos == 0 || !PesosDaPosicao.ContainsKey(sigla)) return null;
        var porPosicao = GuardadasNaPosicao.GetValue(tela, _ => new Dictionary<string, Dictionary<Guid, double>>());
        if (!porPosicao.TryGetValue(sigla, out var notas)) porPosicao[sigla] = notas = new();
        if (!notas.TryGetValue(a.AtletaId, out var nota)) notas[a.AtletaId] = nota = CalcularNaPosicao(tela, a, sigla);
        return nota;
    }

    private static readonly ConditionalWeakTable<TelaEstatisticas, Dictionary<string, Dictionary<Guid, double>>> GuardadasNaPosicao = new();
    private static readonly ConditionalWeakTable<TelaEstatisticas, Dictionary<Guid, (int Sofridos, int Jogos)>> GuardadosSofridos = new();

    /// <summary>Os gols que o time de cada atleta sofreu, somados, e em quantos jogos (das súmulas juntadas na tela).</summary>
    private static Dictionary<Guid, (int Sofridos, int Jogos)> Sofridos(TelaEstatisticas tela) => GuardadosSofridos.GetValue(tela, t =>
    {
        var r = new Dictionary<Guid, (int Sofridos, int Jogos)>();
        foreach (var j in t.Jogos)
            foreach (var q in j.QuemJogou)
            {
                var contra = q.Lado == TimePelada.Vermelho ? j.PlacarAmarelo : j.PlacarVermelho;
                var (s, n) = r.GetValueOrDefault(q.AtletaId);
                r[q.AtletaId] = (s + contra, n + 1);
            }
        return r;
    });

    private static double CalcularNaPosicao(TelaEstatisticas tela, AtletaEstatistica eu, string sigla)
    {
        var pesos = PesosDaPosicao[sigla];
        double PontosNa(AtletaEstatistica a) => pesos.Sum(p => a.Lance(p.Key) * p.Value);
        var grupo = tela.Atletas.Where(a => a.Jogos > 0 && PosicoesAtleta.Sigla(a.Posicoes.FirstOrDefault()) == sigla).ToList();
        if (!grupo.Any(a => a.AtletaId == eu.AtletaId)) grupo.Add(eu);

        // A posição no grupo (perto de 0 = o pior, perto de 1 = o melhor; suavizada em grupo pequeno); maiorMelhor = false para os gols sofridos
        double Lugar(Dictionary<Guid, double> valores, bool maiorMelhor = true)
        {
            if (valores.Count <= 1) return 0.5;
            var meu = valores[eu.AtletaId];
            var abaixo = valores.Values.Count(v => maiorMelhor ? v < meu - 1e-9 : v > meu + 1e-9);
            var empates = valores.Values.Count(v => Math.Abs(v - meu) <= 1e-9) - 1;
            return Colocacao(abaixo, empates, valores.Count);
        }

        var neutros = JogosNeutros(tela);
        var media = grupo.Sum(PontosNa) / Math.Max(1, grupo.Sum(a => a.Jogos));
        var porJogo = grupo.ToDictionary(a => a.AtletaId, a => (PontosNa(a) + media * neutros) / (a.Jogos + neutros));
        var maior = grupo.Max(a => Math.Max(0, PontosNa(a)));
        var desempenho = Lugar(porJogo);
        var temporada = maior > 0 ? Math.Max(0, PontosNa(eu)) / maior : 0;

        double nota;
        if (Defensiva(sigla))
        {
            var sofridos = Sofridos(tela);
            var comJogo = grupo.Where(a => sofridos.ContainsKey(a.AtletaId)).ToList();
            double defesa = 0.5;
            if (comJogo.Count > 1 && sofridos.ContainsKey(eu.AtletaId))
            {
                var mediaSofridos = comJogo.Sum(a => (double)sofridos[a.AtletaId].Sofridos) / comJogo.Sum(a => sofridos[a.AtletaId].Jogos);
                var porJogoSofridos = comJogo.ToDictionary(a => a.AtletaId,
                    a => (sofridos[a.AtletaId].Sofridos + mediaSofridos * neutros) / (sofridos[a.AtletaId].Jogos + neutros));
                defesa = Lugar(porJogoSofridos, maiorMelhor: false);
            }
            nota = Base + 5 * (0.4 * desempenho + 0.25 * temporada + 0.35 * defesa);
        }
        else nota = Base + 5 * (PesoDesempenho * desempenho + (1 - PesoDesempenho) * temporada);
        return Math.Round(Math.Clamp(nota, 3, 10), 1);
    }

    // =================================================================
    // A NOTA BÁSICA NA POSIÇÃO (só nos anos em que os lances finos começaram no meio do ano, como 2026: desarmes,
    // passes, faltas e defesas só existem nos últimos jogos e a nota de cima seria injusta com quem jogou desde o
    // começo). Conta só o que existe em TODOS os jogos: gols, vitórias, derrotas e cartões.
    //   Pontos = 2 × gols + 1 × vitórias − 1 × derrotas − 0,4 × amarelos − 0,6 × azuis − 1,5 × vermelhos
    //   Nota   = 5 + 5 × (0,35 × desempenho + 0,25 × temporada + 0,4 × presença), comparado só com quem tem a mesma
    //            posição principal e o mínimo de jogos (goleiro: todos que jogaram). Jogos neutros: metade da média de
    //            quem tem o mínimo. Presença = os jogos dele ÷ os de quem mais jogou no grupo: privilegia quem não
    //            abandona a pelada.
    // =================================================================
    public static readonly IReadOnlyDictionary<string, double> PesosBasicos = new Dictionary<string, double>
    {
        [LancesSumula.Gol] = 2.0,
        [LancesSumula.Amarelo] = -0.4,
        [LancesSumula.Azul] = -0.6,
        [LancesSumula.Vermelho] = -1.5,
    };
    public const double PesoVitoria = 1.0, PesoDerrota = -1.0;
    public const double BasicoDesempenho = 0.35, BasicoTemporada = 0.25, BasicoPresenca = 0.4;

    private static double PontosBasicos(AtletaEstatistica a) =>
        PesosBasicos.Sum(p => a.Lance(p.Key) * p.Value) + PesoVitoria * a.Vitorias + PesoDerrota * a.Derrotas;

    private static readonly ConditionalWeakTable<TelaEstatisticas, Dictionary<(string Sigla, int Min, Guid Id), double>> GuardadasBasicas = new();

    /// <summary>A nota básica (uma casa) do atleta na posição, com o mínimo de jogos. null = sem jogo no período.</summary>
    public static double? NaPosicaoBasica(TelaEstatisticas tela, AtletaEstatistica eu, string sigla, int minJogos)
    {
        if (eu.Jogos == 0) return null;
        var guardadas = GuardadasBasicas.GetValue(tela, _ => new());
        var chave = (sigla, minJogos, eu.AtletaId);
        if (guardadas.TryGetValue(chave, out var pronta)) return pronta;

        var grupo = tela.Atletas.Where(a => a.Jogos > 0 && (sigla == "GOL" || a.Jogos >= minJogos)
                                            && PosicoesAtleta.Sigla(a.Posicoes.FirstOrDefault()) == sigla).ToList();
        if (!grupo.Any(a => a.AtletaId == eu.AtletaId)) grupo.Add(eu);

        var comMinimo = tela.Atletas.Where(a => a.Jogos > 0 && a.Jogos >= minJogos).ToList();
        var neutros = comMinimo.Count == 0 ? MinimoDeJogosNeutros
            : Math.Max(MinimoDeJogosNeutros, (int)Math.Round(comMinimo.Average(a => a.Jogos) / 2));
        var media = grupo.Sum(PontosBasicos) / Math.Max(1, grupo.Sum(a => a.Jogos));
        var porJogo = grupo.ToDictionary(a => a.AtletaId, a => (PontosBasicos(a) + media * neutros) / (a.Jogos + neutros));
        var meu = porJogo[eu.AtletaId];
        var abaixo = porJogo.Values.Count(v => v < meu - 1e-9);
        var empates = porJogo.Values.Count(v => Math.Abs(v - meu) <= 1e-9) - 1;
        var desempenho = Colocacao(abaixo, empates, porJogo.Count);
        var maior = grupo.Max(a => Math.Max(0, PontosBasicos(a)));
        var temporada = maior > 0 ? Math.Max(0, PontosBasicos(eu)) / maior : 0;

        var presenca = (double)eu.Jogos / Math.Max(1, grupo.Max(a => a.Jogos));

        var nota = Math.Round(Math.Clamp(Base + 5 * (BasicoDesempenho * desempenho + BasicoTemporada * temporada + BasicoPresenca * presenca), 3, 10), 1);
        guardadas[chave] = nota;
        return nota;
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
