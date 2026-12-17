using System.Globalization;
using Newtonsoft.Json.Linq;

namespace SumulaCartolaProject.Models;

// =====================================================================
// A RETROSPECTIVA DA TEMPORADA (tela Gols, botão só do admin, 12/12/2026)
// As imagens de story com o resumo do ano: capa, craque, prêmios de ataque e de raça, votação da galera,
// sequências, duplas e rivalidades, curiosidades, recordes e o Cartola. Quem desenha é o wwwroot/js/cartao.js
// (tipo "retro", função corpoRetro); aqui só sai o QUE vai em cada imagem, em blocos (BlocoRetro).
// Os números saem das estatísticas da tela Gols (súmulas do app + de papel), da votação (migração 0014)
// e do Cartola (retrospectiva_cartola, migração 0015). Toda linha que fala de um atleta leva a foto dele.
// =====================================================================

/// <summary>
/// Um bloco de uma imagem da retrospectiva. Um tipo só para o JavaScript (os campos que não servem ficam null):
/// "numero" (o número grande), "grade" (quadradinhos), "barra" (Vermelho x Amarelo), "linhas" (com foto),
/// "placar" (a maior goleada) e "craque" (a foto grande).
/// </summary>
public sealed record BlocoRetro(
    string Tipo,
    string? Valor = null,
    string? Rotulo = null,
    string? Detalhe = null,
    int Colunas = 2,
    List<ItemRetro>? Itens = null,
    List<ParteRetro>? Partes = null,
    List<LinhaRetro>? Linhas = null,
    VagaNoCartao? Foto = null,
    int GolsA = 0,
    int GolsB = 0,
    List<MesRetro>? Meses = null,
    List<string>? Posicoes = null,          // "craque": o campo com as posições em que ele joga
    List<EixoNoCartao>? Radar = null,       // "craque": o radar dos atributos (como na tela de Estatísticas)
    List<ItemRetro>? Barras = null,
    string? Rotulo2 = null,
    List<double>? Tempo = null,             // "sequencia": onde cada jogo cai na linha do tempo (0 = começo do período, 1 = fim)
    List<string>? Eixo = null);             // "sequencia": os rótulos da linha do tempo (os meses, os dias ou os anos)                // "craque": o título do gráfico de barras        // "craque": os gols mês a mês (no resumo do mês: jogo a jogo), em barras

/// <summary>
/// Um quadro do calendário ("calendario"): o mês (ou o ano, no Geral), as vitórias de cada time, os empates e os gols.
/// Vencedor: "V" (Vermelho), "A" (Amarelo), "E" (empatado) ou null (sem jogos).
/// </summary>
public sealed record MesRetro(string Nome, int Vermelho, int Empates, int Amarelo, int GolsVermelho, int GolsAmarelo, string? Vencedor);

/// <summary>Um quadradinho: "32" / "jogos".</summary>
public sealed record ItemRetro(string Valor, string Rotulo, string? Cor = null);

/// <summary>Um pedaço da barra: o número e a cor (hex).</summary>
public sealed record ParteRetro(int Valor, string Cor, string? CorTexto = null);

/// <summary>
/// Uma linha: a(s) foto(s), a categoria em verde (vermelho se Ruim), o nome e o número à direita.
/// No canto da foto, o ícone: o desenho do lance (img/lances/<Lance>.webp), a medalha (img/medalhas/<Medalha>.webp)
/// ou o cartão da votação (Voto = a chave da categoria). Sem atleta (Fotos vazia): só o ícone no lugar da foto.
/// </summary>
/// <param name="Contra">Duas fotos com um "x" no meio (rivalidade) em vez de lado a lado (dupla).</param>
/// <param name="Sequencia">Os quadradinhos dos resultados: "V", "E" e "D" (ex.: "VVEVV").</param>
/// <param name="Posicao">O número da colocação à esquerda ("1"), na CorPosicao.</param>
/// <param name="Contagens">Na tabela de cartões: um cartãozinho na cor com o número de cada tipo, antes do total.</param>
public sealed record LinhaRetro(
    List<VagaNoCartao> Fotos, string Categoria, string Nome, string Valor, string Unidade,
    string? Lance = null, string? Medalha = null, string? Voto = null, bool Ruim = false, bool Contra = false,
    string? Sequencia = null, string? Posicao = null, string? CorPosicao = null, List<ParteRetro>? Contagens = null);

/// <summary>Uma imagem da retrospectiva, antes de virar cartão.</summary>
/// <param name="Chave">Para a lista de marcar/desmarcar ("capa", "craque"...).</param>
/// <param name="Nome">Na lista do admin.</param>
/// <param name="Chamada">A linha verde embaixo do título ("Prêmios · ataque").</param>
/// <param name="Titulo">O título grande.</param>
/// <param name="Observacao">Uma linha pequena no fim ("* só súmulas lance a lance").</param>
/// <param name="Campo">Em vez dos blocos: o campo com os jogadores (o desenho da escalação, "Seleção do ano").</param>
/// <param name="Destaque">Com o Campo: a linha amarela em cima do campo.</param>
public sealed record ImagemRetro(string Chave, string Nome, string Chamada, string Titulo, List<BlocoRetro> Blocos, string? Observacao = null,
    CampoNoCartao? Campo = null, string? Destaque = null)
{
    public bool TemConteudo => Blocos.Count > 0 || Campo is not null;
}

public static class CalculoDaRetrospectiva
{
    private static readonly CultureInfo Br = new("pt-BR");
    private const string Vermelho = "#E5484D", Amarelo = "#F5C518", Empate = "#3A4A43", TextoAmarelo = "#2A2205";
    private const string LanceALance = "* só súmulas lance a lance";

    /// <summary>
    /// Monta as imagens do período. tela = o período (ano ou geral); todas = todas as temporadas (para as estreias);
    /// premios = as vitórias na votação; medalhas = as conquistas de um atleta; cartola = a resposta da
    /// retrospectiva_cartola (null = sem a migração 0015). Imagem sem nada para mostrar fica de fora.
    /// paraVideo: o "Quem decidiu" leva também o campo e o radar de cada premiado (blocos "perfil", que só o vídeo desenha).
    /// </summary>
    public static List<ImagemRetro> Montar(TelaEstatisticas tela, int? ano, TelaEstatisticas? todas,
        IReadOnlyList<PremioDaVotacao> premios, Func<Guid, List<Conquista>>? medalhas, JObject? cartola, bool paraVideo = false)
    {
        var d = new Dados(tela, ano, todas);
        var imagens = new List<ImagemRetro?>
        {
            Capa(d), Calendario(d), Craque(d, premios, medalhas), Selecao(d),
        };
        imagens.AddRange(TopPorPosicao(d));
        imagens.AddRange(new[]
        {
            MelhorSequencia(d), MaisRegular(d), ReiDoClassico(d), Ataque(d, paraVideo), Raca(d), Votacao(d, premios), Sequencias(d),
            Duplas(d), Curiosidades(d), NumJogoSo(d), ForaDaCurva(d), JogoHistorico(d), MaiorGoleada(d), Cartola(d, cartola),
        });
        return imagens.Where(i => i is not null && i.TemConteudo).Select(i => i!).ToList();
    }

    // ---------------------------------------------------------------
    // Os dados de base: os jogos em ordem e o resultado de cada um para cada atleta
    // ---------------------------------------------------------------
    private sealed class Dados
    {
        public readonly TelaEstatisticas Tela;
        public readonly int? Ano;
        public readonly List<JogoEstatistica> Jogos;
        public readonly Dictionary<Guid, AtletaEstatistica> Atletas;
        /// <summary>Os jogos de cada atleta, em ordem: o jogo e a linha dele.</summary>
        public readonly Dictionary<Guid, List<(JogoEstatistica Jogo, QuemJogou Q)>> DoAtleta = new();
        public readonly int MinJogos;
        public readonly HashSet<Guid> Estreantes = new();
        /// <summary>O mês (1 a 12) no resumo do mês; null = o ano inteiro (ou o geral).</summary>
        public readonly int? Mes;
        /// <summary>"ano" ou "mês", para os textos ("no ano", "no mês").</summary>
        public string Unidade => Mes is null ? "ano" : "mês";

        public Dados(TelaEstatisticas tela, int? ano, TelaEstatisticas? todas, int? mes = null)
        {
            Tela = tela;
            Ano = ano;
            Mes = ano is null ? null : mes;
            Jogos = tela.Jogos.Where(j => j.QuemJogou.Count > 0 || j.PlacarVermelho + j.PlacarAmarelo > 0)
                .OrderBy(j => j.DataHora ?? DateTimeOffset.MinValue).ThenBy(j => j.Id).ToList();
            Atletas = tela.Atletas.GroupBy(a => a.AtletaId).ToDictionary(g => g.Key, g => g.First());
            foreach (var j in Jogos)
                foreach (var q in j.QuemJogou)
                {
                    if (!DoAtleta.TryGetValue(q.AtletaId, out var l)) DoAtleta[q.AtletaId] = l = new();
                    l.Add((j, q));
                }
            // Para média e aproveitamento: um mínimo de jogos (5, ou um quarto dos jogos do período)
            // (no mês: 2, ou metade dos jogos do mês)
            // (nos anos só com o básico, como 2026: 20 jogos no ano, para valer quem jogou o ano todo; o Top 5 e a seleção pedem 25)
            MinJogos = Mes is null
                ? (ano is { } esse && AnosSoComOBasico.Contains(esse) ? MinJogosDoAno : Math.Max(5, (int)Math.Round(Jogos.Count * 0.25)))
                : Math.Max(2, (int)Math.Round(Jogos.Count * 0.5));

            // Estreia: o primeiro jogo da vida (todas as temporadas) é deste ano
            if (ano is { } a && todas is not null)
            {
                var primeiro = new Dictionary<Guid, DateTimeOffset>();
                foreach (var j in todas.Jogos.Where(j => j.DataHora is not null))
                    foreach (var q in j.QuemJogou)
                        if (!primeiro.TryGetValue(q.AtletaId, out var p) || j.DataHora < p) primeiro[q.AtletaId] = j.DataHora!.Value;
                foreach (var (id, p) in primeiro)
                    if (p.ToLocalTime().Year == a && (Mes is null || p.ToLocalTime().Month == Mes) && DoAtleta.ContainsKey(id)) Estreantes.Add(id);
            }
        }

        public string Nome(Guid id, string? reserva = null) => Atletas.TryGetValue(id, out var a) ? a.Nome : reserva ?? "?";

        public VagaNoCartao Foto(Guid id, string? nome = null)
        {
            Atletas.TryGetValue(id, out var a);
            var n = a?.Nome ?? nome ?? "?";
            return CartaoCompartilhado.Vaga(n, a?.FotoUrl, PosicoesAtleta.Sigla(a?.Posicoes.FirstOrDefault()), null, null, null, false);
        }

        public List<VagaNoCartao> Fotos(params Guid[] ids) => ids.Select(i => Foto(i)).ToList();

        public IEnumerable<AtletaEstatistica> Jogaram => Atletas.Values.Where(a => a.Jogos > 0);
    }

    /// <summary>"V", "E" ou "D" do jogo para quem jogou nesse lado.</summary>
    private static char Resultado(JogoEstatistica j, string lado)
    {
        var (meu, outro) = lado == TimePelada.Amarelo ? (j.PlacarAmarelo, j.PlacarVermelho) : (j.PlacarVermelho, j.PlacarAmarelo);
        return meu > outro ? 'V' : meu < outro ? 'D' : 'E';
    }

    private static string Data(DateTimeOffset? d) => d is { } x ? x.ToLocalTime().ToString("dd/MM", Br) : "";
    private static string N(double v, string formato = "0.#") => v.ToString(formato, Br);
    private static string Primeiro(string nome) => CartaoCompartilhado.PrimeiroNome(nome);

    /// <summary>O maior valor (empate: mais jogos, depois o nome). Zero ou menos = ninguém.</summary>
    private static (AtletaEstatistica A, double V)? Melhor(IEnumerable<AtletaEstatistica> atletas, Func<AtletaEstatistica, double> valor,
        bool menor = false)
    {
        var lista = atletas.Select(a => (A: a, V: valor(a))).Where(x => menor || x.V > 0).ToList();
        if (lista.Count == 0) return null;
        var ordem = menor ? lista.OrderBy(x => x.V) : lista.OrderByDescending(x => x.V);
        var m = ordem.ThenByDescending(x => x.A.Jogos).ThenBy(x => x.A.Nome).First();
        return m;
    }

    private static LinhaRetro? Linha(Dados d, (AtletaEstatistica A, double V)? m, string categoria, Func<double, string> valor, string unidade,
        string? lance = null, string? medalha = null, bool ruim = false, string? nome = null, string? sequencia = null) =>
        m is { } x
            ? new LinhaRetro(d.Fotos(x.A.AtletaId), categoria, nome ?? x.A.Nome, valor(x.V), unidade, lance, medalha, null, ruim, false, sequencia)
            : null;

    private static BlocoRetro? Linhas(params LinhaRetro?[] linhas)
    {
        // Estatística em que ninguém fez nada (o número é zero) não aparece
        var l = linhas.Where(x => x is not null && x.Valor != "0").Select(x => x!).ToList();
        return l.Count == 0 ? null : new BlocoRetro("linhas", Linhas: l);
    }

    private static List<BlocoRetro> Blocos(params BlocoRetro?[] blocos) => blocos.Where(b => b is not null).Select(b => b!).ToList();

    private static string Periodo(Dados d) => d.Ano is { } a ? a.ToString() : "de todos os tempos";

    // ---------------------------------------------------------------
    // 1. Capa
    // ---------------------------------------------------------------
    private static ImagemRetro? Capa(Dados d)
    {
        if (d.Jogos.Count == 0) return null;
        var gols = d.Jogos.Sum(j => j.PlacarVermelho + j.PlacarAmarelo);
        var comLista = d.Jogos.Where(j => j.QuemJogou.Count > 0).ToList();
        var presentes = comLista.Count == 0 ? 0 : comLista.Average(j => j.QuemJogou.Count);
        var assist = d.Jogos.Sum(j => j.QuemJogou.Sum(q => q.Assistencias));
        var cartoes = d.Jogos.Sum(j => j.QuemJogou.Sum(q => q.Amarelos + q.Azuis + q.Vermelhos));
        int vv = d.Jogos.Count(j => j.PlacarVermelho > j.PlacarAmarelo), va = d.Jogos.Count(j => j.PlacarAmarelo > j.PlacarVermelho);
        var em = d.Jogos.Count - vv - va;
        int gv = d.Jogos.Sum(j => j.PlacarVermelho), ga = d.Jogos.Sum(j => j.PlacarAmarelo);

        var itens = new List<ItemRetro>
        {
            new(d.Jogos.Count.ToString(), "jogos"),
            new(d.DoAtleta.Count.ToString(), "atletas"),
            new(N(presentes, "0.#"), "média de presentes"),
            new(assist.ToString(), "assistências"),
            new(cartoes.ToString(), "cartões"),
        };
        if (d.Ano is not null) itens.Add(new(d.Estreantes.Count.ToString(), "estreias"));
        else itens.Add(new(N(d.Jogos.Count == 0 ? 0 : (double)assist / d.Jogos.Count, "0.#"), "assist. por jogo"));

        var titulo = d.Mes is { } mesDaCapa ? $"{NomeDoMes(mesDaCapa)} {d.Ano}" : d.Ano is { } a ? $"Temporada {a}" : "Todas as temporadas";
        return new ImagemRetro("capa", "Capa", d.Mes is null ? "Retrospectiva" : "Resumo do mês", titulo, Blocos(
            new BlocoRetro("numero", gols.ToString(), "gols", $"{N(d.Jogos.Count == 0 ? 0 : (double)gols / d.Jogos.Count, "0.0")} por jogo"),
            new BlocoRetro("grade", Colunas: 3, Itens: itens),
            new BlocoRetro("barra", Rotulo: "Vitórias · Vermelho x Amarelo",
                Partes: [new(vv, Vermelho), new(em, Empate), new(va, Amarelo, TextoAmarelo)]),
            new BlocoRetro("barra", Rotulo: "Gols · Vermelho x Amarelo",
                Partes: [new(gv, Vermelho), new(ga, Amarelo, TextoAmarelo)])));
    }

    // ---------------------------------------------------------------
    // 2. O ano mês a mês (Geral: ano a ano): quem ganhou cada mês, Vermelho x Amarelo
    // Ganha o mês quem tem mais vitórias nele; vitórias iguais = mês empatado.
    // ---------------------------------------------------------------
    private static ImagemRetro? Calendario(Dados d)
    {
        var comData = d.Jogos.Where(j => j.DataHora is not null).ToList();
        if (comData.Count == 0) return null;

        MesRetro Quadro(string nome, List<JogoEstatistica> jogos)
        {
            int v = jogos.Count(j => j.PlacarVermelho > j.PlacarAmarelo), a = jogos.Count(j => j.PlacarAmarelo > j.PlacarVermelho);
            var vencedor = jogos.Count == 0 ? null : v > a ? "V" : a > v ? "A" : "E";
            return new MesRetro(nome, v, jogos.Count - v - a, a, jogos.Sum(j => j.PlacarVermelho), jogos.Sum(j => j.PlacarAmarelo), vencedor);
        }

        List<MesRetro> quadros;
        string unidade, unidades;
        if (d.Ano is not null)
        {
            unidade = "mês"; unidades = "meses";
            quadros = Enumerable.Range(1, 12).Select(m =>
            {
                var nome = Br.DateTimeFormat.GetAbbreviatedMonthName(m).TrimEnd('.');
                return Quadro(char.ToUpper(nome[0]) + nome[1..], comData.Where(j => j.DataHora!.Value.ToLocalTime().Month == m).ToList());
            }).ToList();
        }
        else
        {
            unidade = "ano"; unidades = "anos";
            quadros = comData.GroupBy(j => j.DataHora!.Value.ToLocalTime().Year).OrderBy(g => g.Key)
                .Select(g => Quadro(g.Key.ToString(), g.ToList())).ToList();
        }

        int vv = d.Jogos.Count(j => j.PlacarVermelho > j.PlacarAmarelo), va = d.Jogos.Count(j => j.PlacarAmarelo > j.PlacarVermelho);
        int mv = quadros.Count(q => q.Vencedor == "V"), ma = quadros.Count(q => q.Vencedor == "A"), me = quadros.Count(q => q.Vencedor == "E");

        // O melhor mês de cada time: mais vitórias (empate: o saldo de vitórias sobre o outro)
        ItemRetro Melhor(string lado, string nome, string corTexto)
        {
            var m = quadros.Where(q => q.Vencedor is not null)
                .Select(q => (Q: q, V: lado == "V" ? q.Vermelho : q.Amarelo, O: lado == "V" ? q.Amarelo : q.Vermelho))
                .Where(x => x.V > 0).OrderByDescending(x => x.V).ThenByDescending(x => x.V - x.O).FirstOrDefault();
            return m.Q is null
                ? new ItemRetro("—", $"melhor do {nome}")
                : new ItemRetro(m.Q.Nome, $"melhor do {nome} · {m.V}V", corTexto);
        }

        return new ImagemRetro("calendario", d.Ano is null ? "Ano a ano" : "O ano mês a mês", "Vermelho x Amarelo",
            d.Ano is null ? "Ano a ano" : "O ano mês a mês", Blocos(
                new BlocoRetro("duelo", Valor: (d.Jogos.Count - vv - va).ToString(), Rotulo: "empates", GolsA: vv, GolsB: va),
                new BlocoRetro("calendario", Colunas: quadros.Count > 12 ? 4 : 3, Meses: quadros),
                new BlocoRetro("grade", Colunas: 3, Itens:
                [
                    new($"{mv} × {ma}", $"{unidades} ganhos{(me > 0 ? $" · {me} {(me == 1 ? "empatado" : "empatados")}" : "")}"),
                    Melhor("V", "Vermelho", "#FF6B70"),
                    Melhor("A", "Amarelo", Amarelo),
                ])),
            "Ganha o " + unidade + " quem tem mais vitórias nele");
    }

    // ---------------------------------------------------------------
    // 3. O craque da temporada: a melhor nota (com o mínimo de jogos)
    // ---------------------------------------------------------------
    private static ImagemRetro? Craque(Dados d, IReadOnlyList<PremioDaVotacao> premios, Func<Guid, List<Conquista>>? medalhas)
    {
        var candidatos = d.Jogaram.Where(a => a.Jogos >= d.MinJogos).ToList();
        if (candidatos.Count == 0) candidatos = d.Jogaram.ToList();
        // Como no futebol: o craque do ano é quem fez mais gols. Empate: a melhor nota, depois quem jogou menos.
        var c = candidatos.Select(a => (A: a, Nota: NotaDaTemporada.Do(d.Tela, a) ?? 0))
            .OrderByDescending(x => x.A.Lance(LancesSumula.Gol)).ThenByDescending(x => x.Nota)
            .ThenBy(x => x.A.Jogos).ThenBy(x => x.A.Nome).FirstOrDefault();
        if (c.A is null) return null;
        var a = c.A;
        var gols = a.Lance(LancesSumula.Gol);
        var seq = MaiorSequencia(d, a.AtletaId, x => x.Q.Gols > 0);

        // Embaixo do nome: a posição, a nota, as medalhas do período e as vezes que foi o craque da galera
        // (no subtítulo, para sobrar lugar para o campo, o radar e o gráfico)
        var doAno = medalhas is null ? new List<Conquista>()
            : medalhas(a.AtletaId).Where(m => m.ConquistadaEm is { } dia && NoDia(d, dia)).ToList();
        var craqueDaGalera = premios.Count(p => p.AtletaId == a.AtletaId && p.Categoria == "craque" && NoPeriodo(d, p.DataHora));
        var sub = string.Join(" · ", new[]
        {
            NomeDaPosicao(PosicoesAtleta.Sigla(a.Posicoes.FirstOrDefault())),
            c.Nota > 0 ? $"Nota {N(c.Nota, "0.0")}" : null,
            doAno.Count > 0 ? $"{doAno.Count} {(doAno.Count == 1 ? "medalha" : "medalhas")}" : null,
            craqueDaGalera > 0 ? $"craque da galera {craqueDaGalera}×" : null,
        }.Where(s => !string.IsNullOrEmpty(s)));

        // O campo com as posições dele e o radar dos atributos (os mesmos da tela de Estatísticas)
        var notas = AtributosDoAtleta.Do(d.Tela, a);
        var radar = AtributosDoAtleta.Lista.Select((x, i) => new EixoNoCartao(x.Sigla, x.Nome, notas[i])).ToList();
        var posicoes = a.Posicoes.Where(p => PosicoesAtleta.Sigla(p) is not ("" or "TEC")).Select(PosicoesAtleta.Sigla).Distinct().ToList();

        var nomeCraque = d.Mes is null ? "O craque da temporada" : "O craque do mês";
        return new ImagemRetro("craque", nomeCraque, nomeCraque, Primeiro(a.Nome), Blocos(
            new BlocoRetro("craque", a.Nome, sub, Foto: d.Foto(a.AtletaId), Colunas: 6, Posicoes: posicoes, Radar: radar,
                Barras: GolsNoTempo(d, a.AtletaId), Rotulo2: d.Mes is null ? "Gols por mês" : "Gols por jogo", Itens:
            [
                new(gols.ToString(), "gols", "#19C98A"),
                new(a.Lance(LancesSumula.Assistencia).ToString(), "assist."),
                new(a.Jogos.ToString(), "jogos"),
                new($"{a.Aproveitamento}%", "aprov."),
                new(N(a.Jogos == 0 ? 0 : (double)gols / a.Jogos, "0.00"), "por jogo"),
                new(seq.ToString(), "seguidos com gol"),
            ])));
    }

    /// <summary>
    /// Os gols do atleta no tempo, para o gráfico de barras: no ano, mês a mês (de janeiro até o último mês com jogo);
    /// no resumo do mês, jogo a jogo dele (a data embaixo).
    /// </summary>
    private static List<ItemRetro> GolsNoTempo(Dados d, Guid id)
    {
        var dele = d.DoAtleta.GetValueOrDefault(id) ?? new();
        if (d.Mes is not null)
            return dele.Select(x => new ItemRetro(x.Q.Gols.ToString(), Data(x.Jogo.DataHora))).ToList();
        var ultimo = d.Jogos.Where(j => j.DataHora is not null).Select(j => j.DataHora!.Value.ToLocalTime().Month).DefaultIfEmpty(0).Max();
        return Enumerable.Range(1, ultimo).Select(m => new ItemRetro(
            dele.Where(x => x.Jogo.DataHora is { } q && q.ToLocalTime().Month == m).Sum(x => x.Q.Gols).ToString(),
            NomeDoMes(m)[..3].ToUpperInvariant())).ToList();
    }

    /// <summary>Quem fez mais gols, com o mesmo desempate do craque (a melhor nota, depois quem jogou menos).</summary>
    private static (AtletaEstatistica A, double V)? Artilheiro(Dados d)
    {
        var a = d.Jogaram.Where(x => x.Lance(LancesSumula.Gol) > 0)
            .OrderByDescending(x => x.Lance(LancesSumula.Gol)).ThenByDescending(x => NotaDaTemporada.Do(d.Tela, x) ?? 0)
            .ThenBy(x => x.Jogos).ThenBy(x => x.Nome).FirstOrDefault();
        return a is null ? null : (a, a.Lance(LancesSumula.Gol));
    }

    // ---------------------------------------------------------------
    // Top 5 por posição: os de maior NOTA NA POSIÇÃO (NotaDaTemporada.NaPosicao: comparado só com quem joga na
    // mesma posição, com os pesos dela e, na defesa, os gols sofridos). Cada um entra pela posição PRINCIPAL (a primeira do
    // cadastro, Admin › Editar atleta); a posição que ficar com menos de 5 é completada por quem tem ela como
    // secundária e depois como terciária e ainda não entrou em nenhuma lista. Ninguém aparece em duas listas.
    // Só quem jogou o mínimo de jogos. Uma imagem por posição.
    // ---------------------------------------------------------------
    private static readonly (string Sigla, string Plural)[] PosicoesDoTop =
        [("GOL", "Goleiros"), ("ZAG", "Zagueiros"), ("LAT", "Laterais"), ("MEI", "Meias"), ("ATA", "Atacantes")];

    // Os anos em que desarmes, passes, faltas e defesas só começaram a ser marcados no fim do ano: neles o Top 5 e a
    // seleção usam a NOTA BÁSICA (NotaDaTemporada.NaPosicaoBasica: gols, vitórias, derrotas, cartões e presença), pedem um
    // mínimo de 25 jogos e, nos goleiros, quem mais jogou vem primeiro. Assim quem jogou desde o começo do ano não
    // perde para quem só jogou depois que os lances finos passaram a contar.
    private static readonly HashSet<int> AnosSoComOBasico = [2026];
    private const int MinJogosDoBasico = 25;
    /// <summary>O mínimo de jogos das outras imagens (craque, médias, pé quente, pé frio...) nesses anos.</summary>
    private const int MinJogosDoAno = 20;
    private static bool SoOBasico(Dados d) => d.Mes is null && d.Ano is { } a && AnosSoComOBasico.Contains(a);
    private static int MinJogosDoTop(Dados d) => SoOBasico(d) ? MinJogosDoBasico : d.MinJogos;

    private static double NotaNaPosicao(Dados d, AtletaEstatistica a, string sigla) =>
        (SoOBasico(d) ? NotaDaTemporada.NaPosicaoBasica(d.Tela, a, sigla, MinJogosDoBasico) : NotaDaTemporada.NaPosicao(d.Tela, a, sigla)) ?? 0;

    /// <summary>A ordem dentro de uma lista do Top 5: a maior nota (no básico, o goleiro que mais jogou) primeiro.</summary>
    private static IEnumerable<(AtletaEstatistica A, double Nota, int Nivel)> Ordem(Dados d, string sigla,
        IEnumerable<(AtletaEstatistica A, double Nota, int Nivel)> lista) =>
        sigla == "GOL" && SoOBasico(d)
            ? lista.OrderByDescending(x => x.A.Jogos).ThenByDescending(x => x.Nota).ThenBy(x => x.A.Nome)
            : lista.OrderByDescending(x => x.Nota).ThenByDescending(x => x.A.Jogos).ThenBy(x => x.A.Nome);

    /// <summary>As listas do Top 5 de cada posição (GOL, ZAG, LAT, MEI, ATA), já em ordem. A seleção sai daqui.</summary>
    private static Dictionary<string, List<(AtletaEstatistica A, double Nota, int Nivel)>> ListasDoTop(Dados d)
    {
        var minimo = MinJogosDoTop(d);
        // Os candidatos com as posições em ordem (até 3; técnico não conta).
        // O mínimo de jogos não vale para goleiro (são poucos): para a lista de goleiros basta ter jogado
        var candidatos = d.Jogaram.Where(a => a.Jogos > 0)
            .Select(a => (A: a, Pos: a.Posicoes.Select(PosicoesAtleta.Sigla).Where(s => s != "" && s != "TEC").Distinct().Take(3).ToList()))
            .Where(x => x.Pos.Count > 0).ToList();
        var listas = PosicoesDoTop.ToDictionary(p => p.Sigla, _ => new List<(AtletaEstatistica A, double Nota, int Nivel)>());
        var usados = new HashSet<Guid>();
        // 1º a principal de todos; depois a secundária e a terciária só completam as listas que não chegaram a 5.
        // Em cada posição, os de maior nota naquela posição primeiro
        for (var nivel = 0; nivel < 3; nivel++)
            foreach (var (sigla, _) in PosicoesDoTop)
            {
                var l = listas[sigla];
                var daVez = Ordem(d, sigla, candidatos
                        .Where(x => !usados.Contains(x.A.AtletaId) && x.Pos.Count > nivel && x.Pos[nivel] == sigla
                                    && (sigla == "GOL" || x.A.Jogos >= minimo))
                        .Select(x => (x.A, Nota: NotaNaPosicao(d, x.A, sigla), Nivel: nivel)))
                    .Take(Math.Max(0, 5 - l.Count)).ToList();
                foreach (var x in daVez)
                {
                    l.Add(x);
                    usados.Add(x.A.AtletaId);
                }
            }
        return listas.ToDictionary(kv => kv.Key, kv => Ordem(d, kv.Key, kv.Value).ToList());
    }

    private static IEnumerable<ImagemRetro?> TopPorPosicao(Dados d)
    {
        var cores = new[] { "#F5C518", "#C9D4CE", "#C98A4B" };
        var listas = ListasDoTop(d);
        var basico = SoOBasico(d);

        // Os gols que o time sofreu por jogo, com ele em campo (a defesa: goleiro, zagueiro, lateral)
        string SofridosPorJogo(Guid id)
        {
            var jogos = d.DoAtleta.GetValueOrDefault(id) ?? new();
            if (jogos.Count == 0) return "";
            var sofridos = jogos.Sum(x => x.Q.Lado == TimePelada.Vermelho ? x.Jogo.PlacarAmarelo : x.Jogo.PlacarVermelho);
            return $" · {N((double)sofridos / jogos.Count, "0.0")} sofridos/jogo";
        }

        string[] nomesDoNivel = ["", "2ª posição · ", "3ª posição · "];
        foreach (var (sigla, plural) in PosicoesDoTop)
        {
            var top = listas[sigla];
            if (top.Count == 0) continue;
            var linhas = top.Select((x, i) =>
            {
                var a = x.A;
                string Lance(string chave, string nome) => $"{a.Lance(chave)} {nome}";
                // O número que mais diz da posição embaixo do nome
                // No básico (2026): só o que a nota conta, igual para todas as posições
                var detalhe = basico
                    ? $"{a.Jogos} jogos · {Lance(LancesSumula.Gol, "gols")} · {a.Vitorias}V {a.Empates}E {a.Derrotas}D"
                    : sigla switch
                {
                    "GOL" => $"{a.Jogos} jogos · {Lance(LancesSumula.Defesa, "defesas")}{SofridosPorJogo(a.AtletaId)}",
                    "ZAG" or "LAT" => $"{a.Jogos} jogos · {Lance(LancesSumula.Desarme, "desarmes")}{SofridosPorJogo(a.AtletaId)}",
                    _ => $"{a.Jogos} jogos · {Lance(LancesSumula.Gol, "gols")} · {Lance(LancesSumula.Assistencia, "assist.")}",
                };
                // Quem entrou pela secundária ou terciária: avisa na linha
                detalhe = nomesDoNivel[x.Nivel] + detalhe;
                return new LinhaRetro(d.Fotos(a.AtletaId), detalhe, a.Nome, N(x.Nota, "0.0"), "nota na posição",
                    Posicao: (i + 1).ToString(), CorPosicao: i < 3 ? cores[i] : null);
            }).ToList();
            yield return new ImagemRetro($"top-{sigla.ToLowerInvariant()}", $"Top 5 · {plural}", $"Os melhores do {d.Unidade} · por posição",
                $"Top {top.Count} · {plural}", [new BlocoRetro("linhas", Linhas: linhas)], (top.Any(x => x.Nivel > 0) ? "pela posição principal, completado pela 2ª e 3ª" : "pela posição principal")
                    + (sigla == "GOL" ? (basico ? " · todos que jogaram · quem mais jogou primeiro" : " · todos que jogaram")
                        : $" · mín. {MinJogosDoTop(d)} jogos" + (basico ? " · gols, vitórias, derrotas, cartões e presença" : "")));
        }
    }

    // ---------------------------------------------------------------
    // Melhor sequência: as maiores sequências do período (gols, vitórias, invencibilidade e presença). Cada uma com
    // a linha do dono e, embaixo, a LINHA DO TEMPO do período: um traço por jogo dele na data em que foi (cor = o que
    // aconteceu) e a sequência marcada em amarelo, com as datas do começo e do fim.
    // Bloco "sequencia": Linhas = [o dono], Itens = os jogos (Valor = a data, Cor = "G"/"N" ou "V"/"E"/"D"),
    // Tempo = a posição de cada jogo, Eixo = os rótulos, GolsA/GolsB = o começo e o tamanho da sequência,
    // Detalhe = "gols", "resultados" ou "presenca" (para a legenda).
    // ---------------------------------------------------------------
    private static ImagemRetro? MelhorSequencia(Dados d)
    {
        var comData = d.Jogos.Where(j => j.DataHora is not null).Select(j => j.DataHora!.Value.ToLocalTime().DateTime).ToList();
        if (comData.Count == 0) return null;

        // O período da linha do tempo: o ano (meses), o mês (dias) ou, no Geral, do primeiro ao último ano
        DateTime ini, fim;
        List<string> eixo;
        if (d.Ano is { } ano && d.Mes is { } mes)
        {
            ini = new DateTime(ano, mes, 1); fim = ini.AddMonths(1);
            eixo = [.. Enumerable.Range(0, 5).Select(k => (1 + k * 7).ToString())];
        }
        else if (d.Ano is { } a)
        {
            ini = new DateTime(a, 1, 1); fim = ini.AddYears(1);
            eixo = [.. Enumerable.Range(1, 12).Select(m => Br.DateTimeFormat.GetAbbreviatedMonthName(m).TrimEnd('.').ToUpperInvariant())];
        }
        else
        {
            var de = comData.Min().Year; var ate = comData.Max().Year;
            ini = new DateTime(de, 1, 1); fim = new DateTime(ate + 1, 1, 1);
            eixo = [.. Enumerable.Range(de, ate - de + 1).Select(x => x.ToString())];
        }
        double Onde(JogoEstatistica j) => j.DataHora is { } x
            ? Math.Clamp((x.ToLocalTime().DateTime - ini).TotalDays / (fim - ini).TotalDays, 0, 1) : 0;

        var blocos = new List<BlocoRetro>();
        void Secao(string categoria, string? lance, string? medalha, Guid id, List<JogoEstatistica> jogos, Func<JogoEstatistica, char> letra,
            int inicio, int tamanho, string tipo, string unidade)
        {
            var linha = new LinhaRetro(d.Fotos(id), categoria, d.Nome(id), tamanho.ToString(), unidade, Lance: lance, Medalha: medalha);
            blocos.Add(new BlocoRetro("sequencia", Detalhe: tipo, Linhas: [linha], GolsA: inicio, GolsB: tamanho, Eixo: eixo,
                Itens: jogos.Select(j => new ItemRetro(Data(j.DataHora), "", letra(j).ToString())).ToList(),
                Tempo: jogos.Select(Onde).ToList()));
        }

        // A maior sequência nos jogos dele (empate: a que começou antes, depois o nome)
        (Guid Id, int Inicio, int Tamanho)? Maior(Func<(JogoEstatistica Jogo, QuemJogou Q), bool> vale)
        {
            var m = d.DoAtleta.Select(x => (Id: x.Key, T: MaiorTrecho(d, x.Key, vale)))
                .Where(x => x.T.Tamanho >= 2)
                .OrderByDescending(x => x.T.Tamanho).ThenBy(x => d.DoAtleta[x.Id][x.T.Inicio].Jogo.DataHora).ThenBy(x => d.Nome(x.Id))
                .FirstOrDefault();
            return m.Id == Guid.Empty ? null : (m.Id, m.T.Inicio, m.T.Tamanho);
        }
        List<JogoEstatistica> JogosDe(Guid id) => d.DoAtleta[id].Select(x => x.Jogo).ToList();
        Func<JogoEstatistica, char> ResultadoDe(Guid id) => j => Resultado(j, j.QuemJogou.First(q => q.AtletaId == id).Lado);
        IEnumerable<(JogoEstatistica Jogo, QuemJogou Q)> Trecho(Guid id, int i, int n) => d.DoAtleta[id].Skip(i).Take(n);

        if (Maior(x => x.Q.Gols > 0) is { } g)
        {
            var gols = Trecho(g.Id, g.Inicio, g.Tamanho).Sum(x => x.Q.Gols);
            Secao("Jogos seguidos marcando", "gol", null, g.Id, JogosDe(g.Id),
                j => j.QuemJogou.First(q => q.AtletaId == g.Id).Gols > 0 ? 'G' : 'N', g.Inicio, g.Tamanho, "gols",
                $"jogos · {gols} {(gols == 1 ? "gol" : "gols")}");
        }
        var v = Maior(x => Resultado(x.Jogo, x.Q.Lado) == 'V');
        if (v is { } vv)
            Secao("Vitórias seguidas", null, "vencedor", vv.Id, JogosDe(vv.Id), ResultadoDe(vv.Id), vv.Inicio, vv.Tamanho, "resultados", "vitórias");
        // Invicto: só se for maior que a de vitórias (teve empate no meio; senão é a mesma história)
        if (Maior(x => Resultado(x.Jogo, x.Q.Lado) != 'D') is { } inv && inv.Tamanho > (v?.Tamanho ?? 0))
        {
            var t = Trecho(inv.Id, inv.Inicio, inv.Tamanho).Select(x => Resultado(x.Jogo, x.Q.Lado)).ToList();
            Secao("Invicto", null, "invicto", inv.Id, JogosDe(inv.Id), ResultadoDe(inv.Id), inv.Inicio, inv.Tamanho, "resultados",
                $"sem perder · {t.Count(c => c == 'V')}V {t.Count(c => c == 'E')}E");
        }

        // Presença: os jogos SEGUIDOS DA PELADA (todos os do período) em que ele esteve; a linha mostra todos os jogos
        var presenca = d.DoAtleta.Keys.Select(id =>
        {
            int melhor = 0, inicio = 0, atual = 0;
            for (var i = 0; i < d.Jogos.Count; i++)
            {
                atual = d.Jogos[i].QuemJogou.Any(q => q.AtletaId == id) ? atual + 1 : 0;
                if (atual > melhor) { melhor = atual; inicio = i - atual + 1; }
            }
            return (Id: id, Tamanho: melhor, Inicio: inicio);
        }).Where(x => x.Tamanho >= 3)
            .OrderByDescending(x => x.Tamanho).ThenBy(x => x.Inicio).ThenBy(x => d.Nome(x.Id)).FirstOrDefault();
        if (presenca.Id != Guid.Empty)
            Secao("Sem faltar", null, "presenca", presenca.Id, d.Jogos,
                j => j.QuemJogou.Any(q => q.AtletaId == presenca.Id) ? 'G' : 'N', presenca.Inicio, presenca.Tamanho, "presenca",
                presenca.Tamanho == d.Jogos.Count ? "jogos · todos!" : "jogos seguidos");

        if (blocos.Count == 0) return null;
        return new ImagemRetro("melhor-sequencia", "Melhor sequência", $"As maiores do {d.Unidade}", "Melhor sequência", blocos,
            "cada traço é um jogo, na data em que foi · amarelo = a sequência");
    }

    // ---------------------------------------------------------------
    // Mais regular: quem mais esteve presente (a % dos jogos do período) e os meses sem faltar nenhuma vez.
    // ---------------------------------------------------------------
    private static ImagemRetro? MaisRegular(Dados d)
    {
        if (d.Jogos.Count < 2) return null;
        var porMes = d.Jogos.Where(j => j.DataHora is not null)
            .GroupBy(j => (j.DataHora!.Value.ToLocalTime().Year, j.DataHora!.Value.ToLocalTime().Month))
            .ToDictionary(g => g.Key, g => g.Select(j => j.Id).ToHashSet());
        var cores = new[] { "#F5C518", "#C9D4CE", "#C98A4B" };
        var top = d.DoAtleta.Select(x =>
            {
                var meus = x.Value.Select(y => y.Jogo.Id).ToHashSet();
                var mesesCheios = porMes.Count(m => m.Value.IsSubsetOf(meus));
                return (Id: x.Key, Jogos: meus.Count, Meses: mesesCheios);
            })
            .OrderByDescending(x => x.Jogos).ThenByDescending(x => x.Meses).ThenBy(x => d.Nome(x.Id)).Take(5).ToList();
        if (top.Count == 0) return null;
        var linhas = top.Select((x, i) => new LinhaRetro(d.Fotos(x.Id),
            x.Meses == 0 ? "faltou em todos os meses" : $"{x.Meses} {(x.Meses == 1 ? "mês" : "meses")} sem faltar",
            d.Nome(x.Id), $"{Math.Round(100.0 * x.Jogos / d.Jogos.Count)}%", $"{x.Jogos} de {d.Jogos.Count} jogos",
            Posicao: (i + 1).ToString(), CorPosicao: i < 3 ? cores[i] : null, Medalha: i == 0 ? "presenca" : null)).ToList();
        return new ImagemRetro("mais-regular", "Mais regular", "Quem nunca falta", "Mais regular", [new BlocoRetro("linhas", Linhas: linhas)],
            $"{porMes.Count} meses com jogo no {d.Unidade}");
    }

    // ---------------------------------------------------------------
    // Rei do clássico: quem mais fez gols jogando pelo Vermelho e pelo Amarelo (os 3 de cada lado)
    // ---------------------------------------------------------------
    private static ImagemRetro? ReiDoClassico(Dados d)
    {
        var linhas = new List<LinhaRetro>();
        foreach (var (lado, nome, corDoLado) in new[] { (TimePelada.Vermelho, "Vermelho", Vermelho), (TimePelada.Amarelo, "Amarelo", Amarelo) })
        {
            var top = d.DoAtleta.Select(x => (Id: x.Key, Gols: x.Value.Where(y => y.Q.Lado == lado).Sum(y => y.Q.Gols),
                    Jogos: x.Value.Count(y => y.Q.Lado == lado)))
                .Where(x => x.Gols > 0).OrderByDescending(x => x.Gols).ThenBy(x => x.Jogos).ThenBy(x => d.Nome(x.Id)).Take(3).ToList();
            linhas.AddRange(top.Select((x, i) => new LinhaRetro(d.Fotos(x.Id), $"Pelo {nome} · {x.Jogos} jogos", d.Nome(x.Id),
                x.Gols.ToString(), "gols", Lance: "gol", Posicao: (i + 1).ToString(), CorPosicao: corDoLado)));
        }
        if (linhas.Count == 0) return null;
        return new ImagemRetro("rei-do-classico", "Rei do clássico", "Quem mais marcou por cada time", "Rei do clássico",
            [new BlocoRetro("linhas", Linhas: linhas)]);
    }

    // ---------------------------------------------------------------
    // A seleção do ano: os primeiros do TOP 5 DE CADA POSIÇÃO (ListasDoTop), no esquema que rende mais.
    // Para cada esquema do app (Tatica.Todas, menos o 4-2-4), cada posição pega os N primeiros da lista dela
    // (N = quantos o esquema pede). Como a nota do Top 5 já compara o atleta só com quem joga na mesma posição,
    // dá para somar as notas: ganha o esquema de maior soma. Vaga sem ninguém tira 5.
    // Mínimo de jogos e nota: os mesmos do Top 5 (em 2026, a nota básica e 25 jogos; goleiro: quem mais jogou).
    // ---------------------------------------------------------------
    private static ImagemRetro? Selecao(Dados d)
    {
        // Os escolhidos saem do Top 5 de cada posição: os primeiros de cada lista, quantos o esquema pedir
        var listas = ListasDoTop(d);
        if (listas.Values.Sum(l => l.Count) < 6) return null;
        var siglas = new Dictionary<PosicaoCampo, string>
        {
            [PosicaoCampo.Goleiro] = "GOL", [PosicaoCampo.Lateral] = "LAT", [PosicaoCampo.Zagueiro] = "ZAG",
            [PosicaoCampo.Meia] = "MEI", [PosicaoCampo.Atacante] = "ATA",
        };

        // O esquema: o de maior soma de notas (as notas já são comparadas dentro da posição); vaga vazia tira 5
        (Tatica T, Dictionary<PosicaoCampo, List<(AtletaEstatistica A, double Nota)>> Vagas, double Soma)? melhor = null;
        foreach (var t in Tatica.Todas.Where(t => t.Nome != "4-2-4"))
        {
            var vagas = siglas.ToDictionary(kv => kv.Key, kv => listas[kv.Value].Take(t.Qtd(kv.Key)).Select(x => (x.A, x.Nota)).ToList());
            var soma = vagas.Sum(kv => kv.Value.Sum(v => v.Nota) - 5 * (t.Qtd(kv.Key) - kv.Value.Count));
            if (melhor is null || soma > melhor.Value.Soma + 1e-9) melhor = (t, vagas, soma);
        }
        var (tat, escolhidos, total) = melhor!.Value;
        var onze = escolhidos.Values.SelectMany(l => l).ToList();
        if (onze.Count == 0) return null;

        VagaNoCartao Vaga(PosicaoCampo p, int i)
        {
            var l = escolhidos[p];
            if (i >= l.Count) return CartaoCompartilhado.VagaVazia(p.Sigla());
            var (a, nota) = l[i];
            return CartaoCompartilhado.Vaga(a.Nome, a.FotoUrl, p.Sigla(), N(nota, "0.0"), "positivo", null, false);
        }
        // As faixas de cima (o ataque) para baixo (o goleiro), como na escalação do Escalar
        var faixas = new List<List<VagaNoCartao>> { Enumerable.Range(0, tat.Atacantes).Select(i => Vaga(PosicaoCampo.Atacante, i)).ToList() };
        var m = 0;
        foreach (var qtd in tat.LinhasMeio) { faixas.Add(Enumerable.Range(m, qtd).Select(i => Vaga(PosicaoCampo.Meia, i)).ToList()); m += qtd; }
        var defesa = new List<VagaNoCartao>();
        if (tat.Laterais == 2) defesa.Add(Vaga(PosicaoCampo.Lateral, 0));
        for (var z = 0; z < tat.Zagueiros; z++) defesa.Add(Vaga(PosicaoCampo.Zagueiro, z));
        if (tat.Laterais == 2) defesa.Add(Vaga(PosicaoCampo.Lateral, 1));
        faixas.Add(defesa);
        faixas.Add([Vaga(PosicaoCampo.Goleiro, 0)]);
        faixas = faixas.Where(f => f.Count > 0).ToList();

        // Onde fica cada linha (de cima para baixo, 0 a 1): o ataque um pouco abaixo da linha de fundo, a defesa
        // na frente da área e o goleiro nela; as linhas de meio, espalhadas entre o ataque e a defesa
        var alturas = new List<double> { 0.14 };
        var meios = faixas.Count - 3;
        for (var i = 1; i <= meios; i++) alturas.Add(0.14 + (0.70 - 0.14) * i / (meios + 1));
        alturas.Add(0.70);
        alturas.Add(0.91);

        var nome = d.Mes is null ? "Seleção do ano" : "Seleção do mês";
        return new ImagemRetro("selecao", nome, $"Esquema {tat.Nome}", nome, new(), null,
            new CampoNoCartao(faixas, null, null, null, alturas),
            $"Nota média {N(onze.Average(v => v.Nota), "0.0")} · os primeiros do Top 5 de cada posição · mín. {MinJogosDoTop(d)} jogos"
                + (SoOBasico(d) ? " (goleiro: quem mais jogou)" : ""));
    }

    private static PosicaoCampo? Posicao(string sigla) => PosicoesAtleta.Sigla(sigla) switch
    {
        "GOL" => PosicaoCampo.Goleiro, "LAT" => PosicaoCampo.Lateral, "ZAG" => PosicaoCampo.Zagueiro,
        "MEI" => PosicaoCampo.Meia, "ATA" => PosicaoCampo.Atacante, _ => null,
    };

    private static string? NomeDaPosicao(string sigla) => sigla switch
    {
        "GOL" => "Goleiro", "LAT" => "Lateral", "ZAG" => "Zagueiro", "MEI" => "Meia", "ATA" => "Atacante", _ => null,
    };

    private static bool NoPeriodo(Dados d, DateTimeOffset quando) =>
        d.Ano is null || (quando.ToLocalTime().Year == d.Ano && (d.Mes is null || quando.ToLocalTime().Month == d.Mes));

    private static bool NoDia(Dados d, DateOnly dia) => d.Ano is null || (dia.Year == d.Ano && (d.Mes is null || dia.Month == d.Mes));

    private static string NomeDoMes(int mes) => Br.DateTimeFormat.GetMonthName(mes) is var m ? char.ToUpper(m[0]) + m[1..] : "";

    // ---------------------------------------------------------------
    // 3. Prêmios · ataque
    // ---------------------------------------------------------------
    private static ImagemRetro Ataque(Dados d, bool paraVideo = false)
    {
        string Int(double v) => ((int)v).ToString();
        var gol = LancesSumula.Gol;
        var temApp = d.Jogaram.Any(a => a.JogosApp > 0);
        var revelacao = d.Estreantes.Count == 0 ? null
            : Melhor(d.Jogaram.Where(a => d.Estreantes.Contains(a.AtletaId)), a => a.Lance(gol) + a.Lance(LancesSumula.Assistencia));
        // Quem ganhou cada prêmio (na ordem das linhas): no vídeo, o campo e o radar de cada um
        var premiados = new List<(AtletaEstatistica A, string Categoria)>();
        LinhaRetro? L(LinhaRetro? linha, (AtletaEstatistica A, double V)? m)
        {
            if (linha is not null && linha.Valor != "0" && m is { } x) premiados.Add((x.A, linha.Categoria));
            return linha;
        }
        LinhaRetro? Premio((AtletaEstatistica A, double V)? m, string categoria, Func<double, string> valor, string unidade,
            string? lance = null, string? medalha = null) => L(Linha(d, m, categoria, valor, unidade, lance, medalha), m);

        var linhas = Linhas(
            Premio(Artilheiro(d), "Artilheiro", Int, "gols", lance: "gol"),
            Premio(Melhor(d.Jogaram, a => a.Lance(LancesSumula.Assistencia)), "Garçom", Int, "assistências", lance: "assistencia"),
            Premio(Melhor(d.Jogaram, a => a.Lance(gol) + a.Lance(LancesSumula.Assistencia)), "Participações em gol", Int, "gols + assist.", medalha: "goleador"),
            Premio(Melhor(d.Jogaram.Where(a => a.Jogos >= d.MinJogos), a => (double)a.Lance(gol) / a.Jogos), "Melhor média",
                v => N(v, "0.00"), "gols por jogo", medalha: "artilheiro_do_jogo"),
            temApp ? Premio(Melhor(d.Jogaram, a => a.Lance(LancesSumula.ChuteGol)), "Finalizador", Int, "chutes ao gol*", lance: "chute_ao_gol") : null,
            temApp ? Premio(Melhor(d.Jogaram, a => a.Lance(LancesSumula.PasseCerto)), "Maestro", Int, "passes certos*", lance: "passe_certo") : null,
            Premio(revelacao, "Revelação", Int, "gols + assist.", medalha: "estreia"));
        var blocos = Blocos(linhas);
        if (paraVideo)
            blocos.AddRange(premiados.GroupBy(x => x.A.AtletaId).Select(g => Perfil(d, g.First().A, string.Join(" · ", g.Select(x => x.Categoria)))));
        return new ImagemRetro("ataque", "Prêmios · ataque", "Prêmios · ataque", "Quem decidiu", blocos, temApp ? LanceALance : null);
    }

    /// <summary>O campo com as posições e o radar dos atributos de um atleta (bloco "perfil", só no vídeo).</summary>
    private static BlocoRetro Perfil(Dados d, AtletaEstatistica a, string rotulo)
    {
        var notas = AtributosDoAtleta.Do(d.Tela, a);
        var radar = AtributosDoAtleta.Lista.Select((x, i) => new EixoNoCartao(x.Sigla, x.Nome, notas[i])).ToList();
        var posicoes = a.Posicoes.Where(p => PosicoesAtleta.Sigla(p) is not ("" or "TEC")).Select(PosicoesAtleta.Sigla).Distinct().ToList();
        return new BlocoRetro("perfil", a.Nome, rotulo, Foto: d.Foto(a.AtletaId), Posicoes: posicoes, Radar: radar);
    }

    // ---------------------------------------------------------------
    // 4. Prêmios · raça
    // ---------------------------------------------------------------
    private static ImagemRetro Raca(Dados d)
    {
        string Int(double v) => ((int)v).ToString();
        var temApp = d.Jogaram.Any(a => a.JogosApp > 0);
        var semCartao = d.Jogaram.ToDictionary(a => a.AtletaId,
            a => d.DoAtleta.TryGetValue(a.AtletaId, out var l) ? l.Count(x => x.Q.Amarelos + x.Q.Azuis + x.Q.Vermelhos == 0) : 0);
        int Cartoes(AtletaEstatistica a) => a.Lance(LancesSumula.Amarelo) + a.Lance(LancesSumula.Azul) + a.Lance(LancesSumula.Vermelho);
        return new ImagemRetro("raca", "Prêmios · raça", "Prêmios · raça", "Quem segurou", Blocos(Linhas(
            Linha(d, Melhor(d.Jogaram, a => a.Jogos), "Sempre presente", Int, $"de {d.Jogos.Count} jogos", medalha: "presenca"),
            Linha(d, Melhor(d.Jogaram, a => a.Vitorias), "Mais vitórias", Int, "vitórias", medalha: "vencedor"),
            Linha(d, Melhor(d.Jogaram.Where(a => a.ComResultado >= d.MinJogos), a => a.Aproveitamento), "Pé quente", v => $"{v}%", "aproveitamento", medalha: "invicto"),
            temApp ? Linha(d, Melhor(d.Jogaram, a => a.Lance(LancesSumula.Defesa)), "Paredão", Int, "defesas*", lance: "defesa") : null,
            temApp ? Linha(d, Melhor(d.Jogaram, a => a.Lance(LancesSumula.Desarme)), "Xerife", Int, "desarmes*", lance: "desarme") : null,
            Linha(d, Melhor(d.Jogaram, a => semCartao[a.AtletaId]), "Jogo limpo", Int, "jogos sem cartão", medalha: "jogo_limpo"),
            Linha(d, Melhor(d.Jogaram, a => Cartoes(a)), "Pé pesado", Int, "cartões", lance: "falta_cometida", ruim: true))),
            temApp ? LanceALance : null);
    }

    // ---------------------------------------------------------------
    // 5. Votação da galera: quem mais ganhou cada categoria
    // ---------------------------------------------------------------
    private static ImagemRetro? Votacao(Dados d, IReadOnlyList<PremioDaVotacao> premios)
    {
        var doAno = premios.Where(p => NoPeriodo(d, p.DataHora)).ToList();
        if (doAno.Count == 0) return null;
        var linhas = new List<LinhaRetro?>();
        foreach (var cat in CategoriasDeVoto.Todas)
        {
            var m = doAno.Where(p => p.Categoria == cat.Chave).GroupBy(p => p.AtletaId)
                .Select(g => (Id: g.Key, Vezes: g.Count())).OrderByDescending(x => x.Vezes).ThenBy(x => d.Nome(x.Id)).FirstOrDefault();
            if (m.Vezes == 0) continue;
            linhas.Add(new LinhaRetro(d.Fotos(m.Id), cat.Nome, d.Nome(m.Id), $"{m.Vezes}×", m.Vezes == 1 ? "eleito" : "eleito", Voto: cat.Chave, Ruim: cat.Zoeira));
        }
        var jogos = doAno.Select(p => p.PartidaId).Distinct().Count();
        return new ImagemRetro("votacao", "Votação da galera", "Votação da galera", "O povo escolheu", Blocos(Linhas([.. linhas])),
            $"{jogos} {(jogos == 1 ? "jogo" : "jogos")} com votação");
    }

    // ---------------------------------------------------------------
    // 6. Sequências
    // ---------------------------------------------------------------
    /// <summary>A maior sequência de jogos seguidos (dos jogos dele) em que a condição vale.</summary>
    private static int MaiorSequencia(Dados d, Guid id, Func<(JogoEstatistica Jogo, QuemJogou Q), bool> vale) =>
        MaiorTrecho(d, id, vale).Tamanho;

    private static (int Tamanho, int Inicio) MaiorTrecho(Dados d, Guid id, Func<(JogoEstatistica Jogo, QuemJogou Q), bool> vale)
    {
        if (!d.DoAtleta.TryGetValue(id, out var l)) return (0, 0);
        int melhor = 0, inicio = 0, atual = 0;
        for (var i = 0; i < l.Count; i++)
        {
            atual = vale(l[i]) ? atual + 1 : 0;
            if (atual > melhor) { melhor = atual; inicio = i - atual + 1; }
        }
        return (melhor, inicio);
    }

    /// <summary>O atleta com a maior sequência, e os quadradinhos dela.</summary>
    private static LinhaRetro? LinhaDeSequencia(Dados d, string categoria, string unidade, Func<(JogoEstatistica Jogo, QuemJogou Q), bool> vale,
        bool ruim = false, bool quadradinhos = true, string? lance = null, string? medalha = null, Func<Guid, bool>? quem = null)
    {
        var m = d.DoAtleta.Keys.Where(id => quem?.Invoke(id) ?? true)
            .Select(id => (Id: id, T: MaiorTrecho(d, id, vale)))
            .Where(x => x.T.Tamanho >= 2)
            .OrderByDescending(x => x.T.Tamanho).ThenByDescending(x => d.DoAtleta[x.Id].Count).ThenBy(x => d.Nome(x.Id))
            .FirstOrDefault();
        if (m.T.Tamanho == 0) return null;
        string? seq = null;
        if (quadradinhos)
            seq = new string(d.DoAtleta[m.Id].Skip(m.T.Inicio).Take(Math.Min(m.T.Tamanho, 16)).Select(x => Resultado(x.Jogo, x.Q.Lado)).ToArray());
        return new LinhaRetro(d.Fotos(m.Id), categoria, d.Nome(m.Id), m.T.Tamanho.ToString(), unidade, lance, medalha, null, ruim, false, seq);
    }

    private static ImagemRetro Sequencias(Dados d)
    {
        // Jejum de gol: só de quem marcou no período e não é goleiro (zagueiro que nunca marca não é jejum)
        bool Marcador(Guid id) => d.Atletas.TryGetValue(id, out var a) && a.Lance(LancesSumula.Gol) > 0
                                  && PosicoesAtleta.Sigla(a.Posicoes.FirstOrDefault()) != "GOL";

        // O time com a maior sequência de vitórias
        string? nota = null;
        var recorde = 1;
        foreach (var (lado, nome) in new[] { (TimePelada.Vermelho, "Vermelho"), (TimePelada.Amarelo, "Amarelo") })
        {
            int melhor = 0, atual = 0;
            foreach (var j in d.Jogos) { atual = Resultado(j, lado) == 'V' ? atual + 1 : 0; melhor = Math.Max(melhor, atual); }
            if (melhor > recorde) { recorde = melhor; nota = $"{nome}: {melhor} vitórias seguidas"; }
        }

        return new ImagemRetro("sequencias", "Sequências", "Sequências", "Embalados e azarados", Blocos(Linhas(
            LinhaDeSequencia(d, "Vitórias seguidas", "jogos", x => Resultado(x.Jogo, x.Q.Lado) == 'V', medalha: "vencedor"),
            LinhaDeSequencia(d, "Invicto", "jogos sem perder", x => Resultado(x.Jogo, x.Q.Lado) != 'D', medalha: "invicto"),
            LinhaDeSequencia(d, "Jogos seguidos marcando", "jogos", x => x.Q.Gols > 0, quadradinhos: false, lance: "gol"),
            LinhaDeSequencia(d, "Assistência seguida", "jogos", x => x.Q.Assistencias > 0, quadradinhos: false, lance: "assistencia"),
            LinhaDeSequencia(d, "Derrotas seguidas", "jogos", x => Resultado(x.Jogo, x.Q.Lado) == 'D', ruim: true),
            LinhaDeSequencia(d, "Jejum de vitória", "jogos sem vencer", x => Resultado(x.Jogo, x.Q.Lado) != 'V', ruim: true),
            LinhaDeSequencia(d, "Jejum de gol", "jogos sem marcar", x => x.Q.Gols == 0, ruim: true, quadradinhos: false, quem: Marcador))),
            nota);
    }

    // ---------------------------------------------------------------
    // 7. Duplas e rivalidades
    // ---------------------------------------------------------------
    private sealed class Par
    {
        public int Juntos, VitJuntos, DerJuntos, GolsA, GolsB;           // no mesmo time
        public int Contra, VitA, VitB;                                  // em times opostos (A = o de menor Id)
    }

    private static ImagemRetro Duplas(Dados d)
    {
        const int Min = 5;
        var pares = new Dictionary<(Guid A, Guid B), Par>();
        foreach (var j in d.Jogos)
        {
            var q = j.QuemJogou.GroupBy(x => x.AtletaId).Select(g => g.First()).ToList();
            for (var i = 0; i < q.Count; i++)
                for (var k = i + 1; k < q.Count; k++)
                {
                    var (x, y) = q[i].AtletaId.CompareTo(q[k].AtletaId) < 0 ? (q[i], q[k]) : (q[k], q[i]);
                    if (!pares.TryGetValue((x.AtletaId, y.AtletaId), out var p)) pares[(x.AtletaId, y.AtletaId)] = p = new Par();
                    var rx = Resultado(j, x.Lado);
                    if (x.Lado == y.Lado)
                    {
                        p.Juntos++;
                        if (rx == 'V') p.VitJuntos++;
                        if (rx == 'D') p.DerJuntos++;
                        p.GolsA += x.Gols;
                        p.GolsB += y.Gols;
                    }
                    else
                    {
                        p.Contra++;
                        if (rx == 'V') p.VitA++;
                        if (rx == 'D') p.VitB++;
                    }
                }
        }

        string Dupla((Guid A, Guid B) k) => $"{Primeiro(d.Nome(k.A))} e {Primeiro(d.Nome(k.B))}";
        LinhaRetro? DePar(string cat, Func<Par, int> valor, string unidade, bool ruim = false, Func<Par, bool>? filtro = null)
        {
            var m = pares.Where(p => p.Value.Juntos >= Min && (filtro?.Invoke(p.Value) ?? true) && valor(p.Value) > 0)
                .OrderByDescending(p => valor(p.Value)).ThenByDescending(p => p.Value.Juntos).ThenBy(p => Dupla(p.Key)).FirstOrDefault();
            return m.Value is null ? null : new LinhaRetro(d.Fotos(m.Key.A, m.Key.B), cat, Dupla(m.Key), valor(m.Value).ToString(), unidade, Ruim: ruim);
        }

        // Freguês: quem mais venceu outro (a maior diferença no confronto)
        LinhaRetro? fregues = null;
        var f = pares.Where(p => p.Value.Contra >= Min && p.Value.VitA != p.Value.VitB)
            .OrderByDescending(p => Math.Abs(p.Value.VitA - p.Value.VitB)).ThenByDescending(p => p.Value.Contra).FirstOrDefault();
        if (f.Value is { } pf)
        {
            var (dono, fre, a, b) = pf.VitA > pf.VitB ? (f.Key.A, f.Key.B, pf.VitA, pf.VitB) : (f.Key.B, f.Key.A, pf.VitB, pf.VitA);
            fregues = new LinhaRetro(d.Fotos(dono, fre), "Freguês", $"{Primeiro(d.Nome(dono))} sobre {Primeiro(d.Nome(fre))}", $"{a}-{b}",
                "no confronto", Contra: true);
        }
        // O maior clássico: os dois que mais se enfrentaram
        LinhaRetro? classico = null;
        var c = pares.Where(p => p.Value.Contra >= Min).OrderByDescending(p => p.Value.Contra).ThenBy(p => Dupla(p.Key)).FirstOrDefault();
        if (c.Value is { } pc)
            classico = new LinhaRetro(d.Fotos(c.Key.A, c.Key.B), "Maior clássico", $"{Primeiro(d.Nome(c.Key.A))} x {Primeiro(d.Nome(c.Key.B))}",
                $"{pc.VitA}-{pc.VitB}", $"{pc.Contra} jogos", Contra: true);

        // Vira-casaca: quem mais dividiu os jogos entre os dois times
        LinhaRetro? vira = null;
        var v = d.DoAtleta.Where(x => x.Value.Count >= Math.Max(10, d.MinJogos))
            .Select(x => (Id: x.Key, V: x.Value.Count(y => y.Q.Lado == TimePelada.Vermelho), A: x.Value.Count(y => y.Q.Lado == TimePelada.Amarelo)))
            .OrderBy(x => Math.Abs(x.V - x.A)).ThenByDescending(x => x.V + x.A).FirstOrDefault();
        if (v.Id != Guid.Empty)
            vira = new LinhaRetro(d.Fotos(v.Id), "Vira-casaca", d.Nome(v.Id), $"{v.V}/{v.A}", "Vermelho/Amarelo");

        // Dupla de gol: os dois juntos marcaram mais (cada um com pelo menos um quarto dos gols da dupla)
        return new ImagemRetro("duplas", "Duplas e rivalidades", "Duplas e rivalidades", "Juntos e contra", Blocos(Linhas(
            DePar("Dupla de ouro", p => p.VitJuntos, "vitórias juntos"),
            DePar("Dupla de gol", p => p.GolsA + p.GolsB, "gols jogando juntos",
                filtro: p => Math.Min(p.GolsA, p.GolsB) * 4 >= p.GolsA + p.GolsB),
            DePar("Dupla pé frio", p => p.DerJuntos, "derrotas juntos", ruim: true),
            fregues, classico, vira)),
            $"mín. {Min} jogos juntos");
    }

    // ---------------------------------------------------------------
    // 8. Curiosidades
    // ---------------------------------------------------------------
    private static ImagemRetro Curiosidades(Dados d)
    {
        string Int(double v) => ((int)v).ToString();
        // Decisivo: gols em vitórias por um gol de diferença
        var decisivos = new Dictionary<Guid, int>();
        foreach (var j in d.Jogos.Where(j => Math.Abs(j.PlacarVermelho - j.PlacarAmarelo) == 1))
            foreach (var q in j.QuemJogou.Where(q => q.Gols > 0 && Resultado(j, q.Lado) == 'V'))
                decisivos[q.AtletaId] = decisivos.GetValueOrDefault(q.AtletaId) + q.Gols;

        // O placar mais comum (o maior primeiro: 5 x 4)
        var placar = d.Jogos.GroupBy(j => (Math.Max(j.PlacarVermelho, j.PlacarAmarelo), Math.Min(j.PlacarVermelho, j.PlacarAmarelo)))
            .OrderByDescending(g => g.Count()).ThenByDescending(g => g.Key.Item1 + g.Key.Item2).FirstOrDefault();
        var porUm = d.Jogos.Count(j => Math.Abs(j.PlacarVermelho - j.PlacarAmarelo) == 1);
        var empates = d.Jogos.Count(j => j.PlacarVermelho == j.PlacarAmarelo);

        var semAtleta = new List<LinhaRetro>();
        if (placar is not null && placar.Count() >= 2)
            semAtleta.Add(new LinhaRetro([], "Placar mais comum", $"{placar.Key.Item1} x {placar.Key.Item2}", $"{placar.Count()}×", $"no {d.Unidade}", Lance: "gol"));
        if (porUm > 0)
            semAtleta.Add(new LinhaRetro([], "Decididos por 1 gol", "Jogos no detalhe", porUm.ToString(), $"de {d.Jogos.Count} jogos", Medalha: "artilheiro_do_jogo"));
        if (empates > 0)
            semAtleta.Add(new LinhaRetro([], "Empates", "Ninguém levou", empates.ToString(), $"de {d.Jogos.Count} jogos", Medalha: "invicto"));

        return new ImagemRetro("curiosidades", "Curiosidades", "Curiosidades", "Na ponta do lápis", Blocos(Linhas(
            Linha(d, Melhor(d.Jogaram, a => decisivos.GetValueOrDefault(a.AtletaId)), "Decisivo", Int, "gols em vitórias por 1", medalha: "vencedor"),
            semAtleta.ElementAtOrDefault(0), semAtleta.ElementAtOrDefault(1), semAtleta.ElementAtOrDefault(2),
            Linha(d, Melhor(d.Jogaram, a => a.Empates), "Mais empates", Int, "empates"),
            Linha(d, Melhor(d.Jogaram, a => a.Derrotas), "Mais derrotas", Int, "derrotas", ruim: true),
            Linha(d, Melhor(d.Jogaram.Where(a => a.ComResultado >= d.MinJogos), a => a.Aproveitamento, menor: true), "Pé frio",
                v => $"{v}%", "aproveitamento", ruim: true))));
    }

    // ---------------------------------------------------------------
    // 8b. Num jogo só: o que alguém fez numa partida (cartões, participações, gols na derrota...)
    // ---------------------------------------------------------------
    private static string NomesJuntos(Dados d, List<Guid> ids)
    {
        var nomes = ids.Select(id => ids.Count > 1 ? Primeiro(d.Nome(id)) : d.Nome(id)).ToList();
        if (nomes.Count > 3) return $"{string.Join(", ", nomes.Take(2))} e mais {nomes.Count - 2}";
        return nomes.Count == 1 ? nomes[0] : string.Join(", ", nomes.Take(nomes.Count - 1)) + " e " + nomes[^1];
    }

    /// <summary>
    /// O maior valor de um atleta numa partida (pelo menos <paramref name="min"/>). Empate: todos juntos na mesma linha;
    /// um só: o nome com a data do jogo.
    /// </summary>
    private static LinhaRetro? NoJogo(Dados d, string categoria, Func<JogoEstatistica, QuemJogou, int> valor, string unidade, int min,
        string? lance = null, string? medalha = null, bool ruim = false)
    {
        var todos = d.Jogos.SelectMany(j => j.QuemJogou.Select(q => (J: j, Q: q, V: valor(j, q)))).Where(x => x.V >= min).ToList();
        if (todos.Count == 0) return null;
        var max = todos.Max(x => x.V);
        var top = todos.Where(x => x.V == max).OrderBy(x => x.J.DataHora).ToList();
        var ids = top.Select(x => x.Q.AtletaId).Distinct().ToList();
        var nome = ids.Count == 1 && top.Count == 1 ? $"{d.Nome(ids[0])} · {Data(top[0].J.DataHora)}" : NomesJuntos(d, ids);
        return new LinhaRetro(d.Fotos([.. ids.Take(4)]), categoria, nome, max.ToString(), unidade, lance, medalha, null, ruim);
    }

    private static int GolsDoTime(JogoEstatistica j, string lado) => lado == TimePelada.Amarelo ? j.PlacarAmarelo : j.PlacarVermelho;
    private static int Cartoes(QuemJogou q) => q.Amarelos + q.Azuis + q.Vermelhos;

    private static ImagemRetro? NumJogoSo(Dados d)
    {
        if (d.Jogos.Count == 0) return null;
        var tiles = new List<LinhaRetro?>
        {
            NoJogo(d, "Mais gols num único jogo", (j, q) => q.Gols, "gols", 2, lance: "gol"),
            NoJogo(d, "Mais assistências num jogo", (j, q) => q.Assistencias, "assistências", 2, lance: "assistencia"),
        };

        // Mais cartões num mês (no resumo do mês: no próprio mês)
        var cartoesNoMes = d.DoAtleta.SelectMany(x => x.Value.Where(y => y.Jogo.DataHora is not null)
                .GroupBy(y => y.Jogo.DataHora!.Value.ToLocalTime().Month)
                .Select(g => (Id: x.Key, Mes: g.Key, C: g.Sum(y => Cartoes(y.Q)))))
            .Where(x => x.C >= 2).ToList();
        if (cartoesNoMes.Count > 0)
        {
            var max = cartoesNoMes.Max(x => x.C);
            var top = cartoesNoMes.Where(x => x.C == max).OrderBy(x => x.Mes).ToList();
            var ids = top.Select(x => x.Id).Distinct().ToList();
            var nome = top.Count == 1 && d.Mes is null ? $"{d.Nome(ids[0])} · {NomeDoMes(top[0].Mes)}" : NomesJuntos(d, ids);
            tiles.Add(new LinhaRetro(d.Fotos([.. ids.Take(4)]), d.Mes is null ? "Mais cartões num mês" : "Mais cartões no mês", nome,
                max.ToString(), "cartões", Lance: "vermelho", Ruim: true));
        }

        tiles.Add(NoJogo(d, "Mais gols contra num jogo", (j, q) => q.GolsContra, "gols contra", 2, lance: "gol_contra", ruim: true));

        // Os jogos: o mais quente (cartões), a maior goleada, o time que mais marcou, o placar mais magro e o mais cheio
        var quente = d.Jogos.Select(j => (J: j, C: j.QuemJogou.Sum(Cartoes))).Where(x => x.C >= 3)
            .OrderByDescending(x => x.C).ThenBy(x => x.J.DataHora).FirstOrDefault();
        if (quente.J is not null)
            tiles.Add(new LinhaRetro([], "Jogo mais quente", $"{Data(quente.J.DataHora)} · {quente.J.PlacarVermelho} x {quente.J.PlacarAmarelo}",
                quente.C.ToString(), "cartões", Lance: "amarelo", Ruim: true));
        var goleada = d.Jogos.OrderByDescending(j => Math.Abs(j.PlacarVermelho - j.PlacarAmarelo))
            .ThenByDescending(j => j.PlacarVermelho + j.PlacarAmarelo).First();
        var dif = Math.Abs(goleada.PlacarVermelho - goleada.PlacarAmarelo);
        if (dif >= 2)
            tiles.Add(new LinhaRetro([], "Maior goleada", $"{Data(goleada.DataHora)} · {goleada.PlacarVermelho} x {goleada.PlacarAmarelo}",
                dif.ToString(), "gols de diferença", Medalha: "vencedor"));
        var timeMax = d.Jogos.SelectMany(j => new[] { (J: j, Time: "Vermelho", G: j.PlacarVermelho), (J: j, Time: "Amarelo", G: j.PlacarAmarelo) })
            .OrderByDescending(x => x.G).ThenBy(x => x.J.DataHora).First();
        if (timeMax.G > 0)
            tiles.Add(new LinhaRetro([], "Time que mais marcou em um único jogo", $"{timeMax.Time} · {Data(timeMax.J.DataHora)}", timeMax.G.ToString(),
                "gols", Lance: "gol"));
        var magro = d.Jogos.OrderBy(j => j.PlacarVermelho + j.PlacarAmarelo).ThenBy(j => j.DataHora).First();
        tiles.Add(new LinhaRetro([], "Placar mais magro", $"{Data(magro.DataHora)} · {magro.PlacarVermelho} x {magro.PlacarAmarelo}",
            (magro.PlacarVermelho + magro.PlacarAmarelo).ToString(), "gols no jogo", Medalha: "invicto"));
        var lotado = d.Jogos.Where(j => j.QuemJogou.Count > 0).OrderByDescending(j => j.QuemJogou.Count).ThenBy(j => j.DataHora).FirstOrDefault();
        if (lotado is not null)
            tiles.Add(new LinhaRetro([], "Recorde de presentes", $"Jogo de {Data(lotado.DataHora)}", lotado.QuemJogou.Count.ToString(), "atletas",
                Medalha: "presenca"));

        var linhas = tiles.Where(t => t is not null).Select(t => t!).ToList();
        if (linhas.Count < 3) return null;
        return new ImagemRetro("numjogo", "Num jogo só", "Curiosidades · num jogo só", "Num jogo só", [BlocoDeCuriosidades(linhas)]);
    }

    /// <summary>Até 9 itens: uma linha inteira cada (crescem para encher a imagem); mais que isso, os quadradinhos em 2 colunas.</summary>
    private static BlocoRetro BlocoDeCuriosidades(List<LinhaRetro> linhas) =>
        new(linhas.Count <= 9 ? "linhas" : "mini", Linhas: linhas);

    // ---------------------------------------------------------------
    // 8c. Fora da curva: o amuleto, o melhor mês de alguém, o fiel à camisa, o santo...
    // ---------------------------------------------------------------
    private static ImagemRetro? ForaDaCurva(Dados d)
    {
        if (d.Jogos.Count == 0) return null;
        string Int(double v) => ((int)v).ToString();
        var tiles = new List<LinhaRetro?>();

        // Amuleto: quando ele marca, o time vence (o maior aproveitamento nos jogos em que marcou; pelo menos 5 jogos
        // marcando no ano, 3 no mês)
        var minMarcando = d.Mes is null ? 5 : 3;
        var amuleto = d.DoAtleta.Select(x => (Id: x.Key, Marcou: x.Value.Where(y => y.Q.Gols > 0).ToList()))
            .Where(x => x.Marcou.Count >= minMarcando)
            .Select(x => (x.Id, x.Marcou.Count, Pct: 100.0 * x.Marcou.Count(y => Resultado(y.Jogo, y.Q.Lado) == 'V') / x.Marcou.Count))
            .OrderByDescending(x => x.Pct).ThenByDescending(x => x.Count).FirstOrDefault();
        if (amuleto.Id != Guid.Empty && amuleto.Pct > 0)
            tiles.Add(new LinhaRetro(d.Fotos(amuleto.Id), "Amuleto", d.Nome(amuleto.Id), $"{Math.Round(amuleto.Pct)}%",
                $"vitórias quando marca · {amuleto.Count} jogos", Medalha: "vencedor"));

        // O melhor mês de alguém (só no ano: no mês não faz sentido)
        if (d.Mes is null)
        {
            var mes = d.DoAtleta.SelectMany(x => x.Value.Where(y => y.Jogo.DataHora is not null)
                    .GroupBy(y => y.Jogo.DataHora!.Value.ToLocalTime().Month)
                    .Select(g => (Id: x.Key, Mes: g.Key, Gols: g.Sum(y => y.Q.Gols))))
                .Where(x => x.Gols >= 3).OrderByDescending(x => x.Gols).ThenBy(x => x.Mes).FirstOrDefault();
            if (mes.Id != Guid.Empty)
                tiles.Add(new LinhaRetro(d.Fotos(mes.Id), "Mês iluminado", $"{d.Nome(mes.Id)} · {NomeDoMes(mes.Mes)}", mes.Gols.ToString(),
                    "gols num mês", Lance: "gol"));
        }

        // Fiel à camisa: quem mais jogou pelo mesmo time (em proporção; o mínimo de jogos, e pelo menos 3 no mês)
        var fiel = d.DoAtleta.Where(x => x.Value.Count >= Math.Max(d.MinJogos, 3))
            .Select(x => (Id: x.Key, Total: x.Value.Count, V: x.Value.Count(y => y.Q.Lado == TimePelada.Vermelho)))
            .Select(x => (x.Id, x.Total, Max: Math.Max(x.V, x.Total - x.V), Time: x.V * 2 >= x.Total ? "Vermelho" : "Amarelo"))
            .OrderByDescending(x => (double)x.Max / x.Total).ThenByDescending(x => x.Total).FirstOrDefault();
        if (fiel.Id != Guid.Empty && fiel.Max * 10 >= fiel.Total * 7)
            tiles.Add(new LinhaRetro(d.Fotos(fiel.Id), "Fiel à camisa", d.Nome(fiel.Id), $"{fiel.Max}/{fiel.Total}", $"jogos pelo {fiel.Time}"));

        // Santo: o que mais jogou sem tomar nenhum cartão
        tiles.Add(Linha(d, Melhor(d.Jogaram.Where(a => a.Lance(LancesSumula.Amarelo) + a.Lance(LancesSumula.Azul) + a.Lance(LancesSumula.Vermelho) == 0),
            a => a.Jogos), "Santo", Int, "jogos sem cartão", medalha: "invicto"));

        // Garçom raiz: mais assistências que gols (a maior diferença)
        var raiz = d.Jogaram.Select(a => (A: a, Ast: a.Lance(LancesSumula.Assistencia), Gols: a.Lance(LancesSumula.Gol)))
            .Where(x => x.Ast >= 3 && x.Ast > x.Gols).OrderByDescending(x => x.Ast - x.Gols).ThenByDescending(x => x.Ast).FirstOrDefault();
        if (raiz.A is not null)
            tiles.Add(new LinhaRetro(d.Fotos(raiz.A.AtletaId), "Garçom raiz", raiz.A.Nome, raiz.Ast.ToString(), $"assistências e só {raiz.Gols} gols",
                Lance: "assistencia"));

        // Gols que não salvaram: mais gols em derrotas
        var naDerrota = d.DoAtleta.ToDictionary(x => x.Key, x => x.Value.Where(y => Resultado(y.Jogo, y.Q.Lado) == 'D').Sum(y => y.Q.Gols));
        tiles.Add(Linha(d, Melhor(d.Jogaram, a => naDerrota.GetValueOrDefault(a.AtletaId)), "Gols que não salvaram", Int, "gols em derrotas",
            lance: "gol", ruim: true));

        // Mais jogos marcando (pelo menos um gol)
        var marcando = d.DoAtleta.ToDictionary(x => x.Key, x => x.Value.Count(y => y.Q.Gols > 0));
        tiles.Add(Linha(d, Melhor(d.Jogaram, a => marcando.GetValueOrDefault(a.AtletaId)), "Sempre balança a rede", Int, "jogos com gol",
            lance: "gol"));

        // Estreia com gol: quem estreou na pelada (a vida toda) marcando
        var estreiaComGol = d.Estreantes.Where(id => d.DoAtleta.TryGetValue(id, out var l) && l.Count > 0 && l[0].Q.Gols > 0).ToList();
        if (estreiaComGol.Count > 0)
            tiles.Add(new LinhaRetro(d.Fotos([.. estreiaComGol.Take(4)]), "Estreia com gol", NomesJuntos(d, estreiaComGol),
                estreiaComGol.Count.ToString(), estreiaComGol.Count == 1 ? "estreante" : "estreantes", Lance: "gol"));

        // Mais hat-tricks, o pé torto (gols contra) e o mês com mais gols da pelada (vieram dos antigos Recordes)
        var hat = d.DoAtleta.ToDictionary(x => x.Key, x => x.Value.Count(y => y.Q.Gols >= 3));
        tiles.Add(Linha(d, Melhor(d.Jogaram, a => hat.GetValueOrDefault(a.AtletaId)), "Mais hat-tricks", Int, "hat-tricks", medalha: "hat_trick"));
        var contra = d.DoAtleta.ToDictionary(x => x.Key, x => x.Value.Sum(y => y.Q.GolsContra));
        tiles.Add(Linha(d, Melhor(d.Jogaram, a => contra.GetValueOrDefault(a.AtletaId)), "Pé torto", Int, "gols contra", lance: "gol_contra", ruim: true));
        if (d.Mes is null)
        {
            var mesDaPelada = d.Jogos.Where(j => j.DataHora is not null).GroupBy(j => j.DataHora!.Value.ToLocalTime().Month)
                .Select(g => (Mes: g.Key, Gols: g.Sum(j => j.PlacarVermelho + j.PlacarAmarelo), Jogos: g.Count()))
                .OrderByDescending(x => x.Gols).FirstOrDefault();
            if (mesDaPelada.Gols > 0)
                tiles.Add(new LinhaRetro([], "Mês com mais gols", NomeDoMes(mesDaPelada.Mes), mesDaPelada.Gols.ToString(),
                    $"gols em {mesDaPelada.Jogos} jogos", Medalha: "artilheiro_do_mes"));
        }

        var linhas = tiles.Where(t => t is not null).Select(t => t!).ToList();
        if (linhas.Count < 3) return null;
        return new ImagemRetro("foradacurva", "Fora da curva", "Curiosidades · fora da curva", "Fora da curva", [BlocoDeCuriosidades(linhas)]);
    }

    // ---------------------------------------------------------------
    // 9. Recordes
    // ---------------------------------------------------------------
    private static ImagemRetro? JogoHistorico(Dados d)
    {
        var jogo = MaisGols(d);
        if (jogo is null) return null;
        var mesmo = Goleada(d) == jogo;
        return JogoEmDestaque(d, jogo, "historico", "Jogo histórico",
            mesmo ? $"Mais gols e maior goleada do {d.Unidade}" : $"O jogo com mais gols do {d.Unidade}");
    }

    // O jogo com mais gols (empate: a maior diferença, depois o mais recente)
    private static JogoEstatistica? MaisGols(Dados d) => d.Jogos.Where(j => j.PlacarVermelho + j.PlacarAmarelo > 0)
        .OrderByDescending(j => j.PlacarVermelho + j.PlacarAmarelo).ThenByDescending(j => Math.Abs(j.PlacarVermelho - j.PlacarAmarelo))
        .ThenByDescending(j => j.DataHora).FirstOrDefault();

    // A maior goleada: a maior diferença no placar (empate: mais gols, depois o mais recente). Empate não conta
    private static JogoEstatistica? Goleada(Dados d) => d.Jogos.Where(j => j.PlacarVermelho != j.PlacarAmarelo)
        .OrderByDescending(j => Math.Abs(j.PlacarVermelho - j.PlacarAmarelo)).ThenByDescending(j => j.PlacarVermelho + j.PlacarAmarelo)
        .ThenByDescending(j => j.DataHora).FirstOrDefault();

    // A maior goleada. Se for o mesmo jogo do "Jogo histórico", fica só lá (com o subtítulo dizendo as duas coisas)
    private static ImagemRetro? MaiorGoleada(Dados d)
    {
        var jogo = Goleada(d);
        if (jogo is null || jogo == MaisGols(d)) return null;
        var diferenca = Math.Abs(jogo.PlacarVermelho - jogo.PlacarAmarelo);
        return JogoEmDestaque(d, jogo, "goleada", "Maior goleada", $"A maior diferença do {d.Unidade}: {diferenca} gols");
    }

    /// <summary>Um jogo em destaque: o placar, quem fez gol ou deu assistência e, embaixo, os cartões e os gols contra.</summary>
    private static ImagemRetro JogoEmDestaque(Dados d, JogoEstatistica jogo, string chave, string titulo, string chamada)
    {
        string Time(string lado) => lado == TimePelada.Amarelo ? "Amarelo" : "Vermelho";
        var quem = jogo.QuemJogou.GroupBy(q => q.AtletaId).Select(g => g.First()).ToList();

        // Quem fez gol ou deu assistência (até 6) e, embaixo, os cartões e os gols contra (os iguais numa linha só)
        var participaram = quem.Where(q => q.Gols > 0 || q.Assistencias > 0)
            .OrderByDescending(q => q.Gols).ThenByDescending(q => q.Assistencias).ThenBy(q => q.Nome).ToList();
        var itens = new List<ItemDoJogo>();
        foreach (var q in quem.Where(q => q.Amarelos > 0)) itens.Add(new("Cartão amarelo", q.Amarelos.ToString(), q.Amarelos == 1 ? "cartão" : "cartões", q.AtletaId, Lance: "amarelo", Ruim: true));
        foreach (var q in quem.Where(q => q.Azuis > 0)) itens.Add(new("Cartão azul", q.Azuis.ToString(), q.Azuis == 1 ? "cartão" : "cartões", q.AtletaId, Lance: "azul", Ruim: true));
        foreach (var q in quem.Where(q => q.Vermelhos > 0)) itens.Add(new("Cartão vermelho", q.Vermelhos.ToString(), q.Vermelhos == 1 ? "cartão" : "cartões", q.AtletaId, Lance: "vermelho", Ruim: true));
        foreach (var q in quem.Where(q => q.GolsContra > 0)) itens.Add(new("Gol contra", q.GolsContra.ToString(), q.GolsContra == 1 ? "gol contra" : "gols contra", q.AtletaId, Lance: "gol_contra", Ruim: true));
        var extras = Juntar(d, itens);
        const int Max = 8;
        var deGol = participaram.Take(Math.Max(Max - extras.Count, Math.Min(5, Max))).Select(q =>
        {
            var gol = q.Gols > 0;
            var n = gol ? q.Gols : q.Assistencias;
            var extra = gol && q.Assistencias > 0 ? $" · {q.Assistencias} {(q.Assistencias == 1 ? "assist." : "assists.")}" : "";
            return new LinhaRetro(d.Fotos(q.AtletaId), Time(q.Lado) + extra, d.Nome(q.AtletaId, q.Nome), n.ToString(),
                gol ? (n == 1 ? "gol" : "gols") : (n == 1 ? "assistência" : "assistências"), Lance: gol ? "gol" : "assistencia",
                Medalha: q.Gols >= 3 ? "hat_trick" : null);
        }).ToList();
        var linhas = deGol.Concat(extras).Take(Max).ToList();

        var vencedor = jogo.PlacarVermelho > jogo.PlacarAmarelo ? "Vitória do Vermelho"
            : jogo.PlacarAmarelo > jogo.PlacarVermelho ? "Vitória do Amarelo" : "Empate";
        var quando = jogo.DataHora is { } dh ? dh.ToLocalTime().ToString("dd/MM/yyyy", Br) : "";
        var obs = new List<string>();
        if (participaram.Count > deGol.Count) obs.Add($"+ {participaram.Count - deGol.Count} com gol ou assistência");
        if (quem.Count > 0) obs.Add($"{quem.Count} presentes");
        var cartoes = quem.Sum(Cartoes);
        if (cartoes > 0) obs.Add($"{cartoes} {(cartoes == 1 ? "cartão" : "cartões")}");
        return new ImagemRetro(chave, titulo, $"{chamada} · {quando}", titulo, Blocos(
            new BlocoRetro("placar", Rotulo: vencedor, GolsA: jogo.PlacarVermelho, GolsB: jogo.PlacarAmarelo),
            Linhas([.. linhas])), string.Join(" · ", obs));
    }

    // ---------------------------------------------------------------
    // 10. Cartola da pelada (retrospectiva_cartola, migração 0015)
    // ---------------------------------------------------------------
    private static ImagemRetro? Cartola(Dados d, JObject? cartola)
    {
        if (cartola is null) return null;
        static string? S(JToken? t, string k) => t?[k]?.Type is null or JTokenType.Null ? null : (string?)t[k];
        static decimal Dec(JToken? t, string k) => t?[k]?.Type is JTokenType.Integer or JTokenType.Float ? (decimal)t[k]! : 0;
        string Pts(decimal p) => p.ToString(p == Math.Floor(p) ? "0" : "0.0", Br);

        VagaNoCartao Foto(JToken t, string nomeReserva)
        {
            if (Guid.TryParse(S(t, "atleta_id"), out var id) && d.Atletas.ContainsKey(id)) return d.Foto(id);
            var nome = S(t, "atleta_nome") ?? S(t, "nome") ?? nomeReserva;
            return CartaoCompartilhado.Vaga(nome, S(t, "foto_url"), PosicoesAtleta.Sigla(S(t, "posicao")), null, null, null, false);
        }

        var linhas = new List<LinhaRetro?>();
        var cores = new[] { "#F5C518", "#C9D4CE", "#C98A4B" };
        var rotulos = new[] { "Campeão", "Vice", "3º lugar" };
        if (cartola["ranking"] is JArray ranking)
            foreach (var (t, i) in ranking.Take(3).Select((t, i) => (t, i)))
            {
                var time = S(t, "nome_time") ?? "";
                var dono = S(t, "atleta_nome") ?? S(t, "nome_usuario") ?? "";
                linhas.Add(new LinhaRetro([Foto(t, dono)], $"{rotulos[i]} · {Primeiro(dono)}", time, Pts(Dec(t, "pontos")), "pontos",
                    Posicao: (i + 1).ToString(), CorPosicao: cores[i]));
            }
        if (cartola["maior_rodada"] is JObject mr)
        {
            var dono = S(mr, "atleta_nome") ?? S(mr, "nome_usuario") ?? "";
            // O Newtonsoft já lê a data como data: converter para texto e voltar troca dia e mês
            DateTimeOffset? quando = mr["data_hora"] switch
            {
                { Type: JTokenType.Date } t => ((JValue)t).Value switch { DateTimeOffset o => o, DateTime x => new DateTimeOffset(x), _ => null },
                { Type: JTokenType.String } t when DateTimeOffset.TryParse((string?)t, CultureInfo.InvariantCulture, DateTimeStyles.None, out var q) => q,
                _ => null,
            };
            linhas.Add(new LinhaRetro([Foto(mr, dono)], $"Maior rodada · {Data(quando)}", $"{S(mr, "nome_time")} · {Primeiro(dono)}",
                Pts(Dec(mr, "pontos")), "pontos"));
        }
        foreach (var (chave, cat, unidade) in new[]
                 {
                     ("mais_escalado", "Mais escalado", "escalações"), ("mais_capitao", "Capitão favorito", "vezes capitão"),
                     ("mais_pontos", "Mais pontos no ano", "pontos"), ("tecnico", "Técnico campeão", "pontos"),
                 })
            if (cartola[chave] is JObject o)
                linhas.Add(new LinhaRetro([Foto(o, S(o, "nome") ?? "")], cat, S(o, "nome") ?? "", Pts(Dec(o, "valor")), unidade));

        return new ImagemRetro("cartola", "Cartola da pelada", "Cartola da pelada", "Os cartoleiros", Blocos(Linhas([.. linhas])));
    }

    /// <summary>As imagens da retrospectiva viram os cartões do cartao.js (tipo "retro").</summary>
    public static List<CartaoCompartilhado?> Cartoes(IReadOnlyList<ImagemRetro> imagens, int? ano)
    {
        var periodo = ano?.ToString() ?? "Geral";
        return Cartoes(imagens, $"Retrospectiva {periodo}", $"retrospectiva-{periodo.ToLowerInvariant()}");
    }

    /// <summary>Qualquer conjunto de imagens: pilula = o texto da pílula do topo; arquivo = o começo do nome do arquivo.</summary>
    public static List<CartaoCompartilhado?> Cartoes(IReadOnlyList<ImagemRetro> imagens, string pilula, string arquivo) =>
        imagens.Select((im, i) => (CartaoCompartilhado?)(im.Campo is not null
            // O campo usa o desenho da escalação (tipo "escalacao"); a chamada vai na pílula, com o período
            ? new CartaoCompartilhado(CartaoCompartilhado.TipoEscalacao, im.Titulo, pilula, im.Chamada,
                $"{pilula} da pelada: {im.Nome.ToLowerInvariant()}.", $"{arquivo}-{i + 1:00}-{im.Chave}.png",
                Destaque: im.Destaque, Campo: im.Campo)
            : new CartaoCompartilhado(
                CartaoCompartilhado.TipoRetro, im.Titulo, pilula, im.Chamada,
                $"{pilula} da pelada: {im.Nome.ToLowerInvariant()}.", $"{arquivo}-{i + 1:00}-{im.Chave}.png",
                Blocos: im.Blocos, Observacao: im.Observacao))).ToList();

    // =================================================================
    // O RESUMO DO MÊS: as mesmas imagens da retrospectiva, só com os jogos do mês
    // (sem o calendário, as duplas, que pedem 5 jogos juntos, e o Cartola, que é por ano).
    // Os números de cada atleta são refeitos a partir dos jogos do mês: gols, assistências, cartões,
    // gols contra e V/E/D. Os lances finos (chutes, passes, defesas, desarmes) só existem somados no ano.
    // =================================================================
    public static List<ImagemRetro> MontarMes(TelaEstatisticas doAno, int ano, int mes, TelaEstatisticas? todas,
        IReadOnlyList<PremioDaVotacao> premios, Func<Guid, List<Conquista>>? medalhas)
    {
        var tela = TelaDoPeriodo(doAno, j => j.DataHora is { } q && q.ToLocalTime().Year == ano && q.ToLocalTime().Month == mes);
        var d = new Dados(tela, ano, todas, mes);
        if (d.Jogos.Count == 0) return new();
        var imagens = new List<ImagemRetro?>
        {
            Capa(d), Craque(d, premios, medalhas), DestaquesDoMes(d), NumJogoSo(d), ForaDaCurva(d), Votacao(d, premios), Sequencias(d), JogoHistorico(d),
        };
        return imagens.Where(i => i is not null && i.Blocos.Count > 0).Select(i => i!).ToList();
    }

    /// <summary>
    /// "Quem decidiu", "Quem segurou" e "Os detalhes" numa imagem só, em quadradinhos de duas colunas
    /// (no mês não tem os lances finos, então as três juntas cabem).
    /// </summary>
    private static ImagemRetro? DestaquesDoMes(Dados d)
    {
        var linhas = new[] { Ataque(d), Raca(d), Curiosidades(d) }
            .SelectMany(i => i.Blocos).Where(b => b.Linhas is not null).SelectMany(b => b.Linhas!).Take(16).ToList();
        if (linhas.Count == 0) return null;
        return new ImagemRetro("destaques", "Destaques do mês", "Ataque, raça e curiosidades", "Os destaques",
            [new BlocoRetro("mini", Linhas: linhas)]);
    }

    /// <summary>Os meses (1 a 12) do ano que têm jogo, do mais recente para o mais antigo.</summary>
    public static List<int> MesesComJogo(TelaEstatisticas doAno, int ano) =>
        doAno.Jogos.Where(j => j.DataHora is { } q && q.ToLocalTime().Year == ano)
            .Select(j => j.DataHora!.Value.ToLocalTime().Month).Distinct().OrderByDescending(m => m).ToList();

    public static string Mes(int mes) => NomeDoMes(mes);

    // =================================================================
    // AS LISTAS COMPLETAS: a artilharia e os cartões de todos do período, em tabela ("tabela"),
    // até 30 por imagem (duas colunas de 15). Lista maior vira várias imagens.
    // Empate: a mesma colocação ("3" duas vezes), como na tela Gols.
    // =================================================================
    private const int PorImagem = 30;

    /// <param name="resumo">O resumo da temporada (temporada_resumo, o mesmo da coluna de cartões da tela de Gols): conta
    /// todas as súmulas do ano. Com ele, os cartões saem dele; sem ele (Geral ou se falhar), das súmulas da tela.</param>
    public static List<ImagemRetro> MontarListas(TelaEstatisticas tela, int? ano, IReadOnlyList<ResumoTemporada>? resumo = null)
    {
        var d = new Dados(tela, ano, null);
        var periodo = ano?.ToString() ?? "geral";
        var cores = new[] { "#F5C518", "#C9D4CE", "#C98A4B" };
        string? Cor(int pos) => pos <= 3 ? cores[pos - 1] : null;
        var imagens = new List<ImagemRetro>();

        // Artilharia: mais gols; empate na colocação; na ordem, quem jogou menos vem antes
        var art = d.Jogaram.Where(a => a.Lance(LancesSumula.Gol) > 0)
            .OrderByDescending(a => a.Lance(LancesSumula.Gol)).ThenBy(a => a.Jogos).ThenBy(a => a.Nome).ToList();
        var linhasArt = new List<LinhaRetro>();
        for (var i = 0; i < art.Count; i++)
        {
            var a = art[i];
            var gols = a.Lance(LancesSumula.Gol);
            var pos = i > 0 && art[i - 1].Lance(LancesSumula.Gol) == gols ? int.Parse(linhasArt[i - 1].Posicao!) : i + 1;
            linhasArt.Add(new LinhaRetro(d.Fotos(a.AtletaId), $"{a.Jogos} {(a.Jogos == 1 ? "jogo" : "jogos")} · {N((double)gols / Math.Max(1, a.Jogos), "0.00")} por jogo",
                a.Nome, gols.ToString(), "", Posicao: pos.ToString(), CorPosicao: Cor(pos)));
        }
        var totalGols = art.Sum(a => a.Lance(LancesSumula.Gol));
        imagens.AddRange(Paginas("artilharia", "Artilharia", $"Artilharia {periodo}", linhasArt,
            $"{totalGols} gols de {art.Count} {(art.Count == 1 ? "atleta" : "atletas")}"));

        // Garçons: mais assistências
        string Jogos(int n) => $"{n} {(n == 1 ? "jogo" : "jogos")}";
        imagens.AddRange(Paginas("garcons", "Garçons", $"Garçons {periodo}", Classificar(d, d.Jogaram,
            a => a.Lance(LancesSumula.Assistencia), v => ((int)v).ToString(),
            a => $"{Jogos(a.Jogos)} · {N((double)a.Lance(LancesSumula.Assistencia) / Math.Max(1, a.Jogos), "0.00")} por jogo"),
            $"{d.Jogaram.Sum(a => a.Lance(LancesSumula.Assistencia))} assistências"));

        // Médias por jogo: gols por jogo, só de quem jogou o mínimo de jogos
        imagens.AddRange(Paginas("medias", "Médias por jogo", $"Médias {periodo}", Classificar(d, d.Jogaram.Where(a => a.Jogos >= d.MinJogos),
            a => (double)a.Lance(LancesSumula.Gol) / a.Jogos, v => N(v, "0.00"),
            a => $"{a.Lance(LancesSumula.Gol)} gols em {Jogos(a.Jogos)}"),
            $"Gols por jogo · mínimo de {d.MinJogos} jogos"));

        // Xerifes e paredões: desarmes e defesas existem só nas súmulas lance a lance (os jogos dele no app)
        imagens.AddRange(Paginas("xerifes", "Xerifes", $"Xerifes {periodo}", Classificar(d, d.Jogaram,
            a => a.Lance(LancesSumula.Desarme), v => ((int)v).ToString(),
            a => $"{Jogos(a.JogosApp)} na súmula · {N((double)a.Lance(LancesSumula.Desarme) / Math.Max(1, a.JogosApp), "0.0")} por jogo"),
            "Desarmes · só súmulas lance a lance"));
        imagens.AddRange(Paginas("paredoes", "Paredões", $"Paredões {periodo}", Classificar(d, d.Jogaram,
            a => a.Lance(LancesSumula.Defesa), v => ((int)v).ToString(),
            a => $"{Jogos(a.JogosApp)} na súmula · {N((double)a.Lance(LancesSumula.Defesa) / Math.Max(1, a.JogosApp), "0.0")} por jogo"),
            "Defesas · só súmulas lance a lance"));

        // Cartões: o total; empate na colocação; na ordem, o mais grave antes (vermelho, azul, amarelo).
        // Do resumo da temporada quando houver (todas as súmulas do ano, como na tela de Gols)
        var fonte = resumo is { Count: > 0 }
            ? resumo.GroupBy(r => r.AtletaId).Select(g => new CartoesDoAtleta(g.Key, g.First().Nome, g.Max(r => r.Jogos),
                g.Sum(r => r.Amarelos), g.Sum(r => r.Azuis), g.Sum(r => r.Vermelhos))).ToList()
            : d.Jogaram.Select(a => new CartoesDoAtleta(a.AtletaId, a.Nome, a.Jogos,
                a.Lance(LancesSumula.Amarelo), a.Lance(LancesSumula.Azul), a.Lance(LancesSumula.Vermelho))).ToList();
        int Am(CartoesDoAtleta a) => a.Amarelos;
        int Az(CartoesDoAtleta a) => a.Azuis;
        int Ve(CartoesDoAtleta a) => a.Vermelhos;
        var car = fonte.Where(a => Am(a) + Az(a) + Ve(a) > 0)
            .OrderByDescending(a => Am(a) + Az(a) + Ve(a)).ThenByDescending(Ve).ThenByDescending(Az).ThenBy(a => a.Nome).ToList();
        var linhasCar = new List<LinhaRetro>();
        for (var i = 0; i < car.Count; i++)
        {
            var a = car[i];
            var total = Am(a) + Az(a) + Ve(a);
            var pos = i > 0 && Am(car[i - 1]) + Az(car[i - 1]) + Ve(car[i - 1]) == total ? int.Parse(linhasCar[i - 1].Posicao!) : i + 1;
            var partes = new List<ParteRetro>();
            if (Am(a) > 0) partes.Add(new(Am(a), Amarelo));
            if (Az(a) > 0) partes.Add(new(Az(a), "#3B82F6"));
            if (Ve(a) > 0) partes.Add(new(Ve(a), Vermelho));
            linhasCar.Add(new LinhaRetro([d.Foto(a.AtletaId, a.Nome)], $"{a.Jogos} {(a.Jogos == 1 ? "jogo" : "jogos")}", d.Nome(a.AtletaId, a.Nome), total.ToString(), "",
                Ruim: true, Posicao: pos.ToString(), Contagens: partes));
        }
        var am = car.Sum(Am); var az = car.Sum(Az); var ve = car.Sum(Ve);
        var totais = string.Join(" · ", new[] { am > 0 ? $"{am} amarelos" : null, az > 0 ? $"{az} azuis" : null, ve > 0 ? $"{ve} vermelhos" : null }
            .Where(x => x is not null));
        imagens.AddRange(Paginas("cartoes", "Cartões", $"Cartões {periodo}", linhasCar, totais));
        return imagens;
    }

    private sealed record CartoesDoAtleta(Guid AtletaId, string Nome, int Jogos, int Amarelos, int Azuis, int Vermelhos);

    /// <summary>
    /// Uma lista em ordem: o maior valor primeiro (só quem tem mais que zero); empate divide a colocação,
    /// e na ordem quem jogou menos vem antes. O pódio sai em ouro, prata e bronze.
    /// </summary>
    private static List<LinhaRetro> Classificar(Dados d, IEnumerable<AtletaEstatistica> atletas, Func<AtletaEstatistica, double> valor,
        Func<double, string> texto, Func<AtletaEstatistica, string> embaixo)
    {
        var cores = new[] { "#F5C518", "#C9D4CE", "#C98A4B" };
        var lista = atletas.Select(a => (A: a, V: valor(a))).Where(x => x.V > 0)
            .OrderByDescending(x => x.V).ThenBy(x => x.A.Jogos).ThenBy(x => x.A.Nome).ToList();
        var linhas = new List<LinhaRetro>();
        var pos = 0;
        for (var i = 0; i < lista.Count; i++)
        {
            if (i == 0 || Math.Abs(lista[i - 1].V - lista[i].V) > 1e-9) pos = i + 1;
            var (a, v) = lista[i];
            linhas.Add(new LinhaRetro(d.Fotos(a.AtletaId), embaixo(a), a.Nome, texto(v), "",
                Posicao: pos.ToString(), CorPosicao: pos <= 3 ? cores[pos - 1] : null));
        }
        return linhas;
    }

    /// <summary>A lista dividida em imagens iguais (até 30 cada). Nome = "Artilharia 1/2" na lista do admin.</summary>
    private static IEnumerable<ImagemRetro> Paginas(string chave, string nome, string titulo, List<LinhaRetro> linhas, string observacao)
    {
        if (linhas.Count == 0) yield break;
        var paginas = (linhas.Count + PorImagem - 1) / PorImagem;
        var por = (linhas.Count + paginas - 1) / paginas;
        for (var p = 0; p < paginas; p++)
        {
            var parte = linhas.Skip(p * por).Take(por).ToList();
            var sufixo = paginas > 1 ? $" {p + 1}/{paginas}" : "";
            yield return new ImagemRetro($"{chave}{p + 1}", nome + sufixo,
                paginas > 1 ? $"Lista completa · parte {p + 1} de {paginas}" : "Lista completa", titulo,
                [new BlocoRetro("tabela", Colunas: parte.Count > 15 ? 2 : 1, Linhas: parte)], observacao);
        }
    }

    /// <summary>Um destaque do jogo antes de juntar os iguais.</summary>
    private sealed record ItemDoJogo(string Categoria, string Valor, string Unidade, Guid Atleta,
        string? Lance = null, string? Medalha = null, string? Voto = null, bool Ruim = false);

    /// <summary>
    /// Junta quem fez exatamente o mesmo lance (mesma categoria, número e ícone) numa linha só: as fotos juntas e
    /// os nomes "Pedro, Renan e Alex". A ordem é a do primeiro de cada grupo.
    /// </summary>
    private static List<LinhaRetro> Juntar(Dados d, List<ItemDoJogo> itens) =>
        itens.GroupBy(i => (i.Categoria, i.Valor, i.Unidade, i.Lance, i.Medalha, i.Voto, i.Ruim))
            .Select(g =>
            {
                var ids = g.Select(i => i.Atleta).Distinct().ToList();
                var nomes = ids.Select(id => ids.Count > 1 ? Primeiro(d.Nome(id)) : d.Nome(id)).ToList();
                var nome = nomes.Count == 1 ? nomes[0] : string.Join(", ", nomes.Take(nomes.Count - 1)) + " e " + nomes[^1];
                var k = g.Key;
                return new LinhaRetro(d.Fotos([.. ids]), k.Categoria, nome, k.Valor, k.Unidade, k.Lance, k.Medalha, k.Voto, k.Ruim);
            }).ToList();

    /// <summary>Uma tela só com os jogos escolhidos: os números de cada atleta saem desses jogos.</summary>
    /// <summary>A tela só com os jogos de um mês (os números de cada atleta saem desses jogos): a cartinha do mês.</summary>
    public static TelaEstatisticas TelaDoMes(TelaEstatisticas doAno, int ano, int mes) =>
        TelaDoPeriodo(doAno, j => j.DataHora is { } q && q.ToLocalTime().Year == ano && q.ToLocalTime().Month == mes);

    private static TelaEstatisticas TelaDoPeriodo(TelaEstatisticas origem, Func<JogoEstatistica, bool> filtro)
    {
        var tela = new TelaEstatisticas { Anos = origem.Anos, Jogos = origem.Jogos.Where(filtro).ToList() };
        var cadastro = origem.Atletas.GroupBy(a => a.AtletaId).ToDictionary(g => g.Key, g => g.First());
        var atletas = new Dictionary<Guid, AtletaEstatistica>();
        foreach (var j in tela.Jogos)
            foreach (var q in j.QuemJogou.GroupBy(x => x.AtletaId).Select(g => g.First()))
            {
                if (!atletas.TryGetValue(q.AtletaId, out var a))
                {
                    var c = cadastro.GetValueOrDefault(q.AtletaId);
                    atletas[q.AtletaId] = a = new AtletaEstatistica
                    {
                        AtletaId = q.AtletaId, Nome = c?.Nome ?? q.Nome, FotoUrl = c?.FotoUrl, Posicoes = c?.Posicoes ?? new(),
                        Ativo = c?.Ativo ?? true, EuMesmo = c?.EuMesmo ?? false,
                    };
                }
                a.Jogos++;
                switch (Resultado(j, q.Lado))
                {
                    case 'V': a.Vitorias++; break;
                    case 'E': a.Empates++; break;
                    default: a.Derrotas++; break;
                }
                foreach (var (chave, n) in new[]
                         {
                             (LancesSumula.Gol, q.Gols), (LancesSumula.Assistencia, q.Assistencias), (LancesSumula.GolContra, q.GolsContra),
                             (LancesSumula.Amarelo, q.Amarelos), (LancesSumula.Azul, q.Azuis), (LancesSumula.Vermelho, q.Vermelhos),
                         })
                    if (n > 0) a.Lances[chave] = a.Lances.GetValueOrDefault(chave) + n;
            }
        tela.Atletas = atletas.Values.ToList();
        return tela;
    }

    // =================================================================
    // O RESUMO DO ÚLTIMO JOGO: o placar com quem fez os gols, os destaques (votação, cartões, gol contra)
    // e como ficou o ano depois dele (Vermelho x Amarelo e a artilharia).
    // doAno = as estatísticas do ano do jogo (fotos, posições e a artilharia do ano).
    // =================================================================
    public static List<ImagemRetro> MontarJogo(JogoEstatistica jogo, TelaEstatisticas doAno, IReadOnlyList<PremioDaVotacao> premios,
        TelaEstatisticas? todas = null)
    {
        var ano = jogo.DataHora?.ToLocalTime().Year;
        var d = new Dados(doAno, ano, null);
        var quando = jogo.DataHora is { } dh ? dh.ToLocalTime().ToString("dd/MM/yyyy", Br) : "";
        var chamada = string.Join(" · ", new[] { quando, jogo.Rodada is { } r ? $"Rodada {r}" : null }.Where(x => !string.IsNullOrEmpty(x)));
        string Time(string lado) => lado == TimePelada.Amarelo ? "Amarelo" : "Vermelho";
        var quem = jogo.QuemJogou.GroupBy(q => q.AtletaId).Select(g => g.First()).ToList();

        // 1. O placar e quem participou dos gols
        var vencedor = jogo.PlacarVermelho > jogo.PlacarAmarelo ? "Vitória do Vermelho"
            : jogo.PlacarAmarelo > jogo.PlacarVermelho ? "Vitória do Amarelo" : "Empate";
        const int MaxLinhas = 7;
        var participaram = quem.Where(q => q.Gols > 0 || q.Assistencias > 0)
            .OrderByDescending(q => q.Gols).ThenByDescending(q => q.Assistencias).ThenBy(q => q.Nome).ToList();
        var linhasGol = participaram.Take(MaxLinhas).Select(q =>
        {
            var deGol = q.Gols > 0;
            var n = deGol ? q.Gols : q.Assistencias;
            var extra = deGol && q.Assistencias > 0 ? $" · {q.Assistencias} {(q.Assistencias == 1 ? "assist." : "assists.")}" : "";
            return new LinhaRetro(d.Fotos(q.AtletaId), Time(q.Lado) + extra, d.Nome(q.AtletaId, q.Nome), n.ToString(),
                deGol ? (n == 1 ? "gol" : "gols") : (n == 1 ? "assistência" : "assistências"), Lance: deGol ? "gol" : "assistencia");
        }).ToList();
        var resto = participaram.Count - linhasGol.Count;
        var obs = new List<string>();
        if (resto > 0) obs.Add($"+ {resto} com gol ou assistência");
        if (quem.Count > 0) obs.Add($"{quem.Count} presentes");
        var resultado = new ImagemRetro("resultado", "Resultado", chamada, vencedor, Blocos(
            new BlocoRetro("placar", Rotulo: "Vermelho x Amarelo", GolsA: jogo.PlacarVermelho, GolsB: jogo.PlacarAmarelo),
            Linhas([.. linhasGol])), obs.Count > 0 ? string.Join(" · ", obs) : null);

        // 2. Os destaques: a votação, o artilheiro, o garçom, estreias, marcas e sequências, cartões e gols contra.
        // Quem fez exatamente o mesmo lance (a mesma categoria e o mesmo número) fica numa linha só, com as fotos juntas.
        var itens = new List<ItemDoJogo>();
        var votos = premios.Where(p => p.PartidaId == jogo.Id).ToList();
        foreach (var cat in CategoriasDeVoto.Todas)
            foreach (var p in votos.Where(p => p.Categoria == cat.Chave))
                itens.Add(new(cat.Nome, "", "", p.AtletaId, Voto: cat.Chave, Ruim: cat.Zoeira));

        var maxGols = quem.Select(q => q.Gols).DefaultIfEmpty(0).Max();
        foreach (var q in quem.Where(q => maxGols > 0 && q.Gols == maxGols))
            itens.Add(new(maxGols >= 3 ? "Hat-trick" : "Artilheiro do jogo", maxGols.ToString(), maxGols == 1 ? "gol" : "gols", q.AtletaId,
                Medalha: maxGols >= 3 ? "hat_trick" : "artilheiro_do_jogo"));
        var maxAssist = quem.Select(q => q.Assistencias).DefaultIfEmpty(0).Max();
        foreach (var q in quem.Where(q => maxAssist > 0 && q.Assistencias == maxAssist))
            itens.Add(new("Garçom do jogo", maxAssist.ToString(), maxAssist == 1 ? "assistência" : "assistências", q.AtletaId, Lance: "assistencia"));

        // Estreia: o primeiro jogo da vida foi este
        if (todas is not null)
        {
            var primeiro = new Dictionary<Guid, (DateTimeOffset Quando, Guid Jogo)>();
            foreach (var j in todas.Jogos.Where(j => j.DataHora is not null))
                foreach (var q in j.QuemJogou)
                    if (!primeiro.TryGetValue(q.AtletaId, out var p) || j.DataHora < p.Quando) primeiro[q.AtletaId] = (j.DataHora!.Value, j.Id);
            foreach (var q in quem.Where(q => primeiro.TryGetValue(q.AtletaId, out var p) && p.Jogo == jogo.Id))
                itens.Add(new("Estreia", "", "", q.AtletaId, Medalha: "estreia"));
        }

        // Com este jogo: chegou a 10, 20, 30... gols no ano; as sequências que estão valendo
        int Seguidos(Guid id, Func<(JogoEstatistica Jogo, QuemJogou Q), bool> vale)
        {
            if (!d.DoAtleta.TryGetValue(id, out var l)) return 0;
            var fimDoJogo = l.FindLastIndex(x => x.Jogo.Id == jogo.Id);
            var n = 0;
            for (var i = fimDoJogo; i >= 0 && vale(l[i]); i--) n++;
            return n;
        }
        foreach (var q in quem.Where(q => q.Gols > 0))
        {
            var noAno = d.Atletas.TryGetValue(q.AtletaId, out var a) ? a.Lance(LancesSumula.Gol) : 0;
            if (noAno >= 10 && noAno / 10 > (noAno - q.Gols) / 10)
                itens.Add(new("Marca no ano", (noAno / 10 * 10).ToString(), "gols no ano", q.AtletaId, Medalha: "goleador"));
        }
        foreach (var q in quem.Where(q => q.Gols > 0))
            if (Seguidos(q.AtletaId, x => x.Q.Gols > 0) is >= 3 and var n)
                itens.Add(new("Jogos seguidos marcando", n.ToString(), "jogos", q.AtletaId, Lance: "gol"));
        // Vitórias e derrotas seguidas: só a maior de cada (senão o time inteiro aparece)
        void Maior(string cat, Func<(JogoEstatistica Jogo, QuemJogou Q), bool> vale, string? medalha, bool ruim)
        {
            var seq = quem.Select(q => (q.AtletaId, N: Seguidos(q.AtletaId, vale))).Where(x => x.N >= 3).ToList();
            if (seq.Count == 0) return;
            var max = seq.Max(x => x.N);
            foreach (var x in seq.Where(x => x.N == max)) itens.Add(new(cat, max.ToString(), "jogos", x.AtletaId, Medalha: medalha, Ruim: ruim));
        }
        Maior("Vitórias seguidas", x => Resultado(x.Jogo, x.Q.Lado) == 'V', "vencedor", false);
        Maior("Derrotas seguidas", x => Resultado(x.Jogo, x.Q.Lado) == 'D', null, true);

        foreach (var q in quem.Where(q => q.Amarelos > 0)) itens.Add(new("Cartão amarelo", q.Amarelos.ToString(), q.Amarelos == 1 ? "cartão" : "cartões", q.AtletaId, Lance: "amarelo", Ruim: true));
        foreach (var q in quem.Where(q => q.Azuis > 0)) itens.Add(new("Cartão azul", q.Azuis.ToString(), q.Azuis == 1 ? "cartão" : "cartões", q.AtletaId, Lance: "azul", Ruim: true));
        foreach (var q in quem.Where(q => q.Vermelhos > 0)) itens.Add(new("Cartão vermelho", q.Vermelhos.ToString(), q.Vermelhos == 1 ? "cartão" : "cartões", q.AtletaId, Lance: "vermelho", Ruim: true));
        foreach (var q in quem.Where(q => q.GolsContra > 0)) itens.Add(new("Gol contra", q.GolsContra.ToString(), q.GolsContra == 1 ? "gol contra" : "gols contra", q.AtletaId, Lance: "gol_contra", Ruim: true));

        var destaques = Juntar(d, itens);
        var destaque = new ImagemRetro("destaques", "Destaques do jogo", chamada, "Destaques do jogo",
            Blocos(destaques.Count > 9 ? new BlocoRetro("mini", Linhas: destaques.Take(16).ToList()) : Linhas([.. destaques])),
            votos.Count > 0 ? "Os prêmios são da votação da galera" : null);

        // 3. Como ficou o ano: Vermelho x Amarelo, os números do ano e os líderes
        ImagemRetro? doAnoImg = null;
        if (ano is { } esteAno && d.Jogos.Count > 0)
        {
            int vv = d.Jogos.Count(j => j.PlacarVermelho > j.PlacarAmarelo), va = d.Jogos.Count(j => j.PlacarAmarelo > j.PlacarVermelho);
            var golsAno = d.Jogos.Sum(j => j.PlacarVermelho + j.PlacarAmarelo);
            string Int(double v) => ((int)v).ToString();
            var cores = new[] { "#F5C518", "#C9D4CE", "#C98A4B" };
            var lideres = new List<LinhaRetro?>();
            lideres.AddRange(d.Jogaram.Where(a => a.Lance(LancesSumula.Gol) > 0)
                .OrderByDescending(a => a.Lance(LancesSumula.Gol)).ThenByDescending(a => NotaDaTemporada.Do(d.Tela, a) ?? 0).ThenBy(a => a.Jogos).Take(3)
                .Select((a, i) => new LinhaRetro(d.Fotos(a.AtletaId), i == 0 ? "Artilheiro" : $"{i + 1}º artilheiro", a.Nome,
                    a.Lance(LancesSumula.Gol).ToString(), "gols", Posicao: (i + 1).ToString(), CorPosicao: cores[i])));
            lideres.Add(Linha(d, Melhor(d.Jogaram, a => a.Lance(LancesSumula.Assistencia)), "Garçom", Int, "assistências", lance: "assistencia"));
            lideres.Add(Linha(d, Melhor(d.Jogaram, a => a.Lance(LancesSumula.Gol) + a.Lance(LancesSumula.Assistencia)), "Participações", Int, "gols + assist.", medalha: "goleador"));
            lideres.Add(Linha(d, Melhor(d.Jogaram, a => a.Jogos), "Mais presente", Int, "jogos", medalha: "presenca"));
            lideres.Add(Linha(d, Melhor(d.Jogaram, a => a.Vitorias), "Mais vitórias", Int, "vitórias", medalha: "vencedor"));
            lideres.Add(Linha(d, Melhor(d.Jogaram.Where(a => a.ComResultado >= d.MinJogos), a => a.Aproveitamento), "Pé quente", v => $"{v}%", "aproveit.", medalha: "invicto"));
            lideres.Add(Linha(d, Melhor(d.Jogaram, a => a.Lance(LancesSumula.Amarelo) + a.Lance(LancesSumula.Azul) + a.Lance(LancesSumula.Vermelho)),
                "Pé pesado", Int, "cartões", lance: "falta_cometida", ruim: true));

            // A sequência que está valendo para cada time
            var notas = new List<string>();
            foreach (var (lado, nome) in new[] { (TimePelada.Vermelho, "Vermelho"), (TimePelada.Amarelo, "Amarelo") })
            {
                var seguidas = 0;
                foreach (var j in Enumerable.Reverse(d.Jogos)) { if (Resultado(j, lado) != 'V') break; seguidas++; }
                if (seguidas >= 2) notas.Add($"{nome}: {seguidas} vitórias seguidas");
            }
            doAnoImg = new ImagemRetro("ano", "Como fica o ano", $"Temporada {esteAno}", "Como fica o ano", Blocos(
                new BlocoRetro("duelo", Valor: (d.Jogos.Count - vv - va).ToString(), Rotulo: "empates", GolsA: vv, GolsB: va),
                new BlocoRetro("grade", Colunas: 3, Itens:
                [
                    new(d.Jogos.Count.ToString(), "jogos"),
                    new(golsAno.ToString(), "gols"),
                    new(N(d.Jogos.Count == 0 ? 0 : (double)golsAno / d.Jogos.Count, "0.0"), "gols por jogo"),
                ]),
                new BlocoRetro("mini", Linhas: lideres.Where(l => l is not null).Select(l => l!).ToList())),
                notas.Count > 0 ? string.Join(" · ", notas) : null);
        }

        return new List<ImagemRetro?> { resultado, destaque, doAnoImg }
            .Where(i => i is not null && i.Blocos.Count > 0).Select(i => i!).ToList();
    }
}
