namespace SumulaCartolaProject.Models;

/// <summary>Os tipos de lance que a súmula guarda, com o nome e a cor de cada um na tela.</summary>
public static class LancesSumula
{
    public const string Gol = "gol";
    public const string Assistencia = "assistencia";
    public const string ChuteGol = "chute_gol";
    public const string PasseCerto = "passe_certo";
    public const string PasseErrado = "passe_errado";   // migração 0010
    public const string Desarme = "desarme";
    public const string Defesa = "defesa";
    public const string FaltaCometida = "falta_cometida";
    public const string GolContra = "gol_contra";
    public const string PenaltiCometido = "penalti_cometido";
    public const string PenaltiPerdido = "penalti_perdido";
    public const string Amarelo = "amarelo";
    public const string Azul = "azul";
    public const string Vermelho = "vermelho";

    /// <summary>Chave, nome, imagem em img/acoes e se é lance ruim (fazer menos é melhor).</summary>
    public static readonly IReadOnlyList<(string Chave, string Nome, string Imagem, bool Ruim)> Todos =
    [
        (Gol, "Gols", "gol", false),
        (Assistencia, "Assistências", "passe-certo", false),
        (ChuteGol, "Chutes ao gol", "chute-ao-gol", false),
        (PasseCerto, "Passes certos", "passe-certo", false),
        (Desarme, "Desarmes", "desarme", false),
        (Defesa, "Defesas", "defesa", false),
        (PasseErrado, "Passes errados", "passe-errado", true),
        (FaltaCometida, "Faltas cometidas", "falta-cometida", true),
        (GolContra, "Gols contra", "gol-contra", true),
        (PenaltiCometido, "Pênaltis cometidos", "penalti-cometido", true),
        (PenaltiPerdido, "Pênaltis perdidos", "penalti-perdido", true),
        (Amarelo, "Cartões amarelos", "cartao-amarelo", true),
        (Azul, "Cartões azuis", "cartao-azul", true),
        (Vermelho, "Cartões vermelhos", "cartao-vermelho", true),
    ];

    public static string Nome(string chave) => Todos.FirstOrDefault(t => t.Chave == chave).Nome ?? chave;

    /// <summary>
    /// Os lances que a súmula de PAPEL também guarda (Temporada): esses contam em todos os jogos do ano.
    /// Os outros (passes, desarmes, defesas...) só existem nos jogos marcados lance a lance no app.
    /// </summary>
    public static readonly IReadOnlySet<string> NoPapel = new HashSet<string> { Gol, Assistencia, GolContra, Amarelo, Azul, Vermelho };
}

/// <summary>Tudo da tela de Estatísticas (função estatisticas, migração 0003).</summary>
public class TelaEstatisticas
{
    public List<int> Anos { get; set; } = new();
    public List<JogoEstatistica> Jogos { get; set; } = new();
    public List<AtletaEstatistica> Atletas { get; set; } = new();
    /// <summary>Se as súmulas de papel não puderam entrar: o motivo (a tela fica só com o app e mostra o aviso).</summary>
    public string? ErroPapel { get; set; }
}

public class AtletaEstatistica
{
    public Guid AtletaId { get; set; }
    public string Nome { get; set; } = "";
    public string? FotoUrl { get; set; }
    public List<string> Posicoes { get; set; } = new();
    public bool Ativo { get; set; } = true;
    /// <summary>É o atleta vinculado à conta logada.</summary>
    public bool EuMesmo { get; set; }
    /// <summary>Todos os jogos dele no período: súmulas do app + súmulas de papel (Temporada).</summary>
    public int Jogos { get; set; }
    /// <summary>Só os jogos marcados lance a lance na súmula do app.</summary>
    public int JogosApp { get; set; }
    public int Vitorias { get; set; }
    public int Empates { get; set; }
    public int Derrotas { get; set; }
    /// <summary>Total de cada lance (chaves de <see cref="LancesSumula"/>).</summary>
    public Dictionary<string, int> Lances { get; set; } = new();
    /// <summary>Os lances do último jogo dele.</summary>
    public Dictionary<string, int> Ultimo { get; set; } = new();

    public int Lance(string chave) => Lances.GetValueOrDefault(chave);

    /// <summary>Em quantos jogos esse lance pode ter sido marcado: todos (se o papel também guarda) ou só os do app.</summary>
    public int JogosDoLance(string chave) => LancesSumula.NoPapel.Contains(chave) ? Jogos : JogosApp;

    /// <summary>Média por jogo do lance, contando só os jogos em que ele podia ser marcado.</summary>
    public double PorJogo(string chave) => JogosDoLance(chave) is > 0 and var n ? (double)Lance(chave) / n : 0;

    public int ComResultado => Vitorias + Empates + Derrotas;

    /// <summary>Aproveitamento em %: vitória vale 3 pontos e empate vale 1.</summary>
    public int Aproveitamento => ComResultado == 0 ? 0 : (int)Math.Round((Vitorias * 3 + Empates) * 100.0 / (ComResultado * 3));
}

public class JogoEstatistica
{
    public Guid Id { get; set; }
    /// <summary>Súmula de papel (lançada na Temporada): sem rodada, sem linha do tempo e sem os lances do app.</summary>
    public bool Papel { get; set; }
    public string? Obs { get; set; }
    public int? Rodada { get; set; }
    public DateTimeOffset? DataHora { get; set; }
    public int PlacarVermelho { get; set; }
    public int PlacarAmarelo { get; set; }
    public int Presentes { get; set; }
    public int Gols { get; set; }
    public int Assistencias { get; set; }
    public int Amarelos { get; set; }
    public int Azuis { get; set; }
    public int Vermelhos { get; set; }
    public List<string> Artilheiros { get; set; } = new();
    public List<QuemJogou> QuemJogou { get; set; } = new();
}

public class QuemJogou
{
    public Guid AtletaId { get; set; }
    public string Nome { get; set; } = "";
    /// <summary>"casa" = Vermelho, "visitante" = Amarelo (<see cref="TimePelada"/>).</summary>
    public string Lado { get; set; } = TimePelada.Vermelho;
    public int Gols { get; set; }
    public int Assistencias { get; set; }
    public int Amarelos { get; set; }
    public int Azuis { get; set; }
    public int Vermelhos { get; set; }
    public int GolsContra { get; set; }
}
