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
}

/// <summary>Tudo da tela de Estatísticas (função estatisticas, migração 0003).</summary>
public class TelaEstatisticas
{
    public List<int> Anos { get; set; } = new();
    public List<JogoEstatistica> Jogos { get; set; } = new();
    public List<AtletaEstatistica> Atletas { get; set; } = new();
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
    public int Jogos { get; set; }
    public int Vitorias { get; set; }
    public int Empates { get; set; }
    public int Derrotas { get; set; }
    /// <summary>Total de cada lance (chaves de <see cref="LancesSumula"/>).</summary>
    public Dictionary<string, int> Lances { get; set; } = new();
    /// <summary>Os lances do último jogo dele.</summary>
    public Dictionary<string, int> Ultimo { get; set; } = new();

    public int Lance(string chave) => Lances.GetValueOrDefault(chave);

    public int ComResultado => Vitorias + Empates + Derrotas;

    /// <summary>Aproveitamento em %: vitória vale 3 pontos e empate vale 1.</summary>
    public int Aproveitamento => ComResultado == 0 ? 0 : (int)Math.Round((Vitorias * 3 + Empates) * 100.0 / (ComResultado * 3));
}

public class JogoEstatistica
{
    public Guid Id { get; set; }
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
