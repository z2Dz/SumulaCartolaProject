namespace SumulaCartolaProject.Models;

/// <summary>
/// Um lance da súmula como fica no banco (tabela sumula_lances, migração 0004), na ordem do jogo.
/// Tipo usa as chaves de <see cref="LancesSumula"/> ("gol", "amarelo"...). Tempo 0 = sem tempo.
/// </summary>
public record LanceSalvo(
    Guid AtletaId,
    string Nome,
    string Lado,
    string Tipo,
    int Tempo,
    int? Minuto,
    Guid? AssistenteId,
    string? AssistenteNome);
