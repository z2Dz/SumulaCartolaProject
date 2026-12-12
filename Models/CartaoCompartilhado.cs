namespace SumulaCartolaProject.Models;

/// <summary>
/// O CARTÃO para compartilhar no WhatsApp (trazido do Rivvals, 11/12/2026): os dados de uma imagem
/// 1080 x 1920 (status e story) com os times, o resultado de um jogo, um ranking ou a escalação no campo.
/// Quem desenha é o wwwroot/js/cartao.js; quem mostra o botão, a prévia e o "Enviar" é o
/// Componentes/BotaoCompartilhar. Cada tela monta o seu cartão com o que já tem carregado (nada novo no banco).
/// Os nomes das propriedades viram camelCase no JavaScript (tipo, titulo...).
/// </summary>
/// <param name="Tipo">"times", "resultado", "ranking" ou "escalacao" (o desenho do meio).</param>
/// <param name="Titulo">A linha grande ("Times de hoje", "Resultado", "Ranking").</param>
/// <param name="Subtitulo">Na pílula do topo à direita ("sáb, 14/11 · Rodada 9").</param>
/// <param name="Grupo">Embaixo do título, em verde (o nome do time ou "Rivvals by AFC").</param>
/// <param name="Texto">A mensagem que vai junto com a imagem no WhatsApp.</param>
/// <param name="Arquivo">O nome do arquivo da imagem ("afc-times.png").</param>
public sealed record CartaoCompartilhado(
    string Tipo,
    string Titulo,
    string Subtitulo,
    string Grupo,
    string Texto,
    string Arquivo,
    List<TimeNoCartao>? Times = null,
    List<string>? Proximo = null,
    PlacarNoCartao? Placar = null,
    List<LinhaNoCartao>? Linhas = null,
    string? Destaque = null,
    List<NumeroNoCartao>? Numeros = null,
    List<DestaqueNoCartao>? Destaques = null,
    CampoNoCartao? Campo = null,
    AtletaNoCartao? Atleta = null,
    List<AtletaNoTop3>? Top3 = null,
    string? Nivel = null,   // a cor da carta do TipoCarta: "ouro", "prata", "bronze" ou "verde"
    List<BlocoRetro>? Blocos = null,   // TipoRetro: os blocos da imagem (Models/Retrospectiva.cs)
    string? Observacao = null)         // TipoRetro: a linha pequena no fim ("* só súmulas lance a lance")
{
    public const string TipoTimes = "times";
    public const string TipoResultado = "resultado";
    public const string TipoRanking = "ranking";
    public const string TipoEscalacao = "escalacao";
    public const string TipoAtleta = "atleta";
    public const string TipoTop3 = "top3";
    /// <summary>O card da rodada de um atleta: uma carta só, no estilo das do Top 3 (Top3[0] e Nivel).</summary>
    public const string TipoCarta = "carta";
    /// <summary>Uma imagem da retrospectiva da temporada (Models/Retrospectiva.cs): blocos empilhados.</summary>
    public const string TipoRetro = "retro";

    /// <summary>O nome da pelada, embaixo do título quando não há um time.</summary>
    public const string Pelada = "Rivvals by AFC";

    /// <summary>O escudo do clube como SVG completo (o JavaScript desenha como figura). Sem escudo: null.</summary>
    public static string? Escudo(EscudoConfig? config) =>
        config is null
            ? null
            : "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 100 120\">"
              // Dentro de uma figura a fonte do app não carrega: a sigla usa uma fonte comum.
              + "<style>text{font-family:Arial,Helvetica,sans-serif}</style>"
              + Servicos.GeradorEscudoSvg.Gerar(config, Guid.NewGuid().ToString("N"))
              + "</svg>";

    /// <summary>O escudo dos times da pelada (imagem em wwwroot/img).</summary>
    public static string EscudoDoLado(string lado) => lado == TimePelada.Amarelo ? "img/time-amarelo.png" : "img/time-vermelho.png";

    /// <summary>A cor dos times da pelada.</summary>
    public static string CorDoLado(string lado) => lado == TimePelada.Amarelo ? "#F5C518" : "#E5484D";

    private static readonly string[] Dias = ["dom", "seg", "ter", "qua", "qui", "sex", "sáb"];

    /// <summary>"sáb, 14/11".</summary>
    public static string Data(DateTimeOffset data)
    {
        var d = data.ToLocalTime();
        return $"{Dias[(int)d.DayOfWeek]}, {d:dd/MM}";
    }

    /// <summary>
    /// Um atleta numa vaga do campo: a foto de verdade, a silhueta escolhida (com as cores dela)
    /// ou o desenho da posição, como no FotoAtleta.
    /// </summary>
    public static VagaNoCartao Vaga(string nome, string? fotoUrl, string? sigla, string? etiqueta, string? sinal, string? seta, bool capitao)
    {
        string? foto = null, silhueta = null, figura = null, fundo = null, caminho = null;
        if (Silhuetas.Numero(fotoUrl) is { } n)
        {
            var c = Silhuetas.CorDoEndereco(fotoUrl);
            silhueta = Silhuetas.Arquivo(n);
            figura = c.Figura;
            fundo = c.Fundo;
        }
        else if (!string.IsNullOrWhiteSpace(fotoUrl))
            foto = fotoUrl;
        else
            caminho = Servicos.SilhuetasAtleta.Caminho(sigla, nome);
        var inicial = string.IsNullOrWhiteSpace(nome) ? "?" : nome.Trim()[..1].ToUpperInvariant();
        return new VagaNoCartao(false, PrimeiroNome(nome), sigla, etiqueta, sinal, seta, capitao,
            foto, silhueta, figura, fundo, caminho, inicial, Math.Abs(nome.GetHashCode()) % 5 + 1);
    }

    /// <summary>Uma vaga vazia: só a sigla da posição.</summary>
    public static VagaNoCartao VagaVazia(string sigla) =>
        new(true, "", sigla, null, null, null, false, null, null, null, null, null, "", 1);

    /// <summary>"Eduardo Augusto" → "Eduardo" (no campo cabe pouco).</summary>
    public static string PrimeiroNome(string nome) => nome.Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault() ?? nome;

    /// <summary>"8,50" / "−3,00" (o sinal de menos de verdade, que o desenho pinta de vermelho).</summary>
    public static string Pontos(decimal p) =>
        (p < 0 ? "−" : "") + Math.Abs(p).ToString("0.00", new System.Globalization.CultureInfo("pt-BR"));
}

/// <param name="Cor">A cor do time em hex: a faixa do painel.</param>
/// <param name="Escudo">O escudo (SVG completo ou endereço de imagem).</param>
public sealed record TimeNoCartao(string Nome, string Cor, string? Escudo, List<string> Atletas);

public sealed record PlacarNoCartao(TimeNoCartao A, int GolsA, TimeNoCartao B, int GolsB);

/// <param name="Posicao">"1", "2"... (vazio = sem número).</param>
/// <param name="Detalhe">Uma linha menor embaixo do nome.</param>
/// <param name="Valor">À direita ("41,50 pts", "3 gols").</param>
/// <param name="Cor">Uma bolinha na cor do time (hex); no resultado, liga o gol ao time do placar.</param>
public sealed record LinhaNoCartao(string Posicao, string? Escudo, string Nome, string? Detalhe, string Valor, string? Cor = null);

/// <summary>Um número do jogo num quadradinho ("7" / "Gols").</summary>
public sealed record NumeroNoCartao(string Valor, string Rotulo, string Cor);

/// <summary>Um destaque: "ARTILHEIRO" / "Bia" / "3 gols", com o desenho do lance (img/lances/&lt;Lance&gt;.webp).</summary>
public sealed record DestaqueNoCartao(string Titulo, string Nome, string Valor, string Cor, string Lance);

/// <summary>A escalação no campo: as faixas de cima para baixo (ataque, meio, defesa, gol).</summary>
/// <param name="Escudo">O escudo do dono (SVG), no canto de cada foto.</param>
/// <param name="Cor1">A moldura do campo na cor do escudo (hex).</param>
/// <summary>
/// O cartão de UM ATLETA (tipo "atleta"): a foto no topo, o campo com as posições em que ele joga (à esquerda),
/// o radar (à direita) e a nota geral.
/// </summary>
public sealed record AtletaNoCartao(VagaNoCartao Foto, List<string> Posicoes, List<EixoNoCartao> Radar, string? Nota);

/// <summary>Um eixo do radar: "ATT", "Ataque" e a nota de 0 a 100 (null = sem nota).</summary>
public sealed record EixoNoCartao(string Sigla, string Nome, int? Valor);

/// <param name="Alturas">Opcional (a seleção da retrospectiva): onde fica cada faixa, de 0 (fundo) a 1 (perto), e as linhas
/// se curvam como na tela (o ataque com o centro adiantado; meio e defesa com as pontas adiantadas).</param>
public sealed record CampoNoCartao(List<List<VagaNoCartao>> Faixas, string? Escudo, string? Cor1, string? Cor2, List<double>? Alturas = null);

/// <summary>Uma vaga do campo no cartão. Vazia: só a Sigla ("ZAG").</summary>
/// <param name="Etiqueta">Em cima da foto: os pontos ou o preço.</param>
/// <param name="Sinal">"positivo", "negativo" ou vazio: a cor do número da etiqueta.</param>
/// <param name="Seta">"subiu" ou "caiu" (o preço); vazio = sem setinha.</param>
/// <param name="Foto">A foto de verdade (endereço).</param>
/// <param name="Silhueta">A silhueta escolhida ("img/silhuetas/07.webp"), pintada com CorFigura e CorFundo.</param>
/// <param name="Caminho">Sem foto nem silhueta escolhida: o desenho da posição (caminho SVG 100 x 100).</param>
public sealed record VagaNoCartao(
    bool Vazia, string Nome, string? Sigla, string? Etiqueta, string? Sinal, string? Seta, bool Capitao,
    string? Foto, string? Silhueta, string? CorFigura, string? CorFundo, string? Caminho,
    string Inicial, int CorDaInicial, decimal Zoom = 1, int PosicaoX = 0, int PosicaoY = 0, bool Espelhar = false);

/// <summary>
/// Uma carta do Top 3 da rodada (tipo "top3", o pódio de cartas no estilo da carta do jogador): a pontuação ou a
/// nota (Valor) e a posição no alto, o escudo do time em que ele jogou, a foto, o nome e os lances da partida.
/// </summary>
public sealed record AtletaNoTop3(VagaNoCartao Foto, string Nome, string Posicao, string Valor, string? Escudo, List<LanceNoCartao> Lances);

/// <summary>Um lance na carta do Top 3: "2" / "GOL".</summary>
public sealed record LanceNoCartao(string Valor, string Rotulo);

/// <summary>
/// Uma opção do botão de imagens com várias escolhas (BotaoCompartilhar com Opcoes): o botão abre a lista
/// e a pessoa escolhe qual imagem gerar. Montar = as imagens do cartao.js (prévia com "Enviar");
/// Executar = outra coisa que a tela faz sozinha (ex.: o card do js/top3.js, que tem a prévia dele).
/// </summary>
public sealed record OpcaoDeImagem(string Texto, Func<Task<IReadOnlyList<CartaoCompartilhado?>>>? Montar = null,
    Func<Task>? Executar = null, bool Desligado = false, string? Dica = null);
