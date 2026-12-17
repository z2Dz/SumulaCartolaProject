using SumulaCartolaProject.Componentes;
using SumulaCartolaProject.Models;

namespace SumulaCartolaProject.Servicos;

/// <summary>
/// As imagens de COMPARTILHAR do AFC Cartola (os geradores do Rivvals, trazidos em 11/12/2026). Cada método
/// monta um <see cref="CartaoCompartilhado"/> com o que a tela já tem carregado; quem desenha é o
/// wwwroot/js/cartao.js e quem mostra a prévia e o "Enviar" é o Componentes/BotaoCompartilhar.
///   - DaEscalacao: o campo com as vagas (Escalar), com o preço (mercado aberto) ou os pontos (fechado);
///   - DaPontuacao: a lista dos pontos de cada atleta escalado (Escalar, mercado fechado);
///   - DoJogo: o placar Vermelho x Amarelo, quem fez gol e os destaques (Estatísticas › Jogos);
///   - DoAtleta: os números de um atleta nas súmulas (Estatísticas › Atletas, Perfil);
///   - DosTimes: os times da chegada (Administração › Chegada);
///   - DoRanking: o ranking dos times ou dos atletas (Ranking).
/// </summary>
public static class CartoesDoApp
{
    private static string Vezes(int n, string um, string varios) => $"{n} {(n == 1 ? um : varios)}";

    private static string Arquivo(string nome) => $"rivvals-{nome}.png";

    // ===================================================================== Escalação
    /// <summary>A escalação no campo, como na tela: o ataque em cima e o goleiro embaixo. O técnico vai na faixa.</summary>
    /// <param name="titulo">Em cima, grande (padrão "Minha escalação"; o Ranking usa o nome do time e "Time da rodada").</param>
    /// <param name="destaque">A faixa embaixo do campo (padrão: preço ou pontos do time, e o técnico).</param>
    /// <param name="etiquetaDe">O número em cima de cada atleta (padrão: preço ou pontos). O "Time da rodada" por nota usa a nota.</param>
    public static CartaoCompartilhado? DaEscalacao(EscalacaoMontada e, bool mercadoAberto, string nomeTime, EscudoConfig? escudo,
        int? rodada, DateTimeOffset? data, string? titulo = null, string? destaque = null,
        Func<AtletaEscalavel, (string Etiqueta, string? Sinal)>? etiquetaDe = null, string? arquivo = null, string? texto = null)
    {
        if (e.Preenchidos == 0)
            return null;

        var t = e.Tatica;
        VagaNoCartao Vaga(PosicaoCampo p, int i)
        {
            if (e.Obter(p, i) is not { } a)
                return CartaoCompartilhado.VagaVazia(p.Sigla());
            var capitao = a.Id == e.CapitaoId;
            string? etiqueta, sinal = null, seta = null;
            if (etiquetaDe is not null)
                (etiqueta, sinal) = etiquetaDe(a);
            else if (mercadoAberto)
            {
                etiqueta = Formato.Moeda(a.Valor);
                var variacao = a.Valor - (a.ValorAntesUltimo ?? a.Valor);
                seta = variacao > 0 ? "subiu" : variacao < 0 ? "caiu" : null;
            }
            else
            {
                var pts = a.UltimaPontuacao * (capitao ? EscalacaoMontada.MultCapitao : 1m);
                etiqueta = pts is { } v ? CartaoCompartilhado.Pontos(v) : "—";
                sinal = pts > 0 ? "positivo" : pts < 0 ? "negativo" : null;
            }
            return CartaoCompartilhado.Vaga(a.Nome, a.FotoUrl, p.Sigla(), etiqueta, sinal, seta, capitao);
        }

        var faixas = new List<List<VagaNoCartao>>
        {
            Enumerable.Range(0, t.Atacantes).Select(i => Vaga(PosicaoCampo.Atacante, i)).ToList(),
        };
        var m = 0;
        foreach (var qtd in t.LinhasMeio)
        {
            faixas.Add(Enumerable.Range(m, qtd).Select(i => Vaga(PosicaoCampo.Meia, i)).ToList());
            m += qtd;
        }
        var defesa = new List<VagaNoCartao>();
        if (t.Laterais == 2) defesa.Add(Vaga(PosicaoCampo.Lateral, 0));
        for (var z = 0; z < t.Zagueiros; z++) defesa.Add(Vaga(PosicaoCampo.Zagueiro, z));
        if (t.Laterais == 2) defesa.Add(Vaga(PosicaoCampo.Lateral, 1));
        faixas.Add(defesa);
        faixas.Add([Vaga(PosicaoCampo.Goleiro, 0)]);
        faixas = faixas.Where(f => f.Count > 0).ToList();

        var tecnico = e.Obter(PosicaoCampo.Tecnico, 0);
        destaque ??= (mercadoAberto
            ? $"Preço do time: {Formato.Moeda(e.EmCampo().Sum(a => a.Valor))}"
            : $"Pontos: {CartaoCompartilhado.Pontos(TotalPontos(e))}")
            + (tecnico is not null ? $" · Técnico: {tecnico.Nome}" : "");

        var subtitulo = string.Join(" · ", new[]
        {
            rodada is { } r ? $"Rodada {r}" : null,
            data is { } d ? CartaoCompartilhado.Data(d) : null,
            t.Nome,
        }.Where(x => x is not null));

        return new CartaoCompartilhado(CartaoCompartilhado.TipoEscalacao, titulo ?? "Minha escalação", subtitulo,
            string.IsNullOrWhiteSpace(nomeTime) ? CartaoCompartilhado.Pelada : nomeTime,
            texto ?? $"Minha escalação no Rivvals{(rodada is { } rr ? $" (rodada {rr})" : "")}:", Arquivo(arquivo ?? "escalacao"),
            Destaque: destaque,
            Campo: new CampoNoCartao(faixas, CartaoCompartilhado.Escudo(escudo), escudo?.Cor1, escudo?.Cor2));
    }

    /// <summary>A soma da escalação (o capitão ×1,5 e o técnico com os pontos de técnico), como no topo do Escalar.</summary>
    public static decimal TotalPontos(EscalacaoMontada e)
    {
        var tecnico = e.Obter(PosicaoCampo.Tecnico, 0);
        return (PontosDoTecnico.Valor(e) ?? 0m)
            + e.EmCampo().Where(a => a.UltimaPontuacao.HasValue && a.Id != tecnico?.Id)
                .Sum(a => a.UltimaPontuacao!.Value * (a.Id == e.CapitaoId ? EscalacaoMontada.MultCapitao : 1m));
    }

    /// <summary>A pontuação da escalação: um atleta por linha, do que mais fez para o que menos (mercado fechado).</summary>
    public static CartaoCompartilhado? DaPontuacao(EscalacaoMontada e, string nomeTime, int? rodada, DateTimeOffset? data)
    {
        if (e.Preenchidos == 0)
            return null;
        var tecnico = e.Obter(PosicaoCampo.Tecnico, 0);
        var linhas = Enum.GetValues<PosicaoCampo>()
            .SelectMany(p => Enumerable.Range(0, e.Tatica.Qtd(p)).Select(i => (Pos: p, Atleta: e.Obter(p, i))))
            .Where(x => x.Atleta is not null)
            .Select(x =>
            {
                var a = x.Atleta!;
                var capitao = a.Id == e.CapitaoId;
                var pts = x.Pos == PosicaoCampo.Tecnico ? a.PontosTecnico : a.UltimaPontuacao * (capitao ? EscalacaoMontada.MultCapitao : 1m);
                var detalhe = x.Pos.Nome() + (capitao ? " · capitão ×1,5" : "");
                return (Pts: pts, Linha: new LinhaNoCartao("", null, a.Nome, detalhe, pts is { } v ? CartaoCompartilhado.Pontos(v) : "—"));
            })
            .OrderByDescending(x => x.Pts ?? decimal.MinValue)
            .Select(x => x.Linha)
            .ToList();

        var subtitulo = string.Join(" · ", new[] { rodada is { } r ? $"Rodada {r}" : null, data is { } d ? CartaoCompartilhado.Data(d) : null }
            .Where(x => x is not null));
        var total = CartaoCompartilhado.Pontos(TotalPontos(e));
        return new CartaoCompartilhado(CartaoCompartilhado.TipoRanking, "Minha pontuação", subtitulo,
            string.IsNullOrWhiteSpace(nomeTime) ? CartaoCompartilhado.Pelada : nomeTime,
            $"Fiz {total} pontos no Rivvals{(rodada is { } rr ? $" na rodada {rr}" : "")}:", Arquivo("pontuacao"),
            Linhas: linhas, Destaque: $"Total: {total} pontos" + (tecnico is null ? "" : $" · Técnico: {tecnico.Nome}"));
    }

    // ===================================================================== Jogo
    /// <summary>
    /// O resultado de um jogo: o placar Vermelho x Amarelo com quem fez gol embaixo de cada time, e os destaques
    /// (artilheiro, garçom e, com a súmula lance a lance, paredão e xerife).
    /// </summary>
    public static CartaoCompartilhado DoJogo(JogoEstatistica jogo, IReadOnlyList<LanceSalvo>? lances)
    {
        TimeNoCartao Time(string lado) => new(lado == TimePelada.Amarelo ? "Amarelo" : "Vermelho",
            CartaoCompartilhado.CorDoLado(lado), CartaoCompartilhado.EscudoDoLado(lado),
            jogo.QuemJogou.Where(q => q.Lado == lado).Select(q => q.Nome).ToList());
        var vermelho = Time(TimePelada.Vermelho);
        var amarelo = Time(TimePelada.Amarelo);
        var placar = new PlacarNoCartao(vermelho, jogo.PlacarVermelho, amarelo, jogo.PlacarAmarelo);

        // Quem fez gol, com a cor do time (o desenho põe embaixo do time da mesma cor).
        var gols = jogo.QuemJogou.Where(q => q.Gols > 0)
            .OrderByDescending(q => q.Gols).ThenBy(q => q.Nome)
            .Select(q => new LinhaNoCartao("", null, q.Nome, null, Vezes(q.Gols, "gol", "gols"), CartaoCompartilhado.CorDoLado(q.Lado)))
            .ToList();
        // O gol contra conta para o OUTRO time.
        if (lances is not null)
            foreach (var contra in lances.Where(l => l.Tipo == LancesSumula.GolContra).GroupBy(l => (l.Nome, l.Lado)))
            {
                var outro = contra.Key.Lado == TimePelada.Amarelo ? TimePelada.Vermelho : TimePelada.Amarelo;
                gols.Add(new LinhaNoCartao("", null, $"{contra.Key.Nome} (contra)", null,
                    Vezes(contra.Count(), "gol contra", "gols contra"), CartaoCompartilhado.CorDoLado(outro)));
            }

        var destaques = new List<DestaqueNoCartao>();
        void Destaque(string titulo, IEnumerable<(string Nome, int Total)> porAtleta, string um, string varios, string chave)
        {
            var lista = porAtleta.Where(a => a.Total > 0).ToList();
            if (lista.Count == 0)
                return;
            var maximo = lista.Max(a => a.Total);
            var lideres = lista.Where(a => a.Total == maximo).Select(a => a.Nome).Order().ToList();
            destaques.Add(new(lideres.Count == 1 ? titulo : $"{titulo}s", string.Join(", ", lideres),
                Vezes(maximo, um, varios), IconeLance.CorDe(chave), IconeLance.Arquivo(chave)));
        }
        Destaque("Artilheiro", jogo.QuemJogou.Select(q => (q.Nome, q.Gols)), "gol", "gols", LancesSumula.Gol);
        Destaque("Garçom", jogo.QuemJogou.Select(q => (q.Nome, q.Assistencias)), "assistência", "assistências", LancesSumula.Assistencia);
        if (lances is not null)
        {
            IEnumerable<(string, int)> Contar(string tipo) => lances.Where(l => l.Tipo == tipo).GroupBy(l => l.Nome).Select(g => (g.Key, g.Count()));
            Destaque("Paredão", Contar(LancesSumula.Defesa), "defesa", "defesas", LancesSumula.Defesa);
            Destaque("Xerife", Contar(LancesSumula.Desarme), "desarme", "desarmes", LancesSumula.Desarme);
        }

        var dia = jogo.DataHora is { } d ? CartaoCompartilhado.Data(d) : "";
        var subtitulo = string.Join(" · ", new[] { dia, jogo.Rodada is { } r ? $"Rodada {r}" : "", $"{jogo.Presentes} jogaram" }
            .Where(x => x.Length > 0));
        return new CartaoCompartilhado(CartaoCompartilhado.TipoResultado, "Resultado", subtitulo, CartaoCompartilhado.Pelada,
            $"Como foi o jogo{(dia.Length > 0 ? $" de {dia}" : "")}, no Rivvals:", Arquivo("resultado"),
            Placar: placar, Linhas: gols, Destaques: destaques,
            Destaque: destaques.Count == 0 && jogo.Gols == 0 ? "Jogo sem gols" : null);
    }

    // ===================================================================== Atleta
    /// <summary>
    /// O cartão de um atleta nas súmulas do período: a foto, jogos, vitórias, gols e aproveitamento, o campo com as
    /// posições dele, o radar e os principais lances. Com a tela, entram o radar e a nota na posição principal.
    /// </summary>
    public static CartaoCompartilhado? DoAtleta(AtletaEstatistica a, string periodo, TelaEstatisticas? tela = null)
    {
        if (a.Jogos == 0)
            return null;
        var numeros = new List<NumeroNoCartao>
        {
            new(a.Jogos.ToString(), a.Jogos == 1 ? "Jogo" : "Jogos", "#19C98A"),
            new(a.Vitorias.ToString(), a.Vitorias == 1 ? "Vitória" : "Vitórias", "#1FE3A0"),
            new(a.Lance(LancesSumula.Gol).ToString(), a.Lance(LancesSumula.Gol) == 1 ? "Gol" : "Gols", IconeLance.CorDe(LancesSumula.Gol)),
        };
        if (a.ComResultado > 0)
            numeros.Add(new($"{a.Aproveitamento}%", "Aproveit.", "#F5C518"));

        var linhas = LancesSumula.Todos
            .Where(t => t.Chave != LancesSumula.Gol && a.Lance(t.Chave) > 0)
            .Select(t =>
            {
                var total = a.Lance(t.Chave);
                var media = (decimal)a.PorJogo(t.Chave);
                return new LinhaNoCartao("", null, t.Nome, $"{Formato.Media(media)} por jogo", total.ToString(),
                    IconeLance.CorDe(t.Chave));
            })
            .Take(4)
            .ToList();

        var notas = tela is null ? null : AtributosDoAtleta.Do(tela, a);
        var radar = AtributosDoAtleta.Lista.Select((x, i) => new EixoNoCartao(x.Sigla, x.Nome, notas?[i])).ToList();
        // A nota na posição principal dele (a mesma do ranking "por posição"); sem posição com pesos, a nota da temporada
        var sigla = PosicoesAtleta.Sigla(a.Posicoes.FirstOrDefault());
        var notaDaPosicao = tela is null ? null
            : NotaDaTemporada.PesosDaPosicao.ContainsKey(sigla) ? NotaDaTemporada.NaPosicao(tela, a, sigla) : NotaDaTemporada.Do(tela, a);
        var nota = notaDaPosicao is double n ? n.ToString("0.0", new System.Globalization.CultureInfo("pt-BR")) : null;
        var foto = CartaoCompartilhado.Vaga(a.Nome, a.FotoUrl, a.Posicoes.FirstOrDefault(), null, null, null, false);
        var atleta = new AtletaNoCartao(foto, a.Posicoes.Where(p => p != "TEC").ToList(), radar, nota);

        return new CartaoCompartilhado(CartaoCompartilhado.TipoAtleta, a.Nome,
            $"{a.Vitorias}V {a.Empates}E {a.Derrotas}D · {periodo}", CartaoCompartilhado.Pelada,
            $"Meus números no Rivvals ({periodo}): {Vezes(a.Jogos, "jogo", "jogos")} e {Vezes(a.Lance(LancesSumula.Gol), "gol", "gols")}.",
            Arquivo("estatisticas"), Linhas: linhas, Numeros: numeros, Atleta: atleta);
    }

    // ===================================================================== Times
    /// <summary>Os times do jogo (Vermelho e Amarelo), um painel para cada, e quem ficou de fora como "Próximo".</summary>
    public static CartaoCompartilhado? DosTimes(IReadOnlyList<string> vermelho, IReadOnlyList<string> amarelo, IReadOnlyList<string>? banco,
        int? rodada, DateTimeOffset? data)
    {
        if (vermelho.Count == 0 && amarelo.Count == 0)
            return null;
        var times = new List<TimeNoCartao>
        {
            new("Vermelho", CartaoCompartilhado.CorDoLado(TimePelada.Vermelho), CartaoCompartilhado.EscudoDoLado(TimePelada.Vermelho), vermelho.ToList()),
            new("Amarelo", CartaoCompartilhado.CorDoLado(TimePelada.Amarelo), CartaoCompartilhado.EscudoDoLado(TimePelada.Amarelo), amarelo.ToList()),
        };
        var dia = data is { } d ? CartaoCompartilhado.Data(d) : "";
        var subtitulo = string.Join(" · ", new[] { dia, rodada is { } r ? $"Rodada {r}" : "", $"{vermelho.Count} x {amarelo.Count}" }
            .Where(x => x.Length > 0));
        return new CartaoCompartilhado(CartaoCompartilhado.TipoTimes, "Times de hoje", subtitulo, CartaoCompartilhado.Pelada,
            $"Os times{(dia.Length > 0 ? $" de {dia}" : "")}, no Rivvals:", Arquivo("times"),
            Times: times, Proximo: banco is { Count: > 0 } ? banco.ToList() : null);
    }

    // ===================================================================== Ranking
    /// <summary>Um ranking (os 10 primeiros e, se estiver mais para baixo, a linha da pessoa).</summary>
    public static CartaoCompartilhado? DoRanking(string titulo, string subtitulo, IReadOnlyList<LinhaNoCartao> linhas, string? destaque, string nome)
    {
        if (linhas.Count == 0)
            return null;
        return new CartaoCompartilhado(CartaoCompartilhado.TipoRanking, titulo, subtitulo, CartaoCompartilhado.Pelada,
            $"{titulo} do Rivvals:", Arquivo(nome), Linhas: linhas.ToList(), Destaque: destaque);
    }
}
