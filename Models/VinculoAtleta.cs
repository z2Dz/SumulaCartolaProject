namespace SumulaCartolaProject.Models;

/// <summary>Conta de usuário e o atleta ligado a ela (função admin_contas, migração 0002).</summary>
public class ContaUsuario
{
    public Guid Id { get; set; }
    public string NomeUsuario { get; set; } = "";
    public string NomeTime { get; set; } = "";
    public Guid? AtletaId { get; set; }
    public string? AtletaNome { get; set; }
}

/// <summary>Números do atleta nas partidas finalizadas.</summary>
public class TotaisAtleta
{
    public int Jogos { get; set; }
    public int Vitorias { get; set; }
    public int Empates { get; set; }
    public int Derrotas { get; set; }
    public int Gols { get; set; }
    public int Assistencias { get; set; }
    public int Desarmes { get; set; }
    public int Defesas { get; set; }
    public int Amarelos { get; set; }
    public int Azuis { get; set; }
    public int Vermelhos { get; set; }

    /// <summary>Aproveitamento em %: vitória vale 3 pontos e empate vale 1.</summary>
    public int Aproveitamento => Jogos == 0 ? 0 : (int)Math.Round((Vitorias * 3 + Empates) * 100.0 / (Jogos * 3));
}

/// <summary>O atleta vinculado à conta logada (função meu_atleta, migração 0002).</summary>
public class MeuAtleta
{
    public Guid Id { get; set; }
    public string Nome { get; set; } = "";
    public string? FotoUrl { get; set; }
    public List<string> Posicoes { get; set; } = new();
    public TotaisAtleta Totais { get; set; } = new();
}
